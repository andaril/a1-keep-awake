import Combine
import Foundation

/// Фазы относятся только к работе с закрытой крышкой.
/// В waiting ждём подтверждения от pmset, в stopping — возврата настройки.
enum LidPhase { case idle, waiting, running, stopping }

/// Владеет сеансом крышки, доступом к помощнику и восстановлением сна.
/// Только подтверждение помощника переводит сеанс из ожидания в работу.
final class ClosedLidModeController: ObservableObject {
    private let journal: Journal
    private let environment: LidEnvironment
    var onModeChange: () -> Void = {}
    var onStarted: () -> Void = {}
    var onIdle: (() -> Void)?
    var isActive: Bool { phase == .running || phase == .waiting }
    var canToggle: Bool { phase != .stopping && !preparingAccess && !recovering }

    @Published var phase = LidPhase.idle
    @Published var message = ""
    @Published var fallback = false
    var started: Date?
    private(set) var until: Date?
    private var systemSleepAssertion: NSObjectProtocol?
    private var lastSleepCheck = Date.distantPast
    private var monitor = LidMonitor()
    @Published private(set) var keepingExternalAwake = false
    private let externalActivity = DisplaySleepPreventer()

    // Срок доступа к помощнику может быть длиннее отдельного сеанса.
    @Published private(set) var preparingAccess = false
    private(set) var retryPreparation = false
    private(set) var restorationFailed = false
    private let helper = PrivilegedHelperClient()
    @Published private(set) var accessGranted = false
    private(set) var accessUntil: Date?
    private var accessTimer: Timer?
    var reusableAccess: Bool {
        accessGranted && (accessUntil.map { $0 > Date() } ?? true)
    }
    private var passwordMode = false

    @Published private(set) var recovery: SleepRecovery
    @Published private(set) var recovering = false
    @Published private(set) var recoveryMessage = ""
    @Published private(set) var recoveryFallback = false
    private let recoveryHelper = PrivilegedHelperClient()

    init(journal: Journal, recovery: SleepRecovery, environment: LidEnvironment) {
        self.environment = environment
        self.journal = journal
        self.recovery = recovery
    }

