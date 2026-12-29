import Foundation

extension Tests {
    static func testLiveSettings() {
        let prefs = UserDefaults.standard
        let domain = UserDefaults.argumentDomain
        let saved = prefs.volatileDomain(forName: domain)
        defer { prefs.setVolatileDomain(saved, forName: domain) }

        let ac = BatteryReading(percent: 20, plugged: true)
        let battery = BatteryReading(percent: 20, plugged: false)
        var reading: BatteryReading? = ac
        var closed = false
        var screens = LidMonitor.Screens.external
        var sleepRequests = 0
        let environment = LidEnvironment(
            closed: { closed }, screens: { screens }, sleepLocked: { true },
            requestDisplaySleep: {
                sleepRequests += 1
                return true
            })

        func startBoth() -> SleepModeController {
            prefs.setVolatileDomain(
                [
                    "onlyAC": false, "displayAC": false, "lidAC": false, "protect": false,
                    "lidThreshold": 15, "displayThreshold": 0, "displayMinutes": 5,
                    "systemProtection": false, "stopOnOpen": false, "keepExternal": true, "dimLid": false,
                ], forName: domain)
            let modes = SleepModeController(
                journal: Journal(store: nil), environment: environment,
                readBattery: { reading })
            // Пропускаем авторизацию и запуск помощника. Системный сон не меняется.
            modes.lid.phase = .running
            modes.display.start(blockedBy: nil, closed: closed)
            modes.refreshPowerAndModes()
            precondition(modes.display.isActive && modes.lid.isActive)
            return modes
        }

        func change(_ key: String, _ value: Any, on modes: SleepModeController) {
            var values = prefs.volatileDomain(forName: domain)
            values[key] = value
            prefs.setVolatileDomain(values, forName: domain)
            modes.refreshPowerAndModes()
        }

        for isClosed in [false, true] {
            closed = isClosed
            for initial in [ac, battery] {
                reading = initial
                let modes = startBoth()
                precondition(modes.lid.keepingExternalAwake == closed)
                change("onlyAC", true, on: modes)
                if initial.plugged {
                    // Пропущено уведомление. Первый резервный запрос не получил данных.
                    reading = nil
                    modes.refreshPowerAndModes()
                    precondition(modes.plugged && modes.display.isActive && modes.lid.isActive)
                    reading = battery
                    modes.refreshPowerAndModes()
                }
                precondition(!modes.display.isActive && modes.lid.phase == .stopping)
                precondition(!modes.display.preventsIdleSleep && !modes.lid.keepingExternalAwake)
                reading = ac
                modes.refreshPowerAndModes()
                precondition(!modes.active)
            }
        }

        closed = false
        let limits = startBoth()
        let deadline = limits.nextDeadline
        change("displayMinutes", 1, on: limits)
        precondition(limits.nextDeadline == deadline)
        limits.display.stop()
        limits.display.start(blockedBy: nil, closed: false)
        guard let next = limits.nextDeadline, let started = limits.display.started else {
            preconditionFailure("Нет таймера следующего сеанса")
        }
        precondition(next == started.addingTimeInterval(60))
        precondition(limits.lid.isActive)
        change("displayMinutes", 0, on: limits)
        precondition(limits.nextDeadline == next)
        change("onlyAC", true, on: limits)
        change("onlyAC", false, on: limits)
        reading = battery
        limits.refreshPowerAndModes()
        precondition(limits.display.isActive && limits.lid.isActive)
        change("protect", true, on: limits)
        precondition(limits.lid.isActive)
        change("lidThreshold", 20, on: limits)
        precondition(limits.display.isActive && !limits.lid.isActive)
        change("displayThreshold", 20, on: limits)
        precondition(!limits.active)
        change("displayThreshold", 0, on: limits)
        limits.display.start(blockedBy: nil, closed: false)
        precondition(limits.display.isActive && limits.nextDeadline == nil)
        limits.display.stop()

        closed = true
        let monitors = startBoth()
        change("keepExternal", false, on: monitors)
        precondition(!monitors.lid.keepingExternalAwake && monitors.display.paused)
        screens = .builtInAwake
        monitors.tick()
        precondition(sleepRequests == 0)
        change("dimLid", true, on: monitors)
        monitors.tick()
        precondition(sleepRequests == 1)
        change("stopOnOpen", true, on: monitors)
        closed = false
        monitors.tick()
        precondition(monitors.display.preventsIdleSleep && !monitors.lid.isActive)
        monitors.display.stop()

        let thermal = startBoth()
        thermal.checkProtection(thermal: .serious)
        precondition(thermal.display.isActive && thermal.lid.isActive)
        change("systemProtection", true, on: thermal)
        thermal.checkProtection(thermal: .serious)
        precondition(!thermal.active)

        let sensors = startBoth()
        sensors.temperature.configure(["CPU": 85])
        change("sensorAction", SensorAction.warnOnly.rawValue, on: sensors)
        precondition(sensors.applyReadings(["CPU": 90], delay: 0) != nil)
        precondition(sensors.display.isActive && sensors.lid.isActive)
        change("sensorAction", SensorAction.stopLid.rawValue, on: sensors)
        precondition(sensors.applyReadings(["CPU": 90], delay: 0) == nil)
        precondition(sensors.display.isActive && !sensors.lid.isActive)
        change("sensorAction", SensorAction.stopBoth.rawValue, on: sensors)
        precondition(sensors.applyReadings(["CPU": 90], delay: 0) == nil)
        precondition(!sensors.active)

        testFallbackSchedule()
        print("Проверены изменения настроек в активных режимах и резервная проверка питания")
    }

    private static func testFallbackSchedule() {
        func interval(
            _ phase: LidPhase, display: Bool = false, powerEvents: Bool = true, lidEvents: Bool = true
        ) -> Int? {
            BackgroundSchedule.fallbackSeconds(
                lid: phase, displayActive: display, powerEvents: powerEvents, lidEvents: lidEvents)
        }
        precondition(interval(.idle, powerEvents: false, lidEvents: false) == nil)
        precondition(interval(.stopping) == nil)
        precondition(interval(.running) == 3 && interval(.running, display: true) == 3)
        precondition(interval(.waiting) == 60 && interval(.waiting, powerEvents: false) == 5)
        precondition(interval(.idle, display: true) == 60)
        precondition(interval(.idle, display: true, powerEvents: false) == 5)
        precondition(interval(.waiting, display: true, lidEvents: false) == 5)
        precondition(interval(.stopping, display: true) == 60)
    }
}
