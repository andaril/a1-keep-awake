import Combine
import Foundation

/// Единая точка входа для окна, меню и системных событий.
/// На главном потоке согласует оба режима и общие ограничения.
final class SleepModeController: ObservableObject {
    let display: DisplayModeController
    let lid: ClosedLidModeController
    let temperature: TemperatureProtection
    private let environment: LidEnvironment
    let readBattery: () -> BatteryReading?
    private var updates: AnyCancellable?
    let journal: Journal
    @Published var page = Page.status
    @Published var visible = true
    @Published private(set) var baseline: PowerSnapshot?
    @Published private(set) var lastLid: Bool?
    private var lastPower: Bool?
    @Published var percent: Int?
    @Published var plugged = false
    @Published private(set) var currentBattery: BatteryReading?
    var onModeChange: () -> Void = {}

    var active: Bool { display.isActive || lid.isActive }
    var nextDeadline: Date? {
        [display.current?.deadline, lid.phase == .running ? lid.until : nil].compactMap { $0 }.min()
    }

    init(
        journal: Journal = Journal(), recovery: SleepRecovery = SleepRecovery(),
        environment: LidEnvironment = LidEnvironment(),
        readBattery: @escaping () -> BatteryReading? = BatteryReading.current
    ) {
        self.environment = environment
        self.readBattery = readBattery
        self.journal = journal
        display = DisplayModeController(journal: journal)
        lid = ClosedLidModeController(journal: journal, recovery: recovery, environment: environment)
        temperature = TemperatureProtection(journal: journal)

        // SwiftUI наблюдает один объект. Дочерние контроллеры остаются владельцами своих данных.
        updates = Publishers.Merge3(
            display.objectWillChange, lid.objectWillChange, temperature.objectWillChange
        )
        .sink { [weak self] _ in self?.objectWillChange.send() }
        display.onModeChange = { [weak self] in self?.onModeChange() }
        lid.onModeChange = { [weak self] in self?.onModeChange() }
        lid.onStarted = { [weak self] in self?.tick() }
    }

    // MARK: - Команды окна и меню

    func toggleDisplay() {
        if display.isActive {
            display.stop()
            return
        }
        refreshBattery()
        let reason = displayStartRestriction()
        if reason == nil { captureBaseline() }
        display.start(blockedBy: reason, closed: environment.closed())
    }

    func startLid(password: Bool = false) {
        guard lid.canCheckRecovery else { return }
        lid.checkAccessExpiry()
        refreshBattery()
        lid.start(password: password, blockedBy: lidStartRestriction(), captureBaseline: captureBaseline)
    }

    func retryAuthorization() {
        if lid.retryPreparation { lid.prepareAccess(password: true) } else { startLid(password: true) }
    }

    // MARK: - Обработка системных событий

    // Настройки, пробуждение, уведомление питания и резервный таймер используют один путь.
    func refreshPowerAndModes() {
        refreshBattery()
        tick()
    }

    func tick() {
        lid.checkAccessExpiry()
        let closed = environment.closed()
        observeLid(closed)
        checkProtection()
        // Сначала снимаем запрет гасить дисплей, затем обрабатываем закрытие крышки.
        display.update(closed: closed, lowBattery: displayLow)
        lid.update(closed: closed, lowBattery: lidBatteryLow)
    }

    // Оба режима разделяют снимок до первого включения, даже если один завершился раньше.
    private func captureBaseline() {
        guard !display.isActive, lid.phase == .idle else { return }
        baseline = PowerSnapshot(plugged: plugged)
    }

    func observeLid(_ closed: Bool?) {
        guard let closed, closed != lastLid else { return }
        if lastLid == true && !closed && lid.phase == .running
            && UserDefaults.standard.bool(forKey: "stopOnOpen")
        {
            lid.stop(tr("Lid opened.", "Крышка открыта."))
        }
        journal.record(
            closed ? tr("Lid closed.", "Крышка закрыта.") : tr("Lid opened.", "Крышка открыта."), .lid)
        lastLid = closed
    }

    // MARK: - Питание и общие ограничения

    func refreshBattery() {
        // Повторное уведомление IOKit с теми же данными не должно перерисовывать окно.
        let reading = readBattery()
        if currentBattery != reading { currentBattery = reading }
        if let battery = reading {
            if percent != battery.percent { percent = battery.percent }
            if plugged != battery.plugged { plugged = battery.plugged }
        }
        guard lastPower != plugged else { return }
        lastPower = plugged
        journal.record(
            plugged
                ? tr("Connected to power.", "Питание от сети.")
                : tr("Running on battery.", "Питание от аккумулятора."), .power)
    }

    @discardableResult
    func checkProtection(
        thermal: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState,
        onlyAC: Bool = UserDefaults.standard.bool(forKey: "onlyAC")
    ) -> String? {
        applyProtection(thermal: thermal, onlyAC: onlyAC).common
    }

    // При запуске и во время работы используем одни и те же ограничения.
    private func applyProtection(
        thermal: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState,
        onlyAC: Bool = UserDefaults.standard.bool(forKey: "onlyAC")
    ) -> PowerRestrictions {
        temperature.recordThermalState(thermal)
        let limits = PowerRestrictions(thermal: thermal, plugged: plugged, onlyAC: onlyAC)
        let stopDisplay = display.isActive ? limits.display : nil
        let stopClosedLid = lid.isActive ? limits.lid : nil
        if let reason = stopDisplay ?? stopClosedLid { journal.record(reason, .protection) }
        if let stopDisplay { display.stop(stopDisplay) }
        if let stopClosedLid { lid.stop(stopClosedLid) }
        return limits
    }

    // Возвращаем текст только для первого уведомления. Правила остановки действуют
    // и при повторном измерении, если пользователь изменил действие в настройках.
    func applyReadings(_ values: [String: Double], delay: Int) -> String? {
        guard let alert = temperature.evaluate(values, delay: delay) else { return nil }
        let action = SensorAction.current
        if action.stopsDisplay { display.stop(alert.reason) }
        if action.stopsLid { lid.stop(alert.reason) }
        return alert.first ? alert.reason : nil
    }

    var displayLow: Bool {
        DisplaySession.lowBattery(
            percent, plugged: plugged, threshold: UserDefaults.standard.integer(forKey: "displayThreshold"))
    }

    var lidBatteryLow: Bool {
        !plugged && (percent ?? 100) <= UserDefaults.standard.number("lidThreshold", 15)
            && UserDefaults.standard.bool(forKey: "protect")
    }

    private func displayStartRestriction() -> String? {
        if let reason = applyProtection().display { return reason }
        if temperature.limitReached && SensorAction.current.stopsDisplay { return temperature.warning }
        if displayLow { return tr("Low battery. Connect power.", "Низкий заряд. Подключите питание.") }
        return nil
    }

    private func lidStartRestriction() -> String? {
        if let reason = applyProtection().lid { return reason }
        if temperature.limitReached && SensorAction.current.stopsLid { return temperature.warning }
        if lidBatteryLow { return tr("Low battery. Connect power.", "Низкий заряд. Подключите питание.") }
        return nil
    }
}
