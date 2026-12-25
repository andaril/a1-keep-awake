import Combine
import Foundation
import IOKit.ps

/// Фазы относятся только к работе с закрытой крышкой.
/// В waiting ждём подтверждения от pmset, в stopping — возврата настройки.
enum Phase { case idle, waiting, running, stopping }

/// Общее состояние окна и меню. Все обновления выполняются на главном потоке.
final class Session: ObservableObject {
    let journal: Journal
    @Published var page = Page.status
    @Published var visible = true
    @Published var readings = [String: Double]()
    @Published var thermalState = ProcessInfo.processInfo.thermalState
    @Published var sensorWarning = ""
    var sensorBlock = false
    var started: Date?
    // Оба режима разделяют снимок до первого включения, даже если один завершился раньше.
    @Published private(set) var baseline: PowerSnapshot?
    private func captureBaseline() {
        guard display == nil, phase == .idle else { return }
        baseline = PowerSnapshot(plugged: plugged)
    }
    var displayStarted: Date?
    var active: Bool { display != nil || phase == .running || phase == .waiting }
    var nextDeadline: Date? { [display?.deadline, phase == .running ? until : nil].compactMap { $0 }.min() }
    // Синхронизирует меню и расписание фоновых задач при смене режима.
    var onModeChange: () -> Void = {}
    var onIdle: (() -> Void)?

    // Предыдущие значения нужны, чтобы не дублировать события на каждом тике.
    @Published private(set) var lastLid: Bool?
    private var lastPower: Bool?
    private var lastThermal: ProcessInfo.ThermalState?
    private var lastSleepCheck = Date.distantPast
    @Published var percent: Int?
    @Published var plugged = false

    @Published private(set) var display: DisplaySession?
    @Published private(set) var paused = false
    @Published var displayMessage = ""
    private var displayAssertion: NSObjectProtocol?

    @Published var phase = Phase.idle
    @Published var minutes = 120
    @Published var message = ""
    @Published var fallback = false
    @Published private(set) var preparingAccess = false
    private var retryPreparation = false
    private(set) var restorationFailed = false
    private let sleepGuard = SleepGuard()
    @Published private(set) var accessGranted = false
    private(set) var accessUntil: Date?
    private var accessTimer: Timer?
    var reusableAccess: Bool {
        accessGranted && (accessUntil.map { $0 > Date() } ?? true)
    }
    private(set) var until: Date?
    private var assertion: NSObjectProtocol?
    private var passwordMode = false
    private var lid = LidMonitor()

    @Published private(set) var recovery: SleepRecovery
    @Published private(set) var recovering = false
    @Published private(set) var recoveryMessage = ""
    @Published private(set) var recoveryFallback = false
    private let recoveryGuard = SleepGuard()

    init(journal: Journal = Journal(), recovery: SleepRecovery = SleepRecovery()) {
        self.journal = journal
        self.recovery = recovery
    }

    var canCheckRecovery: Bool { phase == .idle && !preparingAccess && !recovering }

    func inspectRecovery() {
        guard canCheckRecovery else { return }
        let previous = recovery.current
        recovery.inspect(sleepDisabled())
        if recovery.current != previous {
            recoveryMessage = ""
            recoveryFallback = false
        }
        if recovery.current == false {
            restorationFailed = false
            recoveryFallback = false
        }
    }

    func restoreSleep(password: Bool = false) {
        guard canCheckRecovery, recovery.canRestore, !password || recoveryFallback else { return }
        inspectRecovery()
        guard recovery.canRestore else { return }
        recoveryMessage = ""
        recoveryFallback = false
        recovering = true
        onModeChange()
        do {
            try recoveryGuard.launch(first: .recover, password: password, policy: .once) {
                [weak self] event in
                guard let self, case .exited(let code) = event else { return }
                self.recovering = false
                self.inspectRecovery()
                let restored = self.recovery.current == false
                self.recoveryFallback = !restored && !password && code == 1
                self.recoveryMessage =
                    restored
                    ? tr(
                        "Verified that the system sleep lock is off.", "Проверено. Системный запрет сна снят."
                    )
                    : tr(
                        "Sleep restoration was not confirmed. Check the current setting.",
                        "Возврат сна не подтверждён. Проверьте текущее состояние.")
                if restored { self.message = "" }
                self.journal.record(self.recoveryMessage, .protection)
                self.onModeChange()
            }
        } catch {
            recovering = false
            recoveryMessage = tr("Could not start recovery.", "Не удалось запустить восстановление.")
            onModeChange()
        }
    }

