import Foundation

@main
struct Tests {
    static func main() throws {
        let before = PowerSnapshot(
            plugged: false,
            report:
                "System-wide power settings:\n SleepDisabled 0\n displaysleep 2 (display sleep prevented by app)"
        )
        precondition(before.displayMinutes == 2 && before.sleepDisabled == 0)
        let active = PowerSnapshot(plugged: true, report: " SleepDisabled 1\n displaysleep 0")
        precondition(active.displayMinutes == 0 && active.sleepDisabled == 1)
        precondition(PowerSnapshot(plugged: false, report: "—").sleepDisabled == nil)
        try testHistorySeries()
        try testBackground()
        testMigration()
        testJournal()
        testProtection()
        testDisplay()
        testLidMonitor()
        try testSleepRestoration()
    }

    static func testBackground() throws {
        let suite = UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        precondition(CupAction.selected(in: prefs) == .display)
        prefs.set(true, forKey: "clickWindow")
        precondition(CupAction.selected(in: prefs) == .window)
        for action in CupAction.allCases {
            prefs.set(action.rawValue, forKey: "cupAction")
            precondition(CupAction.selected(in: prefs) == action)
        }
        let oldLanguage = UserDefaults.standard.object(forKey: "language")
        defer { UserDefaults.standard.set(oldLanguage, forKey: "language") }
        for lang in ["en", "ru"] {
            UserDefaults.standard.set(lang, forKey: "language")
            precondition(Page.status.title == (lang == "ru" ? "Статус" : "Status"))
            precondition(Set(Page.allCases.map(\.title)).count == Page.allCases.count)
            precondition(Page.allCases.compactMap(\.groupTitle).count == 2)
        }
        let idle = WorkPlan(prefs, active: false)
        precondition(idle.sensorSeconds == nil && idle.historySeconds == nil)
        prefs.set(true, forKey: "temperatureGraph")
        precondition(WorkPlan(prefs, active: true).historySeconds == nil)
        prefs.set(true, forKey: "sensors")
        precondition(WorkPlan(prefs, active: false).historySeconds == nil)
        let active = WorkPlan(prefs, active: true)
        precondition(active.sensorSeconds == 30 && active.historySeconds == 300 && active.saveTemperature)
        prefs.set(false, forKey: "logEnabled")
        let sensorsOnly = WorkPlan(prefs, active: true)
        precondition(sensorsOnly.sensorSeconds == 30 && sensorsOnly.historySeconds == nil)
        prefs.set(false, forKey: "sensors")
        prefs.set(true, forKey: "batteryGraph")
        prefs.set(true, forKey: "logEnabled")
        let battery = WorkPlan(prefs, active: true)
        precondition(battery.saveBattery && !battery.saveTemperature && battery.sensorSeconds == nil)
        var limits = Thresholds()
        let now = Date()
        func check(_ seconds: Double, _ reading: Double?) -> String? {
            limits.exceeded(
                reading.map { ["NAND": $0] } ?? [:], limits: ["NAND": 60], delay: 15,
                now: now.addingTimeInterval(seconds))
        }
        precondition(check(0, 61) == nil && check(15, nil) == nil && check(16, 60) == nil)
        precondition(check(31, 60) == "NAND" && check(32, 59) == nil)
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { try? FileManager.default.removeItem(at: path) }
        let file = path.appendingPathComponent("events.sqlite")
        let journal = Journal(store: prefs, file: file)
        prefs.set(false, forKey: "logEnabled")
        journal.record("ignored")
        journal.sample(["%": 90])
        precondition(!FileManager.default.fileExists(atPath: file.path))
        prefs.set(true, forKey: "logEnabled")
        let old = Event(id: UUID(), date: now, text: "legacy")
        prefs.set(try JSONEncoder().encode([old]), forKey: "awakeHistory")
        prefs.set(false, forKey: EventKind.lid.key)
        journal.record("ignored", .lid)
        journal.record("kept", .power)
        journal.sample(["%": 80])
        journal.close()
        precondition(journal.entries.count == 3 && journal.entries.last?.text == "legacy")
        precondition(journal.fetch(samplesOnly: true).first?.readings?["%"] == 80)
        prefs.set(false, forKey: "logEnabled")
        journal.record("off")
        journal.sample(["%": 70])
        precondition(journal.entries.count == 3)
        journal.clear()
        precondition(journal.entries.isEmpty)
        print("Проверены языки, отключение модулей, SQLite, перенос истории и пороги датчиков")
    }

    static func testMigration() {
        let legacy = UUID().uuidString
        let current = UUID().uuidString
        let store = UserDefaults(suiteName: current)!
        defer {
            store.removePersistentDomain(forName: legacy)
            store.removePersistentDomain(forName: current)
        }
        let history = Data([1, 2, 3])
        store.setPersistentDomain(
            ["onlyAC": true, "duration": 30, "awakeHistory": history, "other": true], forName: legacy)
        store.set(60, forKey: "duration")
        AppIdentity.migratePreferences(into: store, from: legacy)
        precondition(store.bool(forKey: "onlyAC"))
        precondition(store.integer(forKey: "duration") == 60)
        precondition(store.data(forKey: "awakeHistory") == history)
        precondition(store.object(forKey: "other") == nil)
        store.removeObject(forKey: "awakeHistory")
        AppIdentity.migratePreferences(into: store, from: legacy)
        precondition(store.data(forKey: "awakeHistory") == nil)
        precondition(store.persistentDomain(forName: legacy)?["awakeHistory"] as? Data == history)
        print("Проверен однократный перенос настроек и журнала")
    }

