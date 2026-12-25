import Combine
import Foundation
import IOKit.ps

/// Фазы относятся только к работе с закрытой крышкой.
/// В waiting ждём подтверждения от pmset, в stopping — возврата настройки.
enum Phase { case idle, waiting, running, stopping }

/// Общее состояние окна и меню. Все обновления выполняются на главном потоке.
final class Session: ObservableObject {
    let journal: Journal
    @Published var settings = false
    @Published var showingJournal = false
    var updateMenu: () -> Void = {}
    var onIdle: (() -> Void)?

    // Предыдущие значения нужны, чтобы не дублировать события на каждом тике.
    private var lastLid: Bool?
    private var lastPower: Bool?
    private var lastThermal: ProcessInfo.ThermalState?
    private var ticks = 0
    @Published var percent: Int?
    @Published var plugged = false

    @Published private(set) var display: DisplaySession?
    @Published private(set) var paused = false
    @Published var displayMessage = ""
    private var displayAssertion: NSObjectProtocol?

    @Published var phase = Phase.idle
    @Published var minutes = 120
    @Published var remaining = 0
    @Published var message = ""
    @Published var fallback = false
    private(set) var restorationFailed = false
    private let sleepGuard = SleepGuard()
    private var until: Date?
    private var assertion: NSObjectProtocol?
    private var passwordMode = false
    private var lid = LidMonitor()

    init(journal: Journal = Journal()) { self.journal = journal }

    // MARK: - Обновление состояния раз в секунду

    func tick() {
        ticks += 1
        if ticks % 5 == 0 || UserDefaults.standard.bool(forKey: "onlyAC") { refreshBattery() }
        let closed = LidMonitor.closed()
        observeLid(closed)
        checkProtection()
        // Сначала снимаем запрет гасить дисплей, затем обрабатываем закрытие крышки.
        updateDisplay()
        updateLidSession(closed: closed)
    }

    // MARK: - Питание и общие ограничения

