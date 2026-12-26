import Foundation

// Храним только две числовые величины на точку, не удерживая в памяти текст событий.
struct HistoryPoint {
    let date: Date
    let value: Double
}

struct HistorySeries {
    let points: [HistoryPoint]
    let plot: [HistoryPoint]
    let minimum: Double
    let maximum: Double
    let average: Double

    init(_ points: [HistoryPoint] = []) {
        self.points = points
        let values = points.lazy.map(\.value)
        minimum = values.min() ?? 0
        maximum = values.max() ?? 0
        average = values.reduce(0, +) / Double(max(1, points.count))
        plot = Self.envelope(points)
    }

    // Swift Charts создаёт отметку для каждой точки. Для длинного интервала оставляем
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
