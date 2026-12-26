import AppKit

AppIdentity.migratePreferences()
let app = NSApplication.shared
let delegate = AppDelegate(
    controller: SleepModeController(recovery: SleepRecovery(file: SleepRecovery.storage)))
app.delegate = delegate
app.run()