    func refreshBattery() {
        defer {
            if lastPower != plugged {
                journal.record(plugged ? "Питание от сети." : "Питание от аккумулятора.")
                lastPower = plugged
            }
        }
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return }
        for item in list {
            guard let d = IOPSGetPowerSourceDescription(info, item)?.takeUnretainedValue() as? [String: Any],
                d["Type"] as? String == "InternalBattery"
            else { continue }
            percent = d["Current Capacity"] as? Int
            plugged = d["Power Source State"] as? String == "AC Power"
        }
    }

    static func restriction(thermal: ProcessInfo.ThermalState, plugged: Bool, onlyAC: Bool) -> String? {
        if thermal == .critical { return "Критический нагрев Mac." }
        if thermal == .serious { return "Сильный нагрев Mac." }
        if onlyAC && !plugged { return "Нужно питание от сети." }
        return nil
    }

    @discardableResult
    func checkProtection(
        thermal: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState,
        onlyAC: Bool = UserDefaults.standard.bool(forKey: "onlyAC")
    ) -> String? {
        if thermal != lastThermal {
            if let reason = Self.restriction(thermal: thermal, plugged: true, onlyAC: false) {
                journal.record(reason)
            } else if lastThermal == .serious || lastThermal == .critical {
                journal.record("Нагрев снизился до допустимого уровня.")
            }
            lastThermal = thermal
        }
        guard let reason = Self.restriction(thermal: thermal, plugged: plugged, onlyAC: onlyAC) else {
            return nil
        }
        if display != nil { endDisplay(reason) }
        if phase == .running || phase == .waiting { stopLid(reason) }
        return reason
    }

    func observeLid(_ closed: Bool?) {
        guard let closed, closed != lastLid else { return }
        journal.record(closed ? "Крышка закрыта." : "Крышка открыта.")
        lastLid = closed
    }

    // MARK: - Режим «Не гасить дисплей»

    var displayLow: Bool {
        DisplaySession.lowBattery(
            percent, plugged: plugged, threshold: UserDefaults.standard.integer(forKey: "displayThreshold"))
    }

    func toggleDisplay() {
        if display != nil {
            endDisplay()
            return
        }
        refreshBattery()
        if let reason = checkProtection() ?? (displayLow ? "Низкий заряд. Подключи питание." : nil) {
            displayMessage = reason
            journal.record("Дисплей — запуск отклонён. " + reason)
            updateMenu()
            return
        }
        displayMessage = ""
        display = DisplaySession(minutes: UserDefaults.standard.integer(forKey: "displayMinutes"))
        journal.record("Включён режим «Не гасить дисплей».")
        syncDisplay()
        updateMenu()
    }

    func endDisplay(_ reason: String = "") {
        guard display != nil else { return }
        journal.record("Выключен режим «Не гасить дисплей». " + reason)
        display = nil
        displayMessage = reason
        syncDisplay()
        updateMenu()
    }

    private func updateDisplay() {
        if let display {
            if displayLow {
                endDisplay("Режим дисплея выключен при низком заряде.")
            } else if display.expired(at: Date()) {
                endDisplay("Таймер дисплея завершён.")
            } else {
                syncDisplay()
            }
        }
    }

    // При закрытии крышки снимаем запрет до вызова displaysleepnow.
    private func syncDisplay() {
        let suspend = display != nil && LidMonitor.closed() == true
        if paused != suspend {
            paused = suspend
            updateMenu()
        }
        if display == nil || suspend {
            if let displayAssertion { ProcessInfo.processInfo.endActivity(displayAssertion) }
            displayAssertion = nil
        } else if displayAssertion == nil {
            displayAssertion = ProcessInfo.processInfo.beginActivity(
                options: [.idleDisplaySleepDisabled, .userInitiatedAllowingIdleSystemSleep],
                reason: "\(AppIdentity.name) — не гасить дисплей")
        }
    }

    // MARK: - Работа с закрытой крышкой

    var lidBatteryLow: Bool {
        !plugged && (percent ?? 100) <= 15 && UserDefaults.standard.bool(forKey: "protect")
    }
    var clock: String {
        if minutes == 0 { return "∞" }
        let seconds = phase == .idle || phase == .waiting ? minutes * 60 : remaining
        return String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }

    func startLid(password: Bool = false) {
        guard phase == .idle else { return }
        refreshBattery()
        fallback = false
        restorationFailed = false
        message = ""
        defer {
            if phase == .idle && !message.isEmpty { journal.record("Режим крышки не запущен. " + message) }
        }
        if let reason = checkProtection() {
            message = reason
            return
        }
        guard !lidBatteryLow else {
            message = "Заряд 15% или ниже. Подключи питание."
            return
        }
        guard let disabled = sleepDisabled() else {
            message = "Не удалось прочитать параметры сна."
            return
        }
        guard !disabled else {
            message = "Сон уже отключён вне \(AppIdentity.name). Настройки не изменены."
            return
        }
        passwordMode = password
        do {
            try sleepGuard.launch(password: password) { [weak self] status in
                self?.finished(status)
            }
            phase = .waiting
            journal.record("Запрошен запуск режима закрытой крышки.")
            updateMenu()
        } catch {
            sleepGuard.releaseChannel()
            message = "Не удалось запустить процесс сеанса."
        }
    }

    func stopLid(_ reason: String = "") {
        guard phase == .running || phase == .waiting else { return }
        journal.record("Завершение режима закрытой крышки. " + reason)
        message = reason
        phase = .stopping
        sleepGuard.releaseChannel()
        updateMenu()
    }

    private func finished(_ code: Int32) {
        sleepGuard.releaseChannel()
        if let assertion { ProcessInfo.processInfo.endActivity(assertion) }
        assertion = nil
        let restored = sleepDisabled() == false
        restorationFailed = !restored
        if !restored {
            message = "Проверь режим сна в Терминале командой pmset -g. Возврат сна не подтверждён."
        } else if phase == .waiting {
            fallback = !passwordMode && code == 1
            message =
                fallback
                ? "Touch ID не сработал или запрос отменён."
                : "Авторизация отменена или macOS не разрешила отключить сон."
        } else if phase == .running || code != 0 {
            message = "Сеанс прерван. Запрет сна снят."
        } else if message.isEmpty {
            message = "Режим закрытой крышки выключен."
        }
        journal.record(
            restored && phase == .stopping && code == 0
                ? "Системный запрет сна снят." : message)
        phase = .idle
        updateMenu()
        onIdle?()
    }

    // Запуск процесса ещё не означает, что пользователь подтвердил запрос.
    // Отсчёт начинается, когда система уже запретила сон.
    private func updateLidSession(closed: Bool?) {
        if phase == .waiting && sleepDisabled() == true {
            phase = .running
            journal.record("Включена работа с закрытой крышкой.")
            lid = LidMonitor()
            until = minutes == 0 ? nil : Date().addingTimeInterval(Double(minutes * 60))
            let options: ProcessInfo.ActivityOptions = [.userInitiated, .idleSystemSleepDisabled]
            assertion = ProcessInfo.processInfo.beginActivity(
                options: options, reason: "Сеанс \(AppIdentity.name)")
            updateMenu()
        }
        guard phase == .running else { return }
        if let until {
            remaining = max(0, Int(ceil(until.timeIntervalSinceNow)))
            if remaining == 0 {
                stopLid("Истёк таймер режима крышки.")
                return
            }
        }
        if lidBatteryLow {
            stopLid("Сеанс завершён при низком заряде.")
            return
        }
        if ticks % 10 == 0 && sleepDisabled() == false {
            stopLid("Система снова разрешила сон.")
            return
        }
        if lid.shouldSleep(closed: closed, internalOnly: LidMonitor.onlyInternalAwake()) {
            sleepDisplay()
        }
    }

    private func sleepDisplay() {
        let display = Process()
        display.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        display.arguments = ["displaysleepnow"]
        do {
            try display.run()
            display.waitUntilExit()
            if display.terminationStatus != 0 {
                message = "Не удалось погасить дисплей."
                journal.record(message)
            } else {
                journal.record("Отправлена команда погасить дисплей.")
            }
        } catch {
            message = "Не удалось запустить pmset для отключения дисплея."
            journal.record(message)
        }
    }
}
