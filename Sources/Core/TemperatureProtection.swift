import Combine
import Foundation

/// Системная оценка нагрева и настраиваемые пороги датчиков независимы.
/// Предупреждение о недоступном датчике само по себе не останавливает режимы.
final class TemperatureProtection: ObservableObject {
    private let journal: Journal
    private var lastThermal: ProcessInfo.ThermalState?
    private var thresholds = TemperatureThresholds()
    private var limits = [String: Double]()
    @Published private(set) var thermalState = ProcessInfo.processInfo.thermalState
    @Published private(set) var readings = [String: Double]()
    @Published private(set) var warning = ""
    private(set) var limitReached = false

    init(journal: Journal) { self.journal = journal }

    static func heatWarning(_ thermal: ProcessInfo.ThermalState) -> String? {
        switch thermal {
        case .critical: return tr("Critical thermal state.", "Критический нагрев Mac.")
        case .serious: return tr("High thermal load.", "Сильный нагрев Mac.")
        default: return nil
        }
    }

    func recordThermalState(_ thermal: ProcessInfo.ThermalState) {
        if thermal != thermalState { thermalState = thermal }
        guard thermal != lastThermal else { return }
        if let reason = Self.heatWarning(thermal) {
            journal.record(reason, .heat)
        } else if lastThermal == .serious || lastThermal == .critical {
            journal.record(
                tr("Thermal state returned to a safe range.", "Нагрев снизился до допустимого уровня."),
                .heat)
        }
        lastThermal = thermal
    }

    @discardableResult
    func configure(_ newLimits: [String: Double]) -> Bool {
        guard limits != newLimits else { return false }
        limits = newLimits
        thresholds = TemperatureThresholds()
        return true
    }

    func disableSensors() {
        limits = [:]
        thresholds = TemperatureThresholds()
        readings = [:]
        warning = ""
        limitReached = false
    }

    // Возвращаем сигнал при каждом превышении, а уведомляем лишь при первом.
    func evaluate(_ values: [String: Double], delay: Int, now: Date = Date()) -> (
        reason: String, first: Bool
    )? {
        if readings != values { readings = values }
        let wasBlocked = limitReached
        let exceeded = thresholds.exceeded(
            values, limits: limits, delay: delay, now: now)
        limitReached = exceeded != nil
        guard let key = exceeded, let temp = values[key] else {
            let warning =
                values.isEmpty || limits.keys.contains(where: { values[$0] == nil })
                ? tr(
                    "Some readings are unavailable. Check sensor limits.",
                    "Не все показания доступны. Проверьте пороги датчиков.") : ""
            if self.warning != warning { self.warning = warning }
            return nil
        }
        let reason = "\(key) · \(String(format:"%.1f",temp)) °C · " + tr("Limit reached", "Достигнут порог")
        if self.warning != reason { self.warning = reason }
        if !wasBlocked { journal.record(reason, .protection) }
        return (reason, !wasBlocked)
    }
}
