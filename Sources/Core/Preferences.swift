import Foundation

var russian: Bool {
    switch UserDefaults.standard.string(forKey: "language") {
    case "ru": return true
    case "en": return false
    default: return Locale.preferredLanguages.first?.hasPrefix("ru") == true
    }
}
func tr(_ english: String, _ russianText: String) -> String { russian ? russianText : english }

enum CupAction: String, CaseIterable {
    case display, lid, window

    static func selected(in prefs: UserDefaults = .standard) -> CupAction {
        // До появления списка выбор хранился как флажок «Открыть окно».
        if let value = prefs.string(forKey: "cupAction"), let action = CupAction(rawValue: value) {
            return action
        }
        return prefs.bool(forKey: "clickWindow") ? .window : .display
    }

    var title: String {
        switch self {
        case .display: return tr("Keep display on", "Не гасить дисплей")
        case .lid: return tr("Run with lid closed", "Работа с закрытой крышкой")
        case .window: return tr("Open main window", "Открыть главное окно")
        }
    }
}

enum Page: String, CaseIterable, Identifiable {
    case status, history, settings, modes, temperature, logging, recovery, guide, help, blockers, commands,
        about
    var groupTitle: String? {
        switch self {
        case .settings: return tr("Settings", "Настройки")
        case .guide: return tr("Help", "Помощь")
        default: return nil
        }
    }
    var id: String { rawValue }
    var title: String {
        switch self {
        case .status: return tr("Status", "Статус")
        case .settings: return tr("General", "Общие")
        case .modes: return tr("Modes", "Режимы")
        case .temperature: return tr("Temperature", "Температура")
        case .recovery: return tr("Recovery", "Восстановление")
        case .logging: return tr("Recording", "Запись данных")
        case .blockers: return tr("Sleep blockers", "Блокировки сна")
        case .commands: return tr("Commands", "Команды")
        case .about: return tr("About", "О программе")
        case .guide: return tr("How it works", "Пояснения")
        case .history: return tr("History", "Журнал")
        case .help: return tr("Power settings", "Питание macOS")
        }
    }
    var symbol: String {
        switch self {
        case .status: return "gauge.with.dots.needle.67percent"
        case .settings: return "gearshape"
        case .guide: return "info.circle"
        case .history: return "clock.arrow.circlepath"
        case .help: return "bolt.circle"
        case .modes: return "switch.2"
        case .temperature: return "thermometer.medium"
        case .recovery: return "arrow.counterclockwise.circle"
        case .logging: return "externaldrive"
        case .blockers: return "moon.zzz"
        case .commands: return "terminal"
        case .about: return "app.badge"
        }
    }
}

extension UserDefaults {
    func flag(_ key: String, default value: Bool = false) -> Bool { object(forKey: key) as? Bool ?? value }
    func number(_ key: String, _ fallback: Int) -> Int { object(forKey: key) as? Int ?? fallback }
}

// Измерения и запись независимы. История температуры требует включённого датчика.
struct WorkPlan: Equatable {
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
}

struct Thresholds {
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
