import Combine
import Foundation
import SQLite3

enum EventKind: String, CaseIterable, Identifiable {
    case app = "Приложение"
    case mode = "Режимы"
    case power = "Питание"
    case lid = "Крышка"
    case screen = "Дисплей"
    case sleep = "Сон"
    case heat = "Нагрев"
    case protection = "Защита"
    case diagnostic = "Диагностика"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .app: return tr("App", rawValue)
        case .mode: return tr("Modes", rawValue)
        case .lid: return tr("Lid", rawValue)
        case .power: return tr("Power", rawValue)
        case .screen: return tr("Display", rawValue)
        case .heat: return tr("Thermal state", rawValue)
        case .sleep: return tr("Sleep", rawValue)
        case .protection: return tr("Protection", rawValue)
        case .diagnostic: return tr("Diagnostics", rawValue)
        }
    }
    var key: String { "log." + rawValue }
}

struct Event: Identifiable, Codable {
    let id: UUID
    let date: Date
    let text: String
    var kind: String?
    var readings: [String: Double]?
}

/// Управляет локальным журналом. Подключение открывается по требованию.
/// revision обновляет список событий, sampleRevision — только данные для графиков.
final class Journal: ObservableObject {
    @Published private(set) var revision = 0
    private(set) var sampleRevision = 0
    @Published private(set) var failure = ""
    private let store: UserDefaults?
    private let url: URL?
    private var db: OpaquePointer?
    private var lastPrune = Date.distantPast
    private var memory = [Event]()
    private let legacyKey = "awakeHistory"

    init(store: UserDefaults? = .standard, file: URL? = nil) {
        self.store = store
        if let file {
            url = file
        } else if store === UserDefaults.standard {
            url = URL.applicationSupportDirectory.appending(path: "net.andaril.keepawake/history.sqlite")
        } else {
            url = nil
        }
    }
    deinit { close() }

    // MARK: - Подключение и перенос прежней истории

