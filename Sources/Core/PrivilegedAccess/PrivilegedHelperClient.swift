import Foundation

enum AccessPolicy: Int, CaseIterable {
    case once = 0
    case quarterHour = 900
    case hour = 3600
    case untilQuit = -1
    case atLaunch = -2
    var title: String {
        switch self {
        case .once: return tr("Every time", "Каждый раз")
        case .quarterHour: return tr("15 minutes", "На 15 минут")
        case .hour: return tr("1 hour", "На 1 час")
        case .atLaunch: return tr("At launch until quit", "При запуске до выхода")
        case .untilQuit: return tr("Until quit", "До выхода из приложения")
        }
    }
    static var current: AccessPolicy {
        AccessPolicy(rawValue: UserDefaults.standard.integer(forKey: "accessPolicy")) ?? .once
    }
}

/// Один процесс на срок авторизации. Закрытие соединения снимает запрет и завершает процесс.
final class PrivilegedHelperClient {
    enum Event {
        case prepared, started, stopped
        case exited(Int32)
    }
    private var worker: Process?
    private var channel: GuardChannel?
    private(set) var policy = AccessPolicy.once

    func launch(
        first: GuardCommand = .start, password: Bool, policy: AccessPolicy, receive: @escaping (Event) -> Void
    ) throws {
        if let channel, channel.connected {
            guard first != .recover else { throw POSIXError(.EBUSY) }
            channel.send(first)
            return
        }
        let link = try GuardChannel()
        let task = try HelperLaunch.process(
            password: password, socketPath: link.path, policy: policy, recoveryOnly: first == .recover)
        try run(task, first: first, link: link, policy: policy, receive: receive)
    }

    private func run(
        _ task: Process, first: GuardCommand, link: GuardChannel, policy: AccessPolicy,
        receive: @escaping (Event) -> Void
    ) throws {
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        task.terminationHandler = { [weak self] process in
            DispatchQueue.main.async {
                guard let self, self.worker === process else { return }
                self.worker = nil
                self.channel = nil
                receive(.exited(process.terminationStatus))
            }
        }
        try task.run()
        self.policy = policy
        worker = task
        channel = link
        link.observe(first: first) { [weak self, weak link] byte in
            guard let self, let link, self.channel === link else { return }
            switch GuardCommand(rawValue: byte) {
            case .prepare: receive(.prepared)
            case .start: receive(.started)
            case .stop: receive(.stopped)
            default: self.close()
            }
        }
    }

    func stopSession() {
        channel?.send(.stop)
    }

    func close() {
        channel?.close()
        channel = nil
    }
}