    // Сначала проверяем ограничения, затем сохраняем снимок и только после этого
    // запрашиваем изменение настроек. Фаза running требует ответа помощника.
    func start(password: Bool, blockedBy reason: String?, captureBaseline: () -> Void) {
        guard canCheckRecovery else { return }
        recoveryMessage = ""
        recoveryFallback = false
        retryPreparation = false
        fallback = false
        restorationFailed = false
        message = ""
        defer {
            if phase == .idle && !message.isEmpty {
                journal.record(tr("Closed-lid mode unavailable. ", "Режим крышки не запущен. ") + message)
            }
        }
        if let reason {
            message = reason
            return
        }
        guard beginRecoveryTracking() else { return }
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

    private func beginRecoveryTracking() -> Bool {
        guard let disabled = sleepDisabled() else {
            message = tr("Unable to read sleep settings.", "Не удалось прочитать параметры сна.")
            return false
        }
        guard !disabled else {
            message = tr(
                "Sleep is already disabled outside \(AppIdentity.name). Settings unchanged.",
                "Сон уже отключён вне \(AppIdentity.name). Настройки не изменены.")
            return false
        }
        recovery.inspect(disabled)
        guard recovery.begin() else {
            message = tr(
                "Cannot save the sleep recovery file. Check Recovery.",
                "Не удалось сохранить данные для восстановления сна. Откройте раздел «Восстановление».")
            return false
        }
        return true
    }

    private func didStartLid() {
        guard phase == .waiting else { return }
        guard sleepDisabled() == true else {
            stop(tr("Sleep change not confirmed.", "Запрет сна не подтверждён."))
            return
        }
        rememberAccess()
        phase = .running
        journal.record(tr("Closed-lid mode enabled.", "Включена работа с закрытой крышкой."))
        monitor = LidMonitor()
        let now = Date()
        started = now
        lastSleepCheck = now
        let minutes = ModeDuration.lid.selected()
        until = minutes == 0 ? nil : now.addingTimeInterval(Double(minutes * 60))
        systemSleepAssertion = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled],
            reason: tr("\(AppIdentity.name) session", "Сеанс \(AppIdentity.name)"))
        onModeChange()
        onStarted()
    }

    func update(closed: Bool?, lowBattery: Bool) {
        guard phase == .running else { return }
        if let until, until <= Date() {
            stop(tr("Closed-lid timer expired.", "Истёк таймер режима крышки."))
            return
        }
        if lowBattery {
            journal.record(
                tr("Closed-lid battery limit reached.", "Достигнут порог заряда для крышки."), .protection)
            stop(tr("Session ended due to low battery.", "Сеанс завершён при низком заряде."))
            return
        }
        // Другие утилиты тоже могут снять системный запрет. Чтение pmset ограничиваем одной проверкой в минуту.
        if Date().timeIntervalSince(lastSleepCheck) >= 60 {
            lastSleepCheck = Date()
            if environment.sleepLocked() == false {
                stop(tr("The system allowed sleep again.", "Система снова разрешила сон."))
                return
            }
        }
        updateLidScreens(closed: closed)
    }

    private func updateLidScreens(closed: Bool?) {
        let prefs = UserDefaults.standard
        let action = monitor.action(
            closed: closed, dimBuiltIn: prefs.flag("dimLid", default: true),
            keepExternal: prefs.bool(forKey: "keepExternal"), screens: environment.screens())
        keepExternalAwake(action == .keepAwake)
        if action == .sleep { sleepDisplay() }
    }

    // Запрет действует на все активные экраны. Его срок задаёт сеанс крышки.
    private func keepExternalAwake(_ enabled: Bool) {
        guard enabled != keepingExternalAwake else { return }
        externalActivity.setActive(enabled, reason: "\(AppIdentity.name) — external displays")
        keepingExternalAwake = enabled
    }

    private func sleepDisplay() {
        do {
            if try !environment.requestDisplaySleep() {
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

    // Остановка асинхронна. Снимок закрываем лишь после проверки реального состояния сна.
    func stop(_ reason: String = "") {
        guard phase == .running || phase == .waiting else { return }
        journal.record(tr("Ending closed-lid mode. ", "Завершение режима закрытой крышки. ") + reason)
        message = reason
        let reuse = phase == .running && reusableAccess
        phase = .stopping
        keepExternalAwake(false)
        if reuse { helper.stopSession() } else { clearAccess() }
        onModeChange()
    }

    private func finishLid(_ code: Int32) {
        keepExternalAwake(false)
        if let systemSleepAssertion { ProcessInfo.processInfo.endActivity(systemSleepAssertion) }
        systemSleepAssertion = nil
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

    // MARK: - Авторизация и ответы помощника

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

    private func launchHelper(first: GuardCommand) throws {
        try helper.launch(first: first, password: passwordMode, policy: .current) { [weak self] event in
            self?.handleHelperEvent(event)
        }
    }

    // При повторном использовании доступа помощник отвечает .stopped и остаётся запущенным.
    // При разовой авторизации завершение сеанса подтверждает выход процесса.
    private func handleHelperEvent(_ event: PrivilegedHelperClient.Event) {
        switch event {
        case .prepared:
            guard preparingAccess else { return }
            preparingAccess = false
            accessGranted = true
            onModeChange()
        case .started: didStartLid()
        case .stopped:
            if phase == .stopping { finishLid(0) }
        case .exited(let code):
            clearAccess()
            if preparingAccess {
                preparingAccess = false
                retryPreparation = true
                fallback = !passwordMode && code == 1
                message = tr(
                    "Access was not granted. Sleep settings unchanged.",
                    "Доступ не получен. Настройки сна не изменены.")
                onModeChange()
            } else if phase != .idle {
                finishLid(code)
            }
        }
    }

    // Срок идёт от первого успешного включения. Повторный запуск его не продлевает.
    private func rememberAccess() {
        let policy = helper.policy
        guard policy != .once, !accessGranted else { return }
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

    private func clearAccess(close: Bool = true) {
        accessTimer?.invalidate()
        accessTimer = nil
        accessUntil = nil
        if accessGranted { accessGranted = false }
        if close { helper.close() }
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
        if phase == .waiting || phase == .running { stop() }
    }

    // MARK: - Ручное восстановление после сбоя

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
            try recoveryHelper.launch(first: .recover, password: password, policy: .once) {
                [weak self] event in
                guard let self, case .exited(let code) = event else { return }
                self.finishRecovery(code: code, password: password)
            }
        } catch {
            recovering = false
            recoveryMessage = tr("Could not start recovery.", "Не удалось запустить восстановление.")
            onModeChange()
        }
    }

    private func finishRecovery(code: Int32, password: Bool) {
        recovering = false
        inspectRecovery()
        let restored = recovery.current == false
        recoveryFallback = !restored && !password && code == 1
        recoveryMessage =
            restored
            ? tr(
                "Verified that the system sleep lock is off.", "Проверено. Системный запрет сна снят."
            )
            : tr(
                "Sleep restoration was not confirmed. Check the current setting.",
                "Возврат сна не подтверждён. Проверьте текущее состояние.")
        if restored { message = "" }
        journal.record(recoveryMessage, .protection)
        onModeChange()
    }
}
