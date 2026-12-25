import AppKit

AppIdentity.migratePreferences()
let app = NSApplication.shared
let delegate = AppDelegate(session: Session(recovery: SleepRecovery(file: SleepRecovery.storage)))
app.delegate = delegate
app.run()
