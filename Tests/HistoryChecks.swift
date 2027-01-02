import Foundation

extension Tests {
    static func testHistorySeries() throws {
        let suite = UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let file = URL.temporaryDirectory.appendingPathComponent(suite)
        defer { try? FileManager.default.removeItem(at: file) }
        let journal = Journal(store: prefs, file: file)
        prefs.set(false, forKey: "logEnabled")
        precondition(journal.entries.isEmpty)
        precondition(
            (try? journal.chartSource().measurements(since: .distantPast, battery: true))?.isEmpty == true)
        precondition(!FileManager.default.fileExists(atPath: file.path))
        prefs.set(true, forKey: "logEnabled")
        journal.sample(["%": 80, "NAND": 44.25])
        journal.sample(["PMU": 53, "NAND": 47.5])
        journal.sample(["%": 72])
        let revision = journal.sampleRevision
        journal.record("Только событие")
        precondition(journal.sampleRevision == revision)
        let sensors = try journal.chartSource().measurements(since: .distantPast, battery: false)
        let battery = try journal.chartSource().measurements(since: .distantPast, battery: true)
        precondition(sensors.keys.sorted() == ["NAND", "PMU"])
        precondition(sensors["NAND"]?.map(\.value) == [44.25, 47.5])
        precondition(battery.count == 1 && battery["%"]?.map(\.value) == [80, 72])
        precondition(battery["%"]?.first?.power == nil)
        journal.sample(["%": 72], power: .charging, interval: 60)
        journal.sample(["%": 72], power: .external, interval: 60)
        journal.sample(["%": 72], power: .battery, interval: 60)
        journal.sample(["PMU": 43], power: .charging, interval: 60)
        journal.close()
        let reloaded = try journal.chartSource().measurements(since: .distantPast, battery: true)
        precondition(reloaded["%"]?.compactMap(\.power) == [.charging, .external, .battery])
        precondition(reloaded["%"]?.last?.interval == 60)
        precondition(journal.entries.first?.power == nil)
        precondition(BatteryReading(percent: 90, plugged: true).power == .connected)
        precondition(BatteryReading(percent: 90, plugged: false, sourceKnown: false).power == nil)
        precondition(BatteryReading(percent: 90, plugged: true, charging: false).power == .external)
        precondition(BatteryReading(percent: 90, plugged: true, charging: true).power == .charging)
        precondition(BatteryReading(percent: 90, plugged: false, charging: false).power == .battery)
        precondition(
            (try? journal.chartSource().measurements(since: .distantFuture, battery: false))?.isEmpty == true)
        journal.clear()
        precondition(journal.sampleRevision != revision)
        precondition(
            (try? journal.chartSource().measurements(since: .distantPast, battery: true))?.isEmpty == true)
        let emptySize = journal.size
        journal.record(String(repeating: "A", count: 65536))
        precondition(journal.size > emptySize)
        journal.clear()
        precondition(journal.size <= emptySize)
        journal.close()

        let points = (0..<10080).map { index in
            HistoryPoint(
                date: Date(timeIntervalSince1970: Double(index)),
                value: index == 55 ? 90 : index == 56 ? 20 : 50)
        }
        let series = HistorySeries(points)
        precondition(series.points.count == points.count && series.plot.count <= 802)
        precondition(
            series.plot.first?.date == points.first?.date && series.plot.last?.date == points.last?.date)
        precondition(series.minimum == 20 && series.maximum == 90)
        precondition(series.average == (50.0 * 10080 + 10) / 10080)
        precondition(series.plot.map(\.value).filter { $0 != 50 } == [90, 20])
        precondition(series.nearest(to: .distantPast)?.date == points.first?.date)
        precondition(series.nearest(to: .distantFuture)?.date == points.last?.date)
        precondition(series.nearest(to: points[55].date.addingTimeInterval(0.6))?.value == 20)
        precondition(HistorySeries().nearest(to: Date()) == nil)
        let states: [BatteryPower?] = [nil, .charging, .charging, .external, .battery, nil]
        let samples = states.enumerated().map { i, power in
            HistoryPoint(
                date: Date(timeIntervalSince1970: Double(i * 60 + (i > 3 ? 3600 : 0))),
                value: 80, power: power, interval: 60)
        }
        let history = HistorySeries(samples)
        precondition(history.segments.map(\.count) == [4, 2])
        precondition(history.spans.map(\.power) == [.charging, .external, .battery])
        precondition(history.spans[0].start == samples[1].date && history.spans[0].end == samples[3].date)
        precondition(history.spans[1].end == samples[3].date)
        precondition(HistorySeries([samples[1]]).spans.count == 1)
        testSensorSelection(prefs)
        try testLegacyPower()
        print("Проверены выборка замеров, пики на графике и статистика за неделю")
    }

