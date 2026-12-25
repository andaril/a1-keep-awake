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
        precondition(journal.measurements(since: .distantPast, battery: true).isEmpty)
        precondition(!FileManager.default.fileExists(atPath: file.path))
        prefs.set(true, forKey: "logEnabled")
        journal.sample(["%": 80, "NAND": 44.25])
        journal.sample(["PMU": 53, "NAND": 47.5])
        journal.sample(["%": 72])
        let revision = journal.sampleRevision
        journal.record("Только событие")
        precondition(journal.sampleRevision == revision)
        let sensors = journal.measurements(since: .distantPast, battery: false)
        let battery = journal.measurements(since: .distantPast, battery: true)
        precondition(sensors.keys.sorted() == ["NAND", "PMU"])
        precondition(sensors["NAND"]?.map(\.value) == [44.25, 47.5])
        precondition(battery.count == 1 && battery["%"]?.map(\.value) == [80, 72])
        precondition(journal.measurements(since: .distantFuture, battery: false).isEmpty)
        journal.clear()
        precondition(journal.sampleRevision != revision)
        precondition(journal.measurements(since: .distantPast, battery: true).isEmpty)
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
        print("Проверены выборка замеров, пики на графике и статистика за неделю")
    }
}
