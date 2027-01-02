import Foundation
import SQLite3

enum HistorySource: Sendable {
    case file(URL)
    case memory([Event])

    // Асинхронный вход без привязки к главному потоку. Отмена SwiftUI останавливает и выборку.
    func load(since: Date, battery: Bool) async throws -> [String: HistorySeries] {
        let readings = try measurements(since: since, battery: battery)
        return try readings.mapValues { points in
            try Task.checkCancellation()
            return HistorySeries(points)
        }
    }

    func measurements(since: Date, battery: Bool) throws -> [String: [HistoryPoint]] {
        var result = [String: [HistoryPoint]]()
        var changes = [Event]()
        switch self {
        case .memory(let events):
            if battery { changes = events.filter { $0.readings == nil } }
            for event in events where event.date >= since {
                guard let readings = event.readings else { continue }
                for (key, value) in readings where (key == "%") == battery {
                    result[key, default: []].append(
                        HistoryPoint(
                            date: event.date, value: value,
                            power: battery ? event.power : nil,
                            interval: battery ? Int32(clamping: event.interval ?? 0) : 0))
                }
            }
        case .file(let url):
            try read(url, since: since, battery: battery, into: &result, changes: &changes)
        }
        // ORDER BY внутри CTE определяет выборку, но не порядок после json_each.
        for key in Array(result.keys) {
            try Task.checkCancellation()
            result[key]?.reverse()
            result[key]?.sort { $0.date < $1.date }
        }
        if !changes.isEmpty, result["%"] != nil {
            Self.restorePower(in: &result["%", default: []], changes: changes)
        }
        return result
    }

    private func read(
        _ url: URL, since: Date, battery: Bool, into result: inout [String: [HistoryPoint]],
        changes: inout [Event]
    )
        throws
    {
        var db: OpaquePointer?
        var stmt: OpaquePointer?
        defer {
            sqlite3_finalize(stmt)
            sqlite3_close_v2(db)
        }
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            throw CocoaError(.fileReadUnknown)
        }
        sqlite3_busy_timeout(db, 1000)
        // Сначала ограничиваем выборку неделей, затем раскрываем только нужные поля JSON.
        let source = """
            WITH samples AS (
                SELECT t, CAST(data AS TEXT) AS payload FROM history
                WHERE t >= ? AND sample = 1 ORDER BY t DESC, rowid DESC LIMIT 10080
            )
            """
        let query =
            battery
            ? """
            SELECT t, '%', json_extract(payload, '$.readings.%'), json_extract(payload, '$.power'),
                json_extract(payload, '$.interval') FROM samples WHERE json_valid(payload)
            """
            : """
            SELECT t, key, value FROM samples,
                json_each(CASE WHEN json_valid(payload) THEN payload END, '$.readings')
            WHERE key != '%'
            """
        guard sqlite3_prepare_v2(db, source + "\n" + query, -1, &stmt, nil) == SQLITE_OK else {
            throw CocoaError(.fileReadCorruptFile)
        }
        sqlite3_bind_double(stmt, 1, since.timeIntervalSince1970)
        while true {
            try Task.checkCancellation()
            let status = sqlite3_step(stmt)
            if status == SQLITE_DONE { break }
            guard status == SQLITE_ROW else { throw CocoaError(.fileReadUnknown) }
            guard [SQLITE_INTEGER, SQLITE_FLOAT].contains(sqlite3_column_type(stmt, 2)),
                let key = sqlite3_column_text(stmt, 1)
            else { continue }
            let date = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 0))
            let value = sqlite3_column_double(stmt, 2)
            guard value.isFinite, !battery || (0...100).contains(value) else { continue }
            var point = HistoryPoint(date: date, value: value)
            if battery {
                if let state = sqlite3_column_text(stmt, 3) {
                    point.power = BatteryPower(rawValue: String(cString: state))
                }
                point.interval = sqlite3_column_int(stmt, 4)
            }
            result[String(cString: key), default: []].append(point)
        }
        guard battery, let points = result["%"], points.contains(where: { $0.interval == 0 }),
            let first = points.map(\.date).min(), let last = points.map(\.date).max()
        else { return }
        changes = try Self.powerEvents(db, first: first, last: last)
    }

    // В старых измерениях был только процент. Нужен также последний переход до начала графика.
    private static func powerEvents(_ db: OpaquePointer?, first: Date, last: Date) throws -> [Event] {
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        let query = "SELECT data FROM history WHERE sample=0 AND t<=? ORDER BY t DESC, rowid DESC"
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else {
            throw CocoaError(.fileReadUnknown)
        }
        sqlite3_bind_double(stmt, 1, last.timeIntervalSince1970)
        let decoder = JSONDecoder()
        var changes = [Event]()
        while true {
            try Task.checkCancellation()
            let status = sqlite3_step(stmt)
            if status == SQLITE_DONE { break }
            guard status == SQLITE_ROW, let bytes = sqlite3_column_blob(stmt, 0) else {
                throw CocoaError(.fileReadUnknown)
            }
            let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(stmt, 0)))
            guard let event = try? decoder.decode(Event.self, from: data),
                event.kind == EventKind.power.rawValue || event.kind == EventKind.app.rawValue
            else { continue }
            changes.append(event)
            if event.date <= first { break }
        }
        return changes
    }

    // Источник из журнала не доказывает зарядку. Не переносим его через перезапуск приложения.
    private static func restorePower(in points: inout [HistoryPoint], changes: [Event]) {
        let events = changes.sorted { $0.date < $1.date }
        var power: BatteryPower?
        var index = 0
        let intervals = zip(points, points.dropFirst()).compactMap { a, b -> Double? in
            let delta = b.date.timeIntervalSince(a.date)
            return a.interval == 0 && (1...5400).contains(delta) ? delta : nil
        }.sorted()
        let interval = intervals.isEmpty ? 0 : Int32(min(3600, intervals[intervals.count / 2].rounded()))
        for i in points.indices where points[i].interval == 0 && points[i].power == nil {
            while index < events.count && events[index].date <= points[i].date {
                let event = events[index]
                index += 1
                if event.kind == EventKind.app.rawValue { power = nil }
                guard event.kind == EventKind.power.rawValue else { continue }
                switch event.text {
                case "Connected to power.", "Питание от сети.": power = .connected
                case "Running on battery.", "Питание от аккумулятора.": power = .battery
                default: power = nil
                }
            }
            points[i].power = power
            points[i].interval = interval
        }
    }
}
