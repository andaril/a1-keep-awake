import AppKit
import IOKit.ps
import UserNotifications

/// Таймеры создаются только для выбранных задач. Изменение срока сеанса
/// не должно начинать заново отсчёт интервала фоновых измерений.
final class BackgroundScheduler {
    let controller: SleepModeController
    private var powerSource: CFRunLoopSource?
    private var port: IONotificationPortRef?
    private var notifier: io_object_t = 0
    private var deadline: Timer?
    private var check: Timer?
    private var measurements: Timer?
    private var history: Timer?
    private var plan: BackgroundSchedule?
    private var previous: [String: Double] = [:]
    private let sensorQueue = DispatchQueue(label: "net.andaril.keepawake.sensors", qos: .utility)
    private var temperature: Temperature?
    private var scanning = false
    private var samplePending = false
    private let prefs = UserDefaults.standard
    init(_ controller: SleepModeController) { self.controller = controller }

    // MARK: - Уведомления macOS

    func start() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        powerSource = IOPSNotificationCreateRunLoopSource(
            { pointer in
                guard let pointer else { return }
                let owner = Unmanaged<BackgroundScheduler>.fromOpaque(pointer).takeUnretainedValue()
                owner.controller.refreshPowerAndModes()
            }, context)?.takeRetainedValue()
        if let source = powerSource { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }

        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        if root != 0, let channel = IONotificationPortCreate(kIOMainPortDefault) {
            port = channel
            IONotificationPortSetDispatchQueue(channel, .main)
            IOServiceAddInterestNotification(
                channel, root, kIOGeneralInterest,
                { pointer, _, type, _ in
                    // kIOPMMessageClamshellStateChange и kIOMessageServicePropertyChange.
                    guard let pointer, type == 0xe003_4100 || type == 0xe000_0130 else { return }
                    let owner = Unmanaged<BackgroundScheduler>.fromOpaque(pointer).takeUnretainedValue()
                    owner.controller.tick()
                }, context, &notifier)
        }
        if root != 0 { IOObjectRelease(root) }
        controller.observeLid(LidMonitor.closed())
        configure()
    }
    deinit {
        if let source = powerSource { CFRunLoopSourceInvalidate(source) }
        if notifier != 0 { IOObjectRelease(notifier) }
        if let port { IONotificationPortDestroy(port) }
        for timer in [deadline, check, measurements, history] { timer?.invalidate() }
    }
    // MARK: - Расписание

    private func periodic(_ seconds: Int?, _ action: @escaping (BackgroundScheduler) -> Void) -> Timer? {
        guard let seconds else { return nil }
        let timer = Timer(timeInterval: Double(seconds), repeats: true) { [weak self] _ in
            if let self { action(self) }
        }
        timer.tolerance = min(2, Double(seconds) * 0.05)
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    func configure() {
        let next = BackgroundSchedule(prefs, active: controller.active)
        let old = plan
        plan = next
        if next.historySeconds != old?.historySeconds {
            history?.invalidate()
            history = periodic(next.historySeconds) { $0.saveSample() }
            samplePending = false
        }
        // После повторного включения графика сохраняем первое показание независимо от дельты.
        if next.saveTemperature != old?.saveTemperature || next.historySeconds != old?.historySeconds {
            previous = [:]
        }
        if !controller.journal.enabled { controller.journal.close() }
        configureDeadline()
        configureFallback()
        // Срабатывание порога может завершить сеанс и повторно вызвать configure().
        // К этому моменту остальные таймеры уже соответствуют новому плану.
        configureSensors(seconds: next.sensorSeconds, previousSeconds: old?.sensorSeconds)
    }

    private func configureDeadline() {
        if deadline?.fireDate != controller.nextDeadline {
            deadline?.invalidate()
            deadline = nil
            if let end = controller.nextDeadline {
                let timer = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in
                    self?.deadline = nil
                    self?.controller.tick()
                    self?.configure()
                }
                RunLoop.main.add(timer, forMode: .common)
                deadline = timer
            }
        }
    }

    // Не все прошивки сообщают о закрытии крышки, когда запрещён сон.
    // После завершения сеанса резервный опрос больше не нужен.
    private func configureFallback() {
        let seconds = BackgroundSchedule.fallbackSeconds(
            lid: controller.lid.phase, displayActive: controller.display.isActive,
            powerEvents: powerSource != nil, lidEvents: notifier != 0)
        guard check?.timeInterval != seconds.map(Double.init) else { return }
        check?.invalidate()
        check = periodic(seconds) { $0.controller.refreshPowerAndModes() }
    }

    // MARK: - Измерения и защита

    private func configureSensors(seconds: Int?, previousSeconds: Int?) {
        if seconds != previousSeconds {
            measurements?.invalidate()
            measurements = periodic(seconds) { $0.readSensors() }
        }
        guard seconds != nil else {
            guard temperature != nil else { return }
            temperature = nil
            scanning = false
            samplePending = false
            controller.temperature.disableSensors()
            return
        }

        let limits = prefs.dictionary(forKey: "limits") as? [String: Double] ?? [:]
        let limitsChanged = controller.temperature.configure(limits)
        if temperature == nil {
            let reader = Temperature()
            temperature = reader
            // До автоматического запуска режимов проверяем заданные пороги.
            if !limits.isEmpty {
                applyReadings(reader.read())
                return
            }
        }
        if limitsChanged || seconds != previousSeconds { readSensors() }
    }

    // IOHID может отвечать медленно. Не блокируем интерфейс и не копим запросы
    // при повторных нажатиях на кнопку проверки.
    func readSensors() {
        guard let reader = temperature, !scanning else { return }
        scanning = true
        sensorQueue.async { [weak self] in
            let values = reader.read()
            DispatchQueue.main.async { [weak self] in
                // При выключении и повторном включении датчиков меняется экземпляр клиента.
                guard let self, self.temperature === reader else { return }
                self.scanning = false
                self.applyReadings(values)
                if self.samplePending {
                    self.samplePending = false
                    self.saveSample()
                }
            }
        }
    }

    private func applyReadings(_ values: [String: Double]) {
        guard let reason = controller.applyReadings(values, delay: prefs.number("delay", 15)),
            prefs.bool(forKey: "notifyHeat")
        else { return }
        let content = UNMutableNotificationContent()
        content.title = AppIdentity.name
        content.body = reason
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "sensor", content: content, trigger: nil))
    }

    // MARK: - Запись графиков

    func saveSample() {
        guard let plan, controller.journal.enabled else { return }
        // Если таймеры совпали, записываем заряд и свежую температуру одной строкой.
        if plan.saveTemperature && scanning {
            samplePending = true
            return
        }
        var sample = [String: Double]()
        // Процент и состояние берём из одного снимка. При сбое не записываем устаревшие данные.
        let battery = plan.saveBattery ? controller.readBattery() : nil
        if let percent = battery?.percent, (0...100).contains(percent) { sample["%"] = Double(percent) }
        if plan.saveTemperature {
            let delta = Double(prefs.integer(forKey: "delta"))
            for (key, value) in controller.temperature.readings {
                if let last = previous[key], abs(value - last) < delta { continue }
                sample[key] = value
                previous[key] = value
            }
        }
        controller.journal.sample(sample, power: battery?.power, interval: plan.historySeconds)
    }
}
