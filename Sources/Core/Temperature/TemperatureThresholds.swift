import Foundation

/// Значения сохраняются в настройках. Один выбор определяет и запрет запуска,
/// и остановку уже работающих режимов при превышении порога.
enum SensorAction: Int, CaseIterable {
    case stopBoth = 0
    case stopLid = 1
    case warnOnly = 2

    static var current: Self {
        Self(rawValue: UserDefaults.standard.integer(forKey: "sensorAction")) ?? .stopLid
    }

    var stopsDisplay: Bool { self == .stopBoth }
    var stopsLid: Bool { self != .warnOnly }

    var title: String {
        switch self {
        case .stopBoth: return tr("Stop both", "Завершить оба режима")
        case .stopLid: return tr("Stop closed-lid mode", "Завершить режим крышки")
        case .warnOnly: return tr("Warn only", "Предупредить")
        }
    }
}

/// Для каждого датчика считаем время непрерывного превышения отдельно.
struct TemperatureThresholds {
    private var since = [String: Date]()
    mutating func exceeded(_ readings: [String: Double], limits: [String: Double], delay: Int, now: Date)
        -> String?
    {
        since = since.filter { key, _ in readings[key] != nil && limits[key] != nil }
        for key in limits.keys.sorted() {
            guard let value = readings[key], let limit = limits[key], value >= limit else {
                since[key] = nil
                continue
            }
            let start = since[key] ?? now
            since[key] = start
            if now.timeIntervalSince(start) >= Double(delay) { return key }
        }
        return nil
    }
}
