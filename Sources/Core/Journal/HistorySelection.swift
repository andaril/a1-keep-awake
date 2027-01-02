import Foundation

struct HistorySelection {
    private static let key = "historySensors"
    private static let clearedKey = "historySensorsCleared"
    private let prefs: UserDefaults
    private(set) var names: [String]
    private(set) var selected: Set<String>

    init(_ names: [String], prefs: UserDefaults = .standard) {
        self.names = names
        self.prefs = prefs
        // В v14 пустой список означал «Все». Явный сброс отличаем отдельным флагом.
        if prefs.bool(forKey: Self.clearedKey) {
            selected = []
            return
        }
        let saved = prefs.stringArray(forKey: Self.key)
        let available = Set(names)
        let restored = saved.map { $0.isEmpty ? available : available.intersection($0) } ?? []
        selected = restored.isEmpty ? Set(names.prefix(3)) : restored
    }

    var allSelected: Bool { !names.isEmpty && selected.count == names.count }

    mutating func toggleAll() {
        guard !names.isEmpty else { return }
        selected = allSelected ? [] : Set(names)
        save([])
    }

    mutating func only(_ name: String) {
        guard names.contains(name) else { return }
        selected = [name]
        save([name])
    }

    mutating func toggle(_ name: String) {
        guard names.contains(name) else { return }
        if selected.contains(name) {
            selected.remove(name)
        } else {
            selected.insert(name)
        }
        // При смене периода некоторые датчики могут временно исчезнуть.
        let missing = Set(prefs.stringArray(forKey: Self.key) ?? []).subtracting(names)
        save(selected.union(missing).sorted())
    }

    private func save(_ names: [String]) {
        prefs.set(names, forKey: Self.key)
        prefs.set(selected.isEmpty, forKey: Self.clearedKey)
    }

    static func title(_ name: String) -> String {
        if let match = name.wholeMatch(of: #/NAND CH([0-9]+) temp/#) {
            return tr("Storage · channel ", "Накопитель · канал ") + match.1
        }
        if let match = name.wholeMatch(of: #/SOC MTR Temp ([0-9]+)/#) {
            return tr("SoC · sensor ", "SoC · датчик ") + match.1
        }
        if name.hasPrefix("PMU ") { return tr("Power · ", "Питание · ") + name.dropFirst(4) }
        return name
    }
}