    private static func testSensorSelection(_ prefs: UserDefaults) {
        let names = ["A", "B", "C", "D"]
        func restore(_ list: [String]) -> HistorySelection { HistorySelection(list, prefs: prefs) }
        var choice = restore(names)
        precondition(choice.selected == ["A", "B", "C"])
        choice.only("D")
        choice.toggle("Invalid")
        precondition(restore(names).selected == ["D"])
        precondition(restore(["A"]).selected == ["A"])
        precondition(restore(names).selected == ["D"])
        choice.toggle("A")
        precondition(restore(names).selected == ["A", "D"])
        var partial = restore(["A", "B"])
        partial.toggle("B")
        precondition(restore(names).selected == ["A", "B", "D"])
        choice.toggleAll()
        precondition(restore(names + ["E"]).selected == Set(names + ["E"]))
        choice.toggleAll()
        precondition(choice.selected.isEmpty && restore(names + ["E"]).selected.isEmpty)
        choice.toggle("B")
        precondition(restore(names).selected == ["B"])
        choice.toggle("B")
        precondition(restore(names).selected.isEmpty)
        choice.toggleAll()
        precondition(restore(names).allSelected)
        choice.only("C")
        precondition(restore(names).selected == ["C"])
        precondition(restore([]).selected.isEmpty)
        precondition(HistorySelection.title("custom") == "custom")
        precondition(HistorySelection.title("NAND CH1 temp").hasSuffix("1"))
        precondition(HistorySelection.title("SOC MTR Temp 12").hasSuffix("12"))
    }

    private static func testLegacyPower() throws {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let journal = Journal(store: nil, file: url)
        journal.record("Питание от сети.", .power)
        let start = Date()
        journal.sample(["%": 77])
        journal.record("Running on battery.", .power)
        journal.sample(["%": 76])
        journal.record("Connected to power.", .power)
        journal.sample(["%": 80], power: .external, interval: 60)
        journal.sample(["%": 80], interval: 60)
        journal.record("Quitting a1 Keep Awake.", .app)
        journal.sample(["%": 81])
        let result = try journal.chartSource().measurements(since: start, battery: true)
        precondition(result["%"]?.map(\.power) == [.connected, .battery, .external, nil, nil])
        precondition(journal.entries.last?.kind == EventKind.power.rawValue)
        journal.close()
        var events = [
            Event(
                id: UUID(), date: Date(timeIntervalSince1970: 0),
                text: "Connected to power.", kind: EventKind.power.rawValue)
        ]
        for i in 1...3 {
            let time = Date(timeIntervalSince1970: Double(300 * i))
            events.append(Event(id: UUID(), date: time, text: "", readings: ["%": 85]))
        }
        let old = try HistorySource.memory(events).measurements(since: .distantPast, battery: true)
        let history = HistorySeries(old["%"] ?? [])
        precondition(history.spans.count == 1 && history.spans[0].power == .connected)
        precondition(history.spans[0].end.timeIntervalSince(history.spans[0].start) == 600)
    }
}
