import Foundation

enum BatteryPower: String, Codable {
    case battery, charging, external, connected
}

struct HistoryPoint {
    let date: Date
    let value: Double
    var power: BatteryPower?
    var interval: Int32 = 0

    func precedesGap(to next: HistoryPoint) -> Bool {
        interval > 0 && next.date.timeIntervalSince(date) > Double(interval) * 1.5
    }
}

struct PowerSpan {
    let start: Date
    var end: Date
    let power: BatteryPower
}

struct HistorySeries {
    let points: [HistoryPoint]
    let segments: [[HistoryPoint]]
    var plot: [HistoryPoint] { segments.count == 1 ? segments[0] : segments.flatMap { $0 } }
    let spans: [PowerSpan]
    let minimum: Double
    let maximum: Double
    let average: Double

    init(_ points: [HistoryPoint] = []) {
        self.points = points
        let values = points.lazy.map(\.value)
        minimum = values.min() ?? 0
        maximum = values.max() ?? 0
        average = values.reduce(0, +) / Double(max(1, points.count))
        if points.contains(where: { $0.interval > 0 }) {
            spans = Self.powerSpans(points)
            var start = 0
            var parts = [[HistoryPoint]]()
            for i in points.indices.dropFirst() where points[i - 1].precedesGap(to: points[i]) {
                parts.append(Self.envelope(Array(points[start..<i])))
                start = i
            }
            parts.append(Self.envelope(Array(points[start...])))
            segments = parts
        } else {
            spans = []
            segments = [Self.envelope(points)]
        }
    }

    func nearest(to date: Date) -> HistoryPoint? {
        guard let last = points.last else { return nil }
        var left = 0
        var right = points.count
        while left < right {
            let mid = (left + right) / 2
            if points[mid].date < date { left = mid + 1 } else { right = mid }
        }
        if left == points.count { return last }
        if left == 0 { return points[0] }
        return points[left].date.timeIntervalSince(date) < date.timeIntervalSince(points[left - 1].date)
            ? points[left] : points[left - 1]
    }

    // Состояния берём до прореживания. Не закрашиваем паузы и старые записи без источника.
    private static func powerSpans(_ points: [HistoryPoint]) -> [PowerSpan] {
        var spans = [PowerSpan]()
        for i in points.indices {
            let point = points[i]
            guard let power = point.power else { continue }
            let next = i + 1 < points.count ? points[i + 1] : point
            let end = point.interval > 0 && !point.precedesGap(to: next) ? next.date : point.date
            if let last = spans.last, last.power == power && last.end == point.date {
                spans[spans.count - 1].end = end
            } else {
                spans.append(PowerSpan(start: point.date, end: end, power: power))
            }
        }
        return spans
    }

    // Для длинного интервала оставляем
    // начало, конец и оба экстремума каждой группы в исходном порядке.
    // Статистика и экспорт всегда используют все измерения.
    private static func envelope(_ points: [HistoryPoint]) -> [HistoryPoint] {
        let groups = 400
        guard points.count > 2 * groups + 2 else { return points }
        let end = points.count - 1
        let step = (end - 1 + groups - 1) / groups
        var result = [points[0]]
        for start in stride(from: 1, to: end, by: step) {
            var low = start
            var high = start
            for index in start..<min(end, start + step) {
                if points[index].value < points[low].value { low = index }
                if points[index].value > points[high].value { high = index }
            }
            result.append(points[min(low, high)])
            if low != high { result.append(points[max(low, high)]) }
        }
        result.append(points[end])
        return result
    }
}
