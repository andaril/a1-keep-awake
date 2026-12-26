import Foundation

// Измерения и запись независимы. История температуры требует включённого датчика.
struct BackgroundSchedule: Equatable {
    let sensorSeconds: Int?
    let historySeconds: Int?
    let saveTemperature: Bool
    let saveBattery: Bool
    init(_ prefs: UserDefaults, active: Bool) {
        let sensors = prefs.bool(forKey: "sensors")
        let log =
            prefs.flag("logEnabled", default: true) && (active || !prefs.flag("activeHistory", default: true))
        saveTemperature = log && sensors && prefs.bool(forKey: "temperatureGraph")
        saveBattery = log && prefs.bool(forKey: "batteryGraph")
        sensorSeconds = sensors ? max(5, prefs.number("sensorSeconds", 30)) : nil
        historySeconds = saveTemperature || saveBattery ? max(60, prefs.number("historySeconds", 300)) : nil
    }

    // Рабочая подписка не гарантирует доставку каждого события macOS.
    static func fallbackSeconds(lid: LidPhase, displayActive: Bool, powerEvents: Bool, lidEvents: Bool)
        -> Int?
    {
        if lid == .running { return 3 }
        guard displayActive || lid == .waiting else { return nil }
        if !powerEvents || (displayActive && !lidEvents) { return 5 }
        return 60
    }
}
