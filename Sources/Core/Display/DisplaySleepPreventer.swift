import Foundation

/// Один экземпляр на каждый режим. Снятие запрета одного режима не затрагивает второй.
final class DisplaySleepPreventer {
    private var token: NSObjectProtocol?
    var isActive: Bool { token != nil }

    func setActive(_ active: Bool, reason: @autoclosure () -> String) {
        if !active {
            stop()
            return
        }
        guard token == nil else { return }
        token = ProcessInfo.processInfo.beginActivity(
            options: [.idleDisplaySleepDisabled, .userInitiatedAllowingIdleSystemSleep],
            reason: reason())
    }

    private func stop() {
        guard let token else { return }
        ProcessInfo.processInfo.endActivity(token)
        self.token = nil
    }

    deinit { stop() }
}