    // Вызывается по событиям IOKit и в момент истечения таймера.
    func tick() {
        checkAccessExpiry()
        let closed = LidMonitor.closed()
        observeLid(closed)
        checkProtection()
        // Сначала снимаем запрет гасить дисплей, затем обрабатываем закрытие крышки.
        updateDisplay(closed: closed)
        updateLidSession(closed: closed)
    }

    // MARK: - Питание и общие ограничения

    func refreshBattery() {
        defer {
            if lastPower != plugged {
                journal.record(
                    plugged
                        ? tr("Connected to power.", "Питание от сети.")
                        : tr("Running on battery.", "Питание от аккумулятора."), .power)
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
            // IOKit сообщает и о других изменениях батареи. Лишняя публикация обновляет всё окно.
            let charge = d["Current Capacity"] as? Int
            let connected = d["Power Source State"] as? String == "AC Power"
            if percent != charge { percent = charge }
            if plugged != connected { plugged = connected }
        }
    }

    static func restriction(thermal: ProcessInfo.ThermalState, plugged: Bool, onlyAC: Bool) -> String? {
        if thermal == .critical { return tr("Critical thermal state.", "Критический нагрев Mac.") }
        if thermal == .serious { return tr("High thermal load.", "Сильный нагрев Mac.") }
        if onlyAC && !plugged { return tr("AC power required.", "Нужно питание от сети.") }
        return nil
    }

    @discardableResult
    func checkProtection(
        thermal: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState,
        onlyAC: Bool = UserDefaults.standard.bool(forKey: "onlyAC")
    ) -> String? {
        if thermal != thermalState { thermalState = thermal }
        let preferences = UserDefaults.standard
        if thermal != lastThermal {
            if let reason = Self.restriction(thermal: thermal, plugged: true, onlyAC: false) {
                journal.record(reason, .heat)
            } else if lastThermal == .serious || lastThermal == .critical {
                journal.record(
                    tr("Thermal state returned to a safe range.", "Нагрев снизился до допустимого уровня."),
                    .heat)
            }
            lastThermal = thermal
        }
        let heat =
            preferences.flag("systemProtection", default: true)
            ? Self.restriction(thermal: thermal, plugged: true, onlyAC: false) : nil
        let ac = tr("AC power required.", "Нужно питание от сети.")
        let common = heat ?? (onlyAC && !plugged ? ac : nil)
        let displayReason = common ?? (!plugged && preferences.bool(forKey: "displayAC") ? ac : nil)
        let lidReason = common ?? (!plugged && preferences.bool(forKey: "lidAC") ? ac : nil)
        if let reason = display != nil ? displayReason : nil {
            journal.record(reason, .protection)
        } else if let reason = lidReason, phase == .running || phase == .waiting {
            journal.record(reason, .protection)
        }
        if let displayReason, display != nil { endDisplay(displayReason) }
        if let lidReason, phase == .running || phase == .waiting { stopLid(lidReason) }
        return common
    }

    func observeLid(_ closed: Bool?) {
        guard let closed, closed != lastLid else { return }
        if lastLid == true && !closed && phase == .running && UserDefaults.standard.bool(forKey: "stopOnOpen")
        {
            stopLid(tr("Lid opened.", "Крышка открыта."))
        }
        journal.record(
            closed ? tr("Lid closed.", "Крышка закрыта.") : tr("Lid opened.", "Крышка открыта."), .lid)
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
        let individual =
            !plugged && UserDefaults.standard.bool(forKey: "displayAC")
            ? tr("AC power required.", "Нужно питание от сети.") : nil
        if let reason = checkProtection() ?? individual
            ?? (sensorBlock && UserDefaults.standard.integer(forKey: "sensorAction") == 0
                ? sensorWarning : nil)
            ?? (displayLow ? tr("Low battery. Connect power.", "Низкий заряд. Подключите питание.") : nil)
        {
            displayMessage = reason
            journal.record(tr("Display mode unavailable. ", "Дисплей — запуск отклонён. ") + reason)
            onModeChange()
            return
        }
        displayMessage = ""
        captureBaseline()
        displayStarted = Date()
        display = DisplaySession(minutes: UserDefaults.standard.integer(forKey: "displayMinutes"))
        journal.record(tr("Keep display on enabled.", "Включён режим «Не гасить дисплей»."))
        syncDisplay(closed: LidMonitor.closed())
        onModeChange()
    }

    func endDisplay(_ reason: String = "") {
        guard display != nil else { return }
        journal.record(tr("Keep display on disabled. ", "Выключен режим «Не гасить дисплей». ") + reason)
        display = nil
        displayMessage = reason
        syncDisplay()
        onModeChange()
    }

    private func updateDisplay(closed: Bool?) {
        if let display {
            if displayLow {
                journal.record(
                    tr("Display battery limit reached.", "Достигнут порог заряда для дисплея."), .protection)
                endDisplay(
                    tr("Display mode ended due to low battery.", "Режим дисплея выключен при низком заряде."))
            } else if display.expired(at: Date()) {
                endDisplay(tr("Display timer expired.", "Таймер дисплея завершён."))
            } else {
                syncDisplay(closed: closed)
            }
        }
    }

    // При закрытии крышки снимаем запрет до вызова displaysleepnow.
    private func syncDisplay(closed: Bool? = nil) {
        let suspend = display != nil && closed == true
        if paused != suspend {
            paused = suspend
            onModeChange()
        }
        if display == nil || suspend {
            if let displayAssertion { ProcessInfo.processInfo.endActivity(displayAssertion) }
            displayAssertion = nil
        } else if displayAssertion == nil {
            displayAssertion = ProcessInfo.processInfo.beginActivity(
                options: [.idleDisplaySleepDisabled, .userInitiatedAllowingIdleSystemSleep],
                reason: tr("\(AppIdentity.name) — keep display on", "\(AppIdentity.name) — не гасить дисплей")
            )
        }
    }

    // MARK: - Работа с закрытой крышкой

    var lidBatteryLow: Bool {
        !plugged && (percent ?? 100) <= UserDefaults.standard.number("lidThreshold", 15)
            && UserDefaults.standard.bool(forKey: "protect")
    }
    var clock: String {
        if minutes == 0 { return "∞" }
        // Меню запрашивает остаток при открытии. Окно обновляет только видимый счётчик.
        let seconds = until.map { max(0, Int(ceil($0.timeIntervalSinceNow))) } ?? minutes * 60
        return String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }

    // Подготовка доступа не меняет фазу режима крышки и не вызывает pmset.
    func prepareAccess(password: Bool = false) {
        guard canCheckRecovery, !accessGranted, AccessPolicy.current == .atLaunch else {
            return
        }
        preparingAccess = true
        passwordMode = password
        fallback = false
        message = ""
        do {
            try launchHelper(first: .prepare)
        } catch {
            preparingAccess = false
            message = tr("Could not start the helper.", "Не удалось запустить помощник.")
        }
        onModeChange()
    }

    func retryAuthorization() {
        if retryPreparation { prepareAccess(password: true) } else { startLid(password: true) }
    }

    private func launchHelper(first: GuardCommand) throws {
        try sleepGuard.launch(first: first, password: passwordMode, policy: .current) { [weak self] event in
            guard let self else { return }
            switch event {
            case .prepared:
                guard self.preparingAccess else { return }
                self.preparingAccess = false
                self.accessGranted = true
                self.onModeChange()
            case .started: self.didStartLid()
            case .stopped:
                if self.phase == .stopping { self.finished(0) }
            case .exited(let code):
                self.clearAccess()
                if self.preparingAccess {
                    self.preparingAccess = false
                    self.retryPreparation = true
                    self.fallback = !self.passwordMode && code == 1
                    self.message = tr(
                        "Access was not granted. Sleep settings unchanged.",
                        "Доступ не получен. Настройки сна не изменены.")
                    self.onModeChange()
                } else if self.phase != .idle {
                    self.finished(code)
                }
            }
        }
    }

    func startLid(password: Bool = false) {
        guard canCheckRecovery else { return }
        recoveryMessage = ""
        recoveryFallback = false
        retryPreparation = false
        checkAccessExpiry()
        refreshBattery()
        fallback = false
        restorationFailed = false
        message = ""
        defer {
            if phase == .idle && !message.isEmpty {
                journal.record(tr("Closed-lid mode unavailable. ", "Режим крышки не запущен. ") + message)
            }
        }
        if let reason = checkProtection() {
            message = reason
            return
        }
        if !plugged && UserDefaults.standard.bool(forKey: "lidAC") {
            message = tr("AC power required.", "Нужно питание от сети.")
            return
        }
        if sensorBlock && UserDefaults.standard.integer(forKey: "sensorAction") != 2 {
            message = sensorWarning
            return
        }
        guard !lidBatteryLow else {
            message = tr("Low battery. Connect power.", "Низкий заряд. Подключите питание.")
            return
        }
        guard let disabled = sleepDisabled() else {
            message = tr("Unable to read sleep settings.", "Не удалось прочитать параметры сна.")
            return
        }
        guard !disabled else {
            message = tr(
                "Sleep is already disabled outside \(AppIdentity.name). Settings unchanged.",
                "Сон уже отключён вне \(AppIdentity.name). Настройки не изменены.")
            return
        }
        recovery.inspect(disabled)
        guard recovery.begin() else {
            message = tr(
                "Cannot save the sleep recovery file. Check Recovery.",
                "Не удалось сохранить данные для восстановления сна. Откройте раздел «Восстановление».")
            return
        }
        captureBaseline()
        passwordMode = password
        do {
            try launchHelper(first: .start)
            phase = .waiting
            journal.record(
                tr("Closed-lid authorization requested.", "Запрошен запуск режима закрытой крышки."))
            onModeChange()
        } catch {
            recovery.finish(sleepDisabled())
            clearAccess()
            message = tr("Could not start the session helper.", "Не удалось запустить процесс сеанса.")
        }
    }

    func stopLid(_ reason: String = "") {
        guard phase == .running || phase == .waiting else { return }
        journal.record(tr("Ending closed-lid mode. ", "Завершение режима закрытой крышки. ") + reason)
        message = reason
        let reuse = phase == .running && reusableAccess
        phase = .stopping
        if reuse { sleepGuard.stopSession() } else { clearAccess() }
        onModeChange()
    }

    private func finished(_ code: Int32) {
        if let assertion { ProcessInfo.processInfo.endActivity(assertion) }
        assertion = nil
        let finalState = sleepDisabled()
        recovery.finish(finalState)
        let restored = finalState == false
        journal.record("SleepGuard · exit \(code) · restored \(restored)", .diagnostic)
        restorationFailed = !restored
        if !restored {
            clearAccess()
            message = tr(
                "Check pmset -g in Terminal. Could not confirm sleep restoration.",
                "Проверьте режим сна в Терминале командой pmset -g. Возврат сна не подтверждён.")
        } else if phase == .waiting {
            fallback = !passwordMode && code == 1
            message =
                fallback
                ? tr("Touch ID failed or was cancelled.", "Touch ID не сработал или запрос отменён.")
                : tr(
                    "Authorization cancelled or macOS denied the request.",
                    "Авторизация отменена или macOS не разрешила отключить сон.")
        } else if phase == .running || code != 0 {
            message = tr("Session interrupted. Sleep is allowed again.", "Сеанс прерван. Запрет сна снят.")
        } else if message.isEmpty {
            message = tr("Closed-lid mode disabled.", "Режим закрытой крышки выключен.")
        }
        journal.record(
            restored && phase == .stopping && code == 0
                ? tr("System sleep restriction removed.", "Системный запрет сна снят.") : message)
        until = nil
        started = nil
        phase = .idle
        if !reusableAccess { clearAccess() }
        onModeChange()
        let completion = onIdle
        onIdle = nil
        completion?()
    }

    // Срок идёт от первого успешного включения. Повторный запуск его не продлевает.
    private func didStartLid() {
        guard phase == .waiting else { return }
        guard sleepDisabled() == true else {
            stopLid(tr("Sleep change not confirmed.", "Запрет сна не подтверждён."))
            return
        }
        let policy = sleepGuard.policy
        if policy != .once && !accessGranted {
            if policy.rawValue > 0 {
                let end = Date().addingTimeInterval(Double(policy.rawValue))
                accessUntil = end
                let timer = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in
                    self?.checkAccessExpiry()
                }
                accessTimer = timer
                RunLoop.main.add(timer, forMode: .common)
            }
            accessGranted = true
        }
        phase = .running
        journal.record(tr("Closed-lid mode enabled.", "Включена работа с закрытой крышкой."))
        lid = LidMonitor()
        started = Date()
        lastSleepCheck = Date()
        until = minutes == 0 ? nil : Date().addingTimeInterval(Double(minutes * 60))
        assertion = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled],
            reason: tr("\(AppIdentity.name) session", "Сеанс \(AppIdentity.name)"))
        onModeChange()
        tick()
    }

    private func clearAccess(close: Bool = true) {
        accessTimer?.invalidate()
        accessTimer = nil
        accessUntil = nil
        if accessGranted { accessGranted = false }
        if close { sleepGuard.close() }
    }

    func checkAccessExpiry() {
        guard accessGranted, !reusableAccess else { return }
        // Истечение срока запрещает новый запуск, но не прерывает текущую работу.
        clearAccess(close: phase == .idle)
    }

    func revokeAccess() {
        preparingAccess = false
        fallback = false
        clearAccess(close: phase == .idle || phase == .stopping)
        if phase == .waiting || phase == .running { stopLid() }
    }

    private func updateLidSession(closed: Bool?) {
        guard phase == .running else { return }
        if let until, until <= Date() {
            stopLid(tr("Closed-lid timer expired.", "Истёк таймер режима крышки."))
            return
        }
        if lidBatteryLow {
            journal.record(
                tr("Closed-lid battery limit reached.", "Достигнут порог заряда для крышки."), .protection)
            stopLid(tr("Session ended due to low battery.", "Сеанс завершён при низком заряде."))
            return
        }
        if Date().timeIntervalSince(lastSleepCheck) >= 60 {
            lastSleepCheck = Date()
            if sleepDisabled() == false {
                stopLid(tr("The system allowed sleep again.", "Система снова разрешила сон."))
                return
            }
        }
        if UserDefaults.standard.flag("dimLid", default: true),
            lid.shouldSleep(closed: closed, internalOnly: LidMonitor.onlyInternalAwake())
        {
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
                message = tr("Could not turn off the display.", "Не удалось погасить дисплей.")
                journal.record(message)
            } else {
                journal.record(
                    tr("Sent display sleep request.", "Отправлена команда погасить дисплей."), .screen)
            }
        } catch {
            message = tr(
                "Could not run pmset to turn off the display.",
                "Не удалось запустить pmset для отключения дисплея.")
            journal.record(message)
        }
    }
}