    func close() {
        if let db { sqlite3_close_v2(db) }
        db = nil
    }
    private func execute(_ sql: String) -> Bool {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            failure = tr(
                "History database error. Check disk space.",
                "Не удалось обновить журнал. Проверьте свободное место.")
            return false
        }
        return true
    }
    // Закрытая база не удерживает страницы SQLite в памяти. Открываем при первой записи или просмотре.
    private func open() -> Bool {
        if db != nil { return true }
        if let url {
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        guard sqlite3_open(url?.path ?? ":memory:", &db) == SQLITE_OK,
            execute(
                "PRAGMA cache_size=-256; CREATE TABLE IF NOT EXISTS history (t REAL, sample INTEGER, data BLOB); CREATE INDEX IF NOT EXISTS byTime ON history(t);"
            )
        else {
            failure = tr("History database error. Check disk space.", "Не удалось открыть журнал.")
            close()
            return false
        }
        if let old = store?.data(forKey: legacyKey),
            let rows = try? JSONDecoder().decode([Event].self, from: old)
        {
            guard execute("BEGIN") else {
                close()
                return false
            }
            if rows.reversed().allSatisfy({ insert($0) }) && execute("COMMIT") {
                store?.removeObject(forKey: legacyKey)
            } else {
                _ = execute("ROLLBACK")
                close()
                return false
            }
        }
        return true
    }
    // MARK: - Запись и ограничение размера

    private func insert(_ event: Event) -> Bool {
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "INSERT INTO history VALUES(?,?,?)", -1, &stmt, nil) == SQLITE_OK,
            let data = try? JSONEncoder().encode(event)
        else { return false }
        sqlite3_bind_double(stmt, 1, event.date.timeIntervalSince1970)
        sqlite3_bind_int(stmt, 2, event.readings == nil ? 0 : 1)
        return data.withUnsafeBytes { bytes in
            sqlite3_bind_blob(stmt, 3, bytes.baseAddress, Int32(bytes.count), nil) == SQLITE_OK
                && sqlite3_step(stmt) == SQLITE_DONE
        }
    }
    var enabled: Bool { store?.object(forKey: "logEnabled") as? Bool ?? true }
    func record(_ text: String, _ category: EventKind = .mode) {
        guard enabled, store?.object(forKey: category.key) as? Bool ?? (category != .diagnostic) else {
            return
        }
        append(Event(id: UUID(), date: Date(), text: text, kind: category.rawValue))
    }
    func sample(_ values: [String: Double]) {
        guard enabled, !values.isEmpty else { return }
        let text = values.keys.sorted().map { "\($0) \(String(format:"%.1f",values[$0]!))" }.joined(
            separator: " · ")
        append(Event(id: UUID(), date: Date(), text: text, kind: "Измерения", readings: values))
    }
    private func append(_ event: Event) {
        if url == nil {
            if memory.isEmpty { memory = entries }
            memory.insert(event, at: 0)
            memory = Array(memory.prefix(200))
            if let store { store.set(try? JSONEncoder().encode(memory), forKey: legacyKey) }
        } else {
            guard open(), insert(event) else {
                failure = tr("History database error. Check disk space.", "Ошибка записи журнала.")
                return
            }
            if Date().timeIntervalSince(lastPrune) > 3600 || size > limit { prune() }
        }
        if event.readings != nil { sampleRevision += 1 }
        revision += 1
    }
    var limit: Int {
        min(Int.max / 1_048_576, max(1, store?.object(forKey: "logMB") as? Int ?? 10)) * 1_048_576
    }
    // URL кэширует resourceValues. Для лимита нужен размер после последней записи.
    var size: Int {
        guard let url else { return 0 }
        return (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
    }
    func prune() {
        guard url != nil, open() else { return }
        let days = max(1, store?.object(forKey: "logDays") as? Int ?? 7)
        let cutoff = Date().timeIntervalSince1970 - Double(days) * 86400
        guard execute("DELETE FROM history WHERE t < \(cutoff)") else { return }
        if sqlite3_changes(db) > 0 { sampleRevision += 1 }
        while size > limit {
            sampleRevision += 1
            let previous = size
            guard
                execute(
                    "DELETE FROM history WHERE rowid IN (SELECT rowid FROM history ORDER BY t LIMIT max(1,(SELECT count(*)/5 FROM history))); VACUUM;"
                ), size < previous
            else { break }
        }
        lastPrune = Date()
    }
    // MARK: - Выборки для журнала и графиков

    var entries: [Event] { fetch() }
    // Просмотр пустой истории при выключенной записи не создаёт файл SQLite.
    private func openForReading() -> Bool {
        if !enabled, let url, !FileManager.default.fileExists(atPath: url.path),
            store?.data(forKey: legacyKey) == nil
        {
            return false
        }
        return open()
    }
    func fetch(since: Date = .distantPast, samplesOnly: Bool = false, maxRows: Int = 200) -> [Event] {
        if url == nil {
            if !memory.isEmpty { return memory }
            return store?.data(forKey: legacyKey).flatMap {
                try? JSONDecoder().decode([Event].self, from: $0)
            } ?? []
        }
        guard openForReading() else { return [] }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        let condition = samplesOnly ? "AND sample=1" : ""
        guard
            sqlite3_prepare_v2(
                db, "SELECT data FROM history WHERE t>=? \(condition) ORDER BY t DESC LIMIT ?", -1, &stmt, nil
            ) == SQLITE_OK
        else { return [] }
        sqlite3_bind_double(stmt, 1, since.timeIntervalSince1970)
        sqlite3_bind_int64(stmt, 2, Int64(maxRows))
        var rows = [Event]()
        let decoder = JSONDecoder()
        while sqlite3_step(stmt) == SQLITE_ROW, let buffer = sqlite3_column_blob(stmt, 0) {
            let data = Data(bytes: buffer, count: Int(sqlite3_column_bytes(stmt, 0)))
            if let event = try? decoder.decode(Event.self, from: data) { rows.append(event) }
        }
        return rows
    }

    // До 7 суток при самом частом интервале (одна запись в минуту).
    // Выборку ограничиваем до раскрытия словаря датчиков. В SQLite JSON записан
    // в BLOB, поэтому явно приводим его к TEXT перед вызовом функций JSON.
    func measurements(since: Date, battery: Bool) -> [String: [HistoryPoint]] {
        var result = [String: [HistoryPoint]]()
        if url == nil {
            for event in entries.reversed() where event.date >= since {
                guard let readings = event.readings else { continue }
                for (key, value) in readings where (key == "%") == battery {
                    result[key, default: []].append(HistoryPoint(date: event.date, value: value))
                }
            }
            return result
        }
        guard openForReading() else { return [:] }
        let source = """
            WITH samples AS (
                SELECT t, CAST(data AS TEXT) AS payload FROM history
                WHERE t >= ? AND sample = 1 ORDER BY t DESC, rowid DESC LIMIT 10080
            )
            """
        let query =
            battery
            ? """
            SELECT t, '%', json_extract(payload, '$.readings.%') FROM samples
            WHERE json_valid(payload)
            """
            : """
            SELECT t, key, value FROM samples,
                json_each(CASE WHEN json_valid(payload) THEN payload END, '$.readings')
            WHERE key != '%'
            """
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, source + "\n" + query, -1, &stmt, nil) == SQLITE_OK else {
            failure = tr("Unable to read measurements.", "Не удалось прочитать измерения.")
            return [:]
        }
        sqlite3_bind_double(stmt, 1, since.timeIntervalSince1970)
        var status = sqlite3_step(stmt)
        while status == SQLITE_ROW {
            defer { status = sqlite3_step(stmt) }
            guard sqlite3_column_type(stmt, 2) != SQLITE_NULL, let key = sqlite3_column_text(stmt, 1) else {
                continue
            }
            let date = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 0))
            let point = HistoryPoint(date: date, value: sqlite3_column_double(stmt, 2))
            result[String(cString: key), default: []].append(point)
        }
        guard status == SQLITE_DONE else {
            failure = tr("Unable to read measurements.", "Не удалось прочитать измерения.")
            return [:]
        }
        // ORDER BY внутри CTE определяет выборку, но не порядок после json_each.
        for key in Array(result.keys) { result[key]?.sort { $0.date < $1.date } }
        return result
    }

    func clear() {
        if url != nil { guard openForReading(), execute("DELETE FROM history; VACUUM;") else { return } }
        memory.removeAll()
        store?.removeObject(forKey: legacyKey)
        sampleRevision += 1
        revision += 1
    }
}
