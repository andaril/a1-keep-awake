import Foundation

/// Системные операции при обработке событий крышки. В тестах можно воспроизвести
/// подключение монитора и проверить порядок команд, не выключая физические экраны.
struct LidEnvironment {
    var closed: () -> Bool? = LidMonitor.closed
    var screens: () -> LidMonitor.Screens = LidMonitor.screens
    var sleepLocked: () -> Bool? = sleepDisabled
    var requestDisplaySleep: () throws -> Bool = {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        task.arguments = ["displaysleepnow"]
        try task.run()
        task.waitUntilExit()
        return task.terminationStatus == 0
    }
}