    static func testJournal() {
        let suite = "Awake.tests." + UUID().uuidString
        let storage = UserDefaults(suiteName: suite)!
        defer { storage.removePersistentDomain(forName: suite) }
        let journal = Journal(store: storage)
        journal.record("Проверка")
        precondition(Journal(store: storage).entries.first?.text == "Проверка")
        journal.clear()
        precondition(Journal(store: storage).entries.isEmpty)
        let session = Session(journal: Journal(store: nil))
        for i in 0...200 { session.journal.record(String(i)) }
        precondition(session.journal.entries.count == 200 && session.journal.entries.last?.text == "1")
        session.journal.clear()
        session.observeLid(true)
        session.observeLid(true)
        session.observeLid(nil)
        session.observeLid(false)
        precondition(session.journal.entries.count == 2)
    }

    static func testProtection() {
        precondition(Session.restriction(thermal: .nominal, plugged: false, onlyAC: false) == nil)
        precondition(Session.restriction(thermal: .fair, plugged: true, onlyAC: true) == nil)
        precondition(Session.restriction(thermal: .serious, plugged: true, onlyAC: false) != nil)
        precondition(Session.restriction(thermal: .critical, plugged: true, onlyAC: true) != nil)
        precondition(Session.restriction(thermal: .nominal, plugged: false, onlyAC: true) != nil)
        for heat in [ProcessInfo.ThermalState.nominal, .serious, .critical] {
            let test = Session(journal: Journal(store: nil))
            test.toggleDisplay()
            test.phase = heat == .critical ? .waiting : .running
            test.plugged = heat != .nominal
            let cause = test.checkProtection(thermal: heat, onlyAC: heat == .nominal)
            precondition(cause != nil && test.display == nil && test.phase == .stopping)
            precondition(test.message == cause && test.displayMessage == cause)
            test.plugged = true
            test.checkProtection(thermal: .nominal, onlyAC: true)
            precondition(test.display == nil && test.phase == .stopping)
        }
        print("Проверены журнал, нагрев и отключение питания")
    }

    static func testDisplay() {
        let session = Session(journal: Journal(store: nil))
        let now = Date()
        precondition(!DisplaySession(minutes: 0).expired(at: .distantFuture))
        let timed = DisplaySession(minutes: 5, now: now)
        precondition(!timed.expired(at: now.addingTimeInterval(299)))
        precondition(timed.expired(at: now.addingTimeInterval(300)))
        precondition(DisplaySession.lowBattery(15, plugged: false, threshold: 15))
        precondition(!DisplaySession.lowBattery(16, plugged: false, threshold: 15))
        precondition(!DisplaySession.lowBattery(10, plugged: true, threshold: 15))
        precondition(!DisplaySession.lowBattery(1, plugged: false, threshold: 0))
        let before = sleepDisabled()
        UserDefaults.standard.register(defaults: ["displayThreshold": 15])
        session.toggleDisplay()
        if !session.displayLow {
            precondition(session.display != nil && session.phase == .idle)
            precondition(sleepDisabled() == before)
            session.plugged = false
            session.percent = 15
            session.tick()
            precondition(session.display == nil)
            session.toggleDisplay()
            session.toggleDisplay()
            precondition(session.display == nil && session.phase == .idle)
        }
        print("Проверены таймер дисплея, порог заряда и независимость режимов")
    }

    static func testLidMonitor() {
        print(
            "Крышка закрыта", LidMonitor.closed() as Any, "Активен только встроенный экран",
            LidMonitor.onlyInternalAwake())
        var lid = LidMonitor()
        precondition(!lid.shouldSleep(closed: false, internalOnly: true))
        precondition(!lid.shouldSleep(closed: true, internalOnly: false))
        precondition(lid.shouldSleep(closed: true, internalOnly: true))
        precondition(!lid.shouldSleep(closed: nil, internalOnly: true))
        precondition(!lid.shouldSleep(closed: true, internalOnly: true))
        precondition(!lid.shouldSleep(closed: false, internalOnly: true))
        precondition(lid.shouldSleep(closed: true, internalOnly: true))
    }

    // Подменяем pmset до запуска скрипта. Проверяем и возврат сна после
    // закрытия канала, и отказ менять чужой запрет сна.
    static func testSleepRestoration() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let state = dir.appendingPathComponent("flag")
        let mock = #"""
            mock() {
              if [[ $1 == -g ]]; then
                echo "System-wide power settings:"
                echo " SleepDisabled $(cat flag)"
              else
                echo "$3" >flag
              fi
            }
            """# + "\n" + guardScript.replacingOccurrences(of: "pmset ", with: "mock ")
        precondition(!mock.contains("pmset"))
        for initial in ["0", "1"] {
            try initial.write(to: state, atomically: true, encoding: .utf8)
            let cat = Process()
            let pipe = Pipe()
            let p = Process()
            cat.executableURL = URL(fileURLWithPath: "/bin/cat")
            cat.standardInput = pipe
            try cat.run()
            p.currentDirectoryURL = dir
            p.executableURL = URL(fileURLWithPath: "/bin/zsh")
            p.arguments = ["-f", "-c", mock, "awake", String(cat.processIdentifier)]
            try p.run()
            Thread.sleep(forTimeInterval: 0.5)
            let active = try String(contentsOf: state, encoding: .utf8)
            precondition(active.hasPrefix("1"))
            try pipe.fileHandleForWriting.close()
            cat.waitUntilExit()
            p.waitUntilExit()
            let end = try String(contentsOf: state, encoding: .utf8)
            precondition(end.hasPrefix(initial) && p.terminationStatus == (initial == "0" ? 0 : 10))
            print("Проверено", initial, "→ 1 →", initial)
        }
    }
}
