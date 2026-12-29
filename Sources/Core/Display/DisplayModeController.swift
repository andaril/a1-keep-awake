import Combine
import Foundation

/// Управляет только обычным режимом дисплея. При закрытии крышки
/// снимаем запрет, но оставляем исходный срок окончания сеанса.
final class DisplayModeController: ObservableObject {
    private let journal: Journal
    var onModeChange: () -> Void = {}
    var started: Date?
    @Published private(set) var current: DisplaySession?
    @Published private(set) var paused = false
    @Published var message = ""
    private let sleepPreventer = DisplaySleepPreventer()
    var isActive: Bool { current != nil }
    var preventsIdleSleep: Bool { sleepPreventer.isActive }

    init(journal: Journal) { self.journal = journal }

    func start(blockedBy reason: String?, closed: Bool?) {
        guard !isActive else { return }
        if let reason {
            message = reason
            journal.record(tr("Display mode unavailable. ", "Дисплей — запуск отклонён. ") + reason)
            onModeChange()
            return
        }
        message = ""
        let now = Date()
        started = now
        current = DisplaySession(minutes: ModeDuration.display.selected(), now: now)
        journal.record(tr("Keep display on enabled.", "Включён режим «Не гасить дисплей»."))
        syncDisplay(closed: closed)
        onModeChange()
    }

    func stop(_ reason: String = "") {
        guard current != nil else { return }
        journal.record(tr("Keep display on disabled. ", "Выключен режим «Не гасить дисплей». ") + reason)
        current = nil
        message = reason
        syncDisplay()
        onModeChange()
    }

    func update(closed: Bool?, lowBattery: Bool, now: Date = Date()) {
        guard let current else { return }
        if lowBattery {
            journal.record(
                tr("Display battery limit reached.", "Достигнут порог заряда для дисплея."), .protection)
            stop(
                tr("Display mode ended due to low battery.", "Режим дисплея выключен при низком заряде."))
            return
        }
        if current.expired(at: now) {
            stop(tr("Display timer expired.", "Таймер дисплея завершён."))
            return
        }
        syncDisplay(closed: closed)
    }

    // При закрытии крышки снимаем запрет до вызова displaysleepnow.
    private func syncDisplay(closed: Bool? = nil) {
        let suspend = current != nil && closed == true
        if paused != suspend {
            paused = suspend
            onModeChange()
        }
        sleepPreventer.setActive(
            current != nil && !suspend,
            reason: tr("\(AppIdentity.name) — keep display on", "\(AppIdentity.name) — не гасить дисплей"))
    }
}
