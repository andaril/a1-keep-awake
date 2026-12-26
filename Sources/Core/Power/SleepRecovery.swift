import Foundation

/// Состояние до первого запуска и до последнего сеанса отличаются, если пользователь
/// менял настройки между запусками. Файл читает только обычный процесс приложения.
struct SleepRecovery {
    struct Snapshot: Codable {
        let captured: Date
        let initiallyDisabled: Bool
        // Режим крышки может начаться только при разрешённом сне.
        var pendingSince: Date?
    }

    static var storage: URL {
        URL.applicationSupportDirectory.appending(path: "net.andaril.keepawake/sleep-recovery.json")
    }

    private let file: URL?
    private(set) var snapshot: Snapshot?
    private(set) var current: Bool?
    private(set) var storageError = false

    // Тесты и замеры по умолчанию не обращаются к пользовательскому файлу.
    init(file: URL? = nil) { self.file = file }

    var pending: Bool { snapshot?.pendingSince != nil }
    var canRestore: Bool {
        guard let snapshot, !storageError, current == true else { return false }
        return pending || !snapshot.initiallyDisabled
    }

    // Вызывается до автозапуска режимов и при ручной проверке вне сеанса.
    mutating func inspect(_ disabled: Bool?) {
        current = disabled
        do {
            if let file, FileManager.default.fileExists(atPath: file.path) {
                snapshot = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: file))
            }
            storageError = false
            guard let disabled else { return }
            if snapshot == nil {
                try save(Snapshot(captured: Date(), initiallyDisabled: disabled))
            } else if !disabled && pending {
                try clearPending()
            }
        } catch { storageError = true }
    }

    // Сначала записываем намерение, потом разрешаем запуск помощника. При отмене
    // авторизации запись снимется только после проверки фактического состояния.
    mutating func begin() -> Bool {
        guard current == false, !storageError, var value = snapshot else { return false }
        value.pendingSince = Date()
        do {
            try save(value)
            return true
        } catch {
            storageError = true
            return false
        }
    }

    mutating func finish(_ disabled: Bool?) {
        current = disabled
        guard disabled == false, pending else { return }
        do { try clearPending() } catch { storageError = true }
    }

    private mutating func clearPending() throws {
        guard var value = snapshot else { return }
        value.pendingSince = nil
        try save(value)
    }

    private mutating func save(_ value: Snapshot) throws {
        if let file {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(value).write(to: file, options: .atomic)
        }
        snapshot = value
        storageError = false
    }
}
