import Foundation

enum AppIdentity {
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "a1 Keep Awake"

    // До создания Session и Journal переносим только собственные настройки старой сборки.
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
