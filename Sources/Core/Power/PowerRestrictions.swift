import Foundation
import IOKit.ps

/// Если IOKit временно не видит батарею, сеанс сохраняет последние известные показания.
struct BatteryReading: Equatable {
    let percent: Int?
    let plugged: Bool
    var charging: Bool?
    var sourceKnown = true
    var power: BatteryPower? {
        guard sourceKnown else { return nil }
        guard plugged else { return .battery }
        return charging.map { $0 ? .charging : .external } ?? .connected
    }

    static func current() -> BatteryReading? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for item in list {
            guard
                let source = IOPSGetPowerSourceDescription(info, item)?.takeUnretainedValue()
                    as? [String: Any],
                source["Type"] as? String == "InternalBattery"
            else { continue }
            let state = source["Power Source State"] as? String
            return BatteryReading(
                percent: source["Current Capacity"] as? Int,
                plugged: state == "AC Power", charging: source["Is Charging"] as? Bool,
                sourceKnown: state == "AC Power" || state == "Battery Power")
        }
        return nil
    }
}

/// Общие ограничения имеют приоритет над настройками отдельных режимов.
struct PowerRestrictions {
    let common: String?
    let display: String?
    let lid: String?

    init(thermal: ProcessInfo.ThermalState, plugged: Bool, onlyAC: Bool, prefs: UserDefaults = .standard) {
        let effectiveThermal = prefs.flag("systemProtection", default: true) ? thermal : .nominal
        let ac = plugged ? nil : tr("AC power required.", "Нужно питание от сети.")
        common = Self.restriction(thermal: effectiveThermal, plugged: plugged, onlyAC: onlyAC)
        display = common ?? (prefs.bool(forKey: "displayAC") ? ac : nil)
        lid = common ?? (prefs.bool(forKey: "lidAC") ? ac : nil)
    }

    static func restriction(thermal: ProcessInfo.ThermalState, plugged: Bool, onlyAC: Bool) -> String? {
        if let warning = TemperatureProtection.heatWarning(thermal) { return warning }
        return onlyAC && !plugged ? tr("AC power required.", "Нужно питание от сети.") : nil
    }
}
