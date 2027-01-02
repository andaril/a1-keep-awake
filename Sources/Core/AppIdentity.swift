import Foundation

enum AppIdentity {
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "a1 Keep Awake"

    // В окне и на странице «О программе» используем одну версию.
    static var version: String { buildNumber.map { "v\($0)" } ?? "—" }

    static var buildNumber: Int? {
        guard let number = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
            let value = Int(number), value > 0
        else { return nil }
        return value
    }

    // До создания SleepModeController и Journal переносим только собственные настройки старой сборки.
    // Метка не позволяет повторно импортировать уже очищенный журнал.
    static func migratePreferences(
        into defaults: UserDefaults = .standard, from legacyID: String = "local.a1.Awake"
    ) {
        let marker = "didMigrateAwakePreferences"
        guard !defaults.bool(forKey: marker) else { return }
        if let legacy = defaults.persistentDomain(forName: legacyID) {
            let keys = [
                "auto", "top", "protect", "onlyAC", "duration", "displayMinutes", "displayThreshold",
                "awakeHistory",
            ]
            for key in keys where defaults.object(forKey: key) == nil {
                if let value = legacy[key] { defaults.set(value, forKey: key) }
            }
        }
        defaults.set(true, forKey: marker)
    }
}
