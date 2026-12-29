import Foundation

/// В настройках обоих режимов храним целые минуты. Ноль выбирается только через «Бессрочно».
enum ModeDuration: String {
    case display = "displayMinutes"
    case lid = "duration"

    static let maximumMinutes = 7 * 24 * 60
    var defaultMinutes: Int { self == .display ? 0 : 120 }

    func validated(_ minutes: Int) -> Int {
        (0...Self.maximumMinutes).contains(minutes) ? minutes : defaultMinutes
    }

    func selected(in prefs: UserDefaults = .standard) -> Int {
        validated(prefs.number(rawValue, defaultMinutes))
    }

    func choices(including minutes: Int) -> [Int] {
        let presets = self == .display ? [0, 5, 15, 30, 60, 120, 240, 480] : [30, 60, 120, 240, 480, 0]
        return presets.contains(minutes) ? presets : presets + [minutes]
    }

    static func parse(_ input: String) -> Int? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count <= 2, let first = parts.first, first.allSatisfy(\.isNumber),
            let value = Int(first), value <= maximumMinutes
        else { return nil }

        var minutes = value
        if parts.count == 2 {
            let tail = parts[1]
            guard tail.count == 2, tail.allSatisfy(\.isNumber), let remainder = Int(tail), remainder < 60
            else { return nil }
            minutes = value * 60 + remainder
        }
        return (1...maximumMinutes).contains(minutes) ? minutes : nil
    }

    static func label(_ minutes: Int) -> String {
        guard minutes > 0 else { return tr("Indefinitely", "Бессрочно") }
        let hours = minutes / 60
        let remainder = minutes % 60
        if hours == 0 { return tr("\(minutes) min", "\(minutes) мин") }
        if remainder == 0 { return tr("\(hours) h", "\(hours) ч") }
        return tr("\(hours) h \(remainder) min", "\(hours) ч \(remainder) мин")
    }
}
