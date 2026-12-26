import CoreGraphics
import IOKit

/// После отключения внешнего монитора встроенный экран может снова загореться.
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
    enum Screens { case builtInAwake, external, other }
    enum Action { case system, sleep, keepAwake }

    static func screens() -> Screens {
        var ids = [CGDirectDisplayID](repeating: 0, count: 2)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(2, &ids, &count) == .success, count > 0 else { return .other }
        if ids.prefix(Int(count)).contains(where: { CGDisplayIsBuiltin($0) == 0 }) { return .external }
        return count == 1 && CGDisplayIsAsleep(ids[0]) == 0 ? .builtInAwake : .other
    }

    mutating func action(
        closed: Bool?, dimBuiltIn: Bool, keepExternal: Bool, screens: @autoclosure () -> Screens
    ) -> Action {
        if closed == false { handled = false }
        guard closed == true, dimBuiltIn || keepExternal else { return .system }
        switch screens() {
        case .external:
            handled = false
            return keepExternal ? .keepAwake : .system
        case .builtInAwake where dimBuiltIn && !handled:
            handled = true
            return .sleep
        default: return .system
        }
    }
}
