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

// Проверяем именно ту копию, которую будем запускать. После копирования
// пользователь не может заменить файл между проверкой и запуском.
let guardBootstrap = #"""
    set -eu
    umask 077
    dir=$(/usr/bin/mktemp -d /private/tmp/a1-helper.XXXXXXXX) || exit 23
    trap '/bin/rm -f "$dir/AwakeHelper"; /bin/rmdir "$dir"' EXIT
    /bin/dd if="$1" of="$dir/AwakeHelper" bs=1048576 count=8 2>/dev/null || exit 23
    result=$(/usr/bin/openssl dgst -sha256 -r "$dir/AwakeHelper") || exit 23
    [ "${result%% *}" = "$2" ] || exit 23
    /bin/chmod 700 "$dir/AwakeHelper"
    "$dir/AwakeHelper" "$3" "$4" "$5"
    """#

/// Один процесс на срок авторизации. Закрытие соединения снимает запрет и завершает процесс.
final class SleepGuard {
    enum Event {
        case prepared, started, stopped
        case exited(Int32)
    }
    #if HAS_HELPER
        private static let digest: String? = HelperIdentity.sha256
    #else
        private static let digest: String? = nil
    #endif
    private var worker: Process?
    private var channel: GuardChannel?
    private(set) var policy = AccessPolicy.once

    func launch(
        first: GuardCommand = .start, password: Bool, policy: AccessPolicy, receive: @escaping (Event) -> Void
    ) throws {
        if let channel, channel.connected {
            channel.send(first)
            return
        }
        let binary = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/AwakeHelper")
        guard let digest = Self.digest, FileManager.default.isExecutableFile(atPath: binary.path) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let link = try GuardChannel()
        let task = Process()
        let arguments = [
            guardBootstrap, "awake", binary.path, digest, link.path, String(getpid()),
            String(policy.rawValue),
        ]
        if password {
            task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            task.arguments =
                [
                    "-e",
                    """
                    on run argv
                        set cmd to "/bin/sh -c"
                        repeat with arg in argv
                            set cmd to cmd & " " & quoted form of (contents of arg)
                        end repeat
                        do shell script cmd with administrator privileges
                    end run
                    """,
                ] + arguments
        } else {
            task.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
            task.arguments = ["-k", "-S", "/bin/sh", "-c"] + arguments
        }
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
