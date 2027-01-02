import Foundation

@main
struct Tests {
    static func main() async throws {
        let before = PowerSnapshot(
            plugged: false,
            report:
                "System-wide power settings:\n SleepDisabled 0\n displaysleep 2 (display sleep prevented by app)"
        )
        precondition(before.displayMinutes == 2 && before.sleepDisabled == 0)
        let active = PowerSnapshot(
            plugged: true, report: "System-wide power settings:\n SleepDisabled 1\n displaysleep 0")
        precondition(active.displayMinutes == 0 && active.sleepDisabled == 1)
        precondition(PowerSnapshot(plugged: false, report: "—").sleepDisabled == nil)
        let header = "System-wide power settings:\n"
        precondition(parseSleepDisabled(header + " displaysleep 2") == false)
        for malformed in [
            "SleepDisabled", "SleepDisabled 2", "SleepDisabled 1 0", "SleepDisabled 0\nSleepDisabled 1",
        ] {
            precondition(parseSleepDisabled(header + malformed) == nil)
        }
        let csv = JournalCSV.row(date: "today", category: "sample", detail: " =1", value: -2)
        precondition(csv == "\"today\",\"sample\",\"' =1\",\"-2.0\"\n")
        precondition(JournalCSV.row(date: "", category: "", detail: "a,\"b\"").contains("\"a,\"\"b\"\"\""))
        try testHistorySeries()
        try testBackground()
        testMigration()
        testJournal()
        testProtection()
        testModeDurations()
        testDisplay()
        testLidMonitor()
        testSleepModeBehavior()
        testLiveSettings()
        try testRecoverySnapshot()
        try testSleepRestoration()
        await testUpdateCheck()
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
            precondition(ModeDuration.label(1) == (lang == "ru" ? "1 мин" : "1 min"))
            precondition(ModeDuration.label(75) == (lang == "ru" ? "1 ч 15 мин" : "1 h 15 min"))
            precondition(Set(Page.allCases.map(\.title)).count == Page.allCases.count)
            precondition(Page.allCases.compactMap(\.groupTitle).count == 2)
        }
        let idle = BackgroundSchedule(prefs, active: false)
        precondition(idle.sensorSeconds == nil && idle.historySeconds == nil)
        prefs.set(true, forKey: "temperatureGraph")
        precondition(BackgroundSchedule(prefs, active: true).historySeconds == nil)
        prefs.set(true, forKey: "sensors")
        precondition(BackgroundSchedule(prefs, active: false).historySeconds == nil)
        let active = BackgroundSchedule(prefs, active: true)
        precondition(active.sensorSeconds == 30 && active.historySeconds == 300 && active.saveTemperature)
        prefs.set(0, forKey: "historySeconds")
        precondition(BackgroundSchedule(prefs, active: true).historySeconds == 60)
        prefs.set(false, forKey: "logEnabled")
        let sensorsOnly = BackgroundSchedule(prefs, active: true)
        precondition(sensorsOnly.sensorSeconds == 30 && sensorsOnly.historySeconds == nil)
        prefs.set(false, forKey: "sensors")
        prefs.set(true, forKey: "batteryGraph")
        prefs.set(true, forKey: "logEnabled")
        let battery = BackgroundSchedule(prefs, active: true)
        precondition(battery.saveBattery && !battery.saveTemperature && battery.sensorSeconds == nil)
        var limits = TemperatureThresholds()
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
        let controller = SleepModeController(journal: Journal(store: nil))
        for i in 0...200 { controller.journal.record(String(i)) }
        precondition(controller.journal.entries.count == 200 && controller.journal.entries.last?.text == "1")
        controller.journal.clear()
        controller.observeLid(true)
        controller.observeLid(true)
        controller.observeLid(nil)
        controller.observeLid(false)
        precondition(controller.journal.entries.count == 2)
    }

    static func testProtection() {
        precondition(PowerRestrictions.restriction(thermal: .nominal, plugged: false, onlyAC: false) == nil)
        precondition(PowerRestrictions.restriction(thermal: .fair, plugged: true, onlyAC: true) == nil)
        precondition(PowerRestrictions.restriction(thermal: .serious, plugged: true, onlyAC: false) != nil)
        precondition(PowerRestrictions.restriction(thermal: .critical, plugged: true, onlyAC: true) != nil)
        precondition(PowerRestrictions.restriction(thermal: .nominal, plugged: false, onlyAC: true) != nil)
        for heat in [ProcessInfo.ThermalState.nominal, .serious, .critical] {
            let test = SleepModeController(journal: Journal(store: nil))
            test.toggleDisplay()
            test.lid.phase = heat == .critical ? .waiting : .running
            test.plugged = heat != .nominal
            let cause = test.checkProtection(thermal: heat, onlyAC: heat == .nominal)
            precondition(cause != nil && test.display.current == nil && test.lid.phase == .stopping)
            precondition(test.lid.message == cause && test.display.message == cause)
            test.plugged = true
            test.checkProtection(thermal: .nominal, onlyAC: true)
            precondition(test.display.current == nil && test.lid.phase == .stopping)
        }
        print("Проверены журнал, нагрев и отключение питания")
    }

    static func testModeDurations() {
        for (text, minutes) in [
            ("1", 1), ("0:01", 1), (" 75 ", 75), ("1:15", 75), ("8:01", 481),
            ("167:59", 10079), ("168:00", 10080), ("10080", 10080),
        ] {
            precondition(ModeDuration.parse(text) == minutes)
        }
        for text in [
            "", "0", "0:00", "-1", "+1", "1.5", ":30", "1:", "1:5", "1:60", "1:00:00", "1:+1",
            "168:01", "10081", "999999999999999999999:00", "5 min",
        ] {
            precondition(ModeDuration.parse(text) == nil)
        }

        let suite = UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        precondition(ModeDuration.display.selected(in: prefs) == 0)
        precondition(ModeDuration.lid.selected(in: prefs) == 120)
        prefs.set(1, forKey: "displayMinutes")
        prefs.set(10080, forKey: "duration")
        let restored = UserDefaults(suiteName: suite)!
        precondition(ModeDuration.display.selected(in: restored) == 1)
        precondition(ModeDuration.lid.selected(in: restored) == 10080)
        for mode in [ModeDuration.display, .lid] {
            for value in [0, 1, 60, 75, 480, 10080] {
                precondition(mode.choices(including: value).filter { $0 == value }.count == 1)
            }
            prefs.set(0, forKey: mode.rawValue)
            precondition(mode.selected(in: prefs) == 0)
            prefs.set(Int.max, forKey: mode.rawValue)
            precondition(mode.selected(in: prefs) == mode.defaultMinutes)
        }
        print("Проверены ввод длительности, границы и отдельное сохранение таймеров")
    }

    static func testDisplay() {
        let controller = SleepModeController(journal: Journal(store: nil))
        let now = Date()
        precondition(!DisplaySession(minutes: 0).expired(at: .distantFuture))
        let minute = DisplaySession(minutes: 1, now: now)
        precondition(!minute.expired(at: now.addingTimeInterval(59)))
        precondition(minute.expired(at: now.addingTimeInterval(60)))
        let timed = DisplaySession(minutes: 5, now: now)
        precondition(!timed.expired(at: now.addingTimeInterval(299)))
        precondition(timed.expired(at: now.addingTimeInterval(300)))
        precondition(DisplaySession.lowBattery(15, plugged: false, threshold: 15))
        precondition(!DisplaySession.lowBattery(16, plugged: false, threshold: 15))
        precondition(!DisplaySession.lowBattery(10, plugged: true, threshold: 15))
        precondition(!DisplaySession.lowBattery(1, plugged: false, threshold: 0))
        let before = sleepDisabled()
        UserDefaults.standard.register(defaults: ["displayThreshold": 15])
        controller.toggleDisplay()
        if !controller.displayLow {
            precondition(controller.display.current != nil && controller.lid.phase == .idle)
            precondition(sleepDisabled() == before)
            controller.plugged = false
            controller.percent = 15
            controller.tick()
            precondition(controller.display.current == nil)
            controller.toggleDisplay()
            controller.toggleDisplay()
            precondition(controller.display.current == nil && controller.lid.phase == .idle)
        }
        print("Проверены таймер дисплея, порог заряда и независимость режимов")
    }

    static func testLidMonitor() {
        var lid = LidMonitor()
        func action(
            _ closed: Bool?, _ screens: LidMonitor.Screens, dim: Bool = true, keep: Bool = false
        ) -> LidMonitor.Action {
            lid.action(closed: closed, dimBuiltIn: dim, keepExternal: keep, screens: screens)
        }
        precondition(action(false, .builtInAwake) == .system)
        precondition(action(true, .external) == .system)
        precondition(action(true, .builtInAwake) == .sleep)
        precondition(action(nil, .builtInAwake) == .system)
        precondition(action(true, .builtInAwake) == .system)
        precondition(action(false, .builtInAwake) == .system)
        precondition(action(true, .builtInAwake) == .sleep)

        // Подключение и отключение монитора без открытия крышки.
        precondition(action(true, .external, keep: true) == .keepAwake)
        precondition(action(true, .external, dim: false, keep: true) == .keepAwake)
        precondition(action(true, .external, keep: false) == .system)
        precondition(action(true, .external, keep: true) == .keepAwake)
        precondition(action(true, .builtInAwake, keep: true) == .sleep)
        precondition(action(true, .builtInAwake, keep: true) == .system)
        precondition(action(false, .external, keep: true) == .system)
        precondition(action(true, .builtInAwake, dim: false, keep: true) == .system)
        precondition(action(true, .other, keep: true) == .system)
        precondition(action(nil, .external, keep: true) == .system)
        print("Проверены настройки экранов и смена мониторов при закрытой крышке")
    }

}
