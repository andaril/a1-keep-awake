import Foundation

/// Нулевая длительность означает бессрочный режим. Пауза при закрытой
/// крышке снимает запрет гасить дисплей, но не сдвигает срок окончания.
struct DisplaySession {
    let deadline: Date?

    init(minutes: Int, now: Date = Date()) {
        deadline = minutes > 0 ? now.addingTimeInterval(Double(minutes) * 60) : nil
    }

    func expired(at now: Date) -> Bool { deadline.map { now >= $0 } ?? false }

    static func lowBattery(_ percent: Int?, plugged: Bool, threshold: Int) -> Bool {
        guard !plugged, threshold > 0, let percent else { return false }
        return percent <= threshold
    }
}
