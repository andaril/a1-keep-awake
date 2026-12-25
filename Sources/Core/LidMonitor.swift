import CoreGraphics
import IOKit

/// Одна команда отключения экрана на каждое закрытие крышки.
/// Неизвестное состояние датчика не сбрасывает признак уже отправленной команды.
struct LidMonitor {
    private var handled = false

    static func closed() -> Bool? {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return nil }
        defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, nil, 0)?
            .takeRetainedValue() as? Bool
    }

    // displaysleepnow гасит все дисплеи, поэтому при внешнем мониторе пропускаем команду.
    static func onlyInternalAwake() -> Bool {
        var ids = [CGDirectDisplayID](repeating: 0, count: 2)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(2, &ids, &count) == .success, count == 1 else { return false }
        return CGDisplayIsBuiltin(ids[0]) != 0 && CGDisplayIsAsleep(ids[0]) == 0
    }

    mutating func shouldSleep(closed: Bool?, internalOnly: @autoclosure () -> Bool) -> Bool {
        if closed == false { handled = false }
        guard closed == true, !handled, internalOnly() else { return false }
        handled = true
        return true
    }
}
