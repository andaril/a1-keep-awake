import Combine
import Foundation

extension Tests {
    // Только временные настройки процесса. Фаза крышки задаётся напрямую,
    // поэтому ни один из этих сценариев не запускает привилегированный помощник.
    static func testSleepModeBehavior() {
        let prefs = UserDefaults.standard
        let domain = UserDefaults.argumentDomain
        let saved = prefs.volatileDomain(forName: domain)
        defer { prefs.setVolatileDomain(saved, forName: domain) }

        func configure(_ changes: [String: Any]) {
            var values: [String: Any] = [
                "displayThreshold": 0, "displayMinutes": 5, "onlyAC": false,
                "displayAC": false, "lidAC": false, "systemProtection": false,
            ]
            values.merge(changes) { _, new in new }
            prefs.setVolatileDomain(values, forName: domain)
        }

        configure(["keepExternal": true, "dimLid": true, "stopOnOpen": false, "protect": false])
        testMonitorTransitions()

        // Раздельные ограничения не должны останавливать соседний режим.
        for displayAC in [false, true] {
            for lidAC in [false, true] {
                configure([:])
                let controller = SleepModeController(journal: Journal(store: nil))
                controller.toggleDisplay()
                let deadline = controller.nextDeadline
                precondition(deadline != nil)
                controller.lid.phase = .running
                controller.plugged = false
                configure(["displayAC": displayAC, "lidAC": lidAC])
                let common = controller.checkProtection(thermal: .serious, onlyAC: false)
                precondition(common == nil)
                precondition(controller.nextDeadline == (displayAC ? nil : deadline))
                precondition(controller.lid.phase == (lidAC ? .stopping : .running))
                controller.display.stop()
                controller.lid.stop()
            }
        }

        for stopOnOpen in [false, true] {
            configure(["stopOnOpen": stopOnOpen])
            let controller = SleepModeController(journal: Journal(store: nil))
            controller.lid.phase = .running
            controller.observeLid(true)
            controller.observeLid(nil)
            precondition(controller.lastLid == true && controller.lid.phase == .running)
            controller.observeLid(false)
            precondition(controller.lid.phase == (stopOnOpen ? .stopping : .running))
            controller.lid.stop()
            controller.lid.stop("duplicate")
            precondition(controller.lid.phase == .stopping && controller.lid.message != "duplicate")
        }

        for action in [0, 1, 2] {
            configure(["sensorAction": action])
            let controller = SleepModeController(journal: Journal(store: nil))
            controller.temperature.configure(["CPU": 85])
            let reason = controller.applyReadings(["CPU": 90], delay: 0)
            guard let reason else { preconditionFailure("Нет предупреждения о нагреве") }
            precondition(controller.applyReadings(["CPU": 91], delay: 0) == nil)
            precondition(controller.applyReadings(["CPU": 90], delay: 0) == nil)
            controller.toggleDisplay()
            precondition((controller.display.current == nil) == (action == 0))
            precondition(controller.display.message == (action == 0 ? reason : ""))
            controller.temperature.disableSensors()
            precondition(!controller.temperature.limitReached && controller.temperature.warning.isEmpty)
            controller.display.stop()
        }

        configure(["protect": true, "lidThreshold": 15])
        let controller = SleepModeController(journal: Journal(store: nil))
        controller.plugged = false
        controller.percent = 15
        precondition(controller.lidBatteryLow)
        controller.plugged = true
        precondition(!controller.lidBatteryLow)
        controller.plugged = false
        controller.percent = 16
        precondition(!controller.lidBatteryLow)
        print("Проверены независимость режимов, открытие крышки, повторная остановка и пороги")
    }

    private static func testMonitorTransitions() {
        var closed = false
        var screens = LidMonitor.Screens.builtInAwake
        var requests = 0
        weak var owner: SleepModeController?
        let environment = LidEnvironment(
            closed: { closed }, screens: { screens }, sleepLocked: { true },
            requestDisplaySleep: {
                precondition(owner?.display.preventsIdleSleep == false)
                precondition(owner?.lid.keepingExternalAwake == false)
                requests += 1
                return true
            })
        do {
            let controller = SleepModeController(journal: Journal(store: nil), environment: environment)
            owner = controller
            var updates = 0
            let observer = controller.objectWillChange.sink { updates += 1 }
            defer { observer.cancel() }
            controller.lid.phase = .running
            precondition(updates > 0)
            updates = 0
            controller.display.start(blockedBy: nil, closed: false)
            precondition(controller.display.preventsIdleSleep && updates > 0)
            let deadline = controller.nextDeadline
            precondition(deadline != nil)

            closed = true
            controller.tick()
            controller.tick()
            precondition(requests == 1 && controller.display.paused)
            screens = .external
            controller.tick()
            precondition(controller.lid.keepingExternalAwake && requests == 1)
            screens = .builtInAwake
            controller.tick()
            precondition(requests == 2 && controller.nextDeadline == deadline)
            closed = false
            controller.tick()
            precondition(controller.display.preventsIdleSleep && controller.nextDeadline == deadline)
            controller.display.update(closed: false, lowBattery: false, now: .distantFuture)
            precondition(!controller.display.isActive && controller.lid.isActive)

            screens = .external
            closed = true
            controller.tick()
            precondition(controller.lid.keepingExternalAwake)
            controller.lid.stop()
            precondition(!controller.lid.keepingExternalAwake && requests == 2)
        }
        precondition(owner == nil, "Контроллер удерживается после завершения работы")
    }
}
