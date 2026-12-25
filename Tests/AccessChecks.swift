import CryptoKit
import Foundation

extension Tests {
    static func testSleepRestoration() throws {
        let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let flag = dir.appending(path: "flag")
        func state() -> String { (try? String(contentsOf: flag, encoding: .utf8)) ?? "" }
        func wait(_ condition: () -> Bool) {
            let end = Date().addingTimeInterval(4)
            while !condition(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            precondition(condition(), "Нет ожидаемого ответа помощника")
        }
        let mock = URL(fileURLWithPath: ".build/mock-helper").absoluteURL
        let digest = SHA256.hash(data: try Data(contentsOf: mock)).map { String(format: "%02x", $0) }.joined()
        func start(
            _ mode: AccessPolicy, initial: String = "0", pid: Int32 = getpid(), short: Bool = false,
            recovering: Bool = false
        )
            throws -> (GuardChannel, Process)
        {
            try initial.write(to: flag, atomically: true, encoding: .utf8)
            let link = try GuardChannel(expectedUID: getuid())
            let p = Process()
            p.currentDirectoryURL = dir
            p.executableURL = mock
            p.arguments = [
                link.path, String(pid), recovering ? "--recover" : String(short ? 1 : mode.rawValue),
            ]
            // Проверяем тот же запуск и проверку копии без повышения прав.
            if mode == .atLaunch {
                p.executableURL = URL(fileURLWithPath: "/bin/sh")
                let expected = initial == "0" ? digest : String(repeating: "0", count: 64)
                p.arguments =
                    ["-c", HelperLaunch.bootstrap, "awake", mock.path, expected] + (p.arguments ?? [])
            }
            try p.run()
            return (link, p)
        }
        let recoveryCases: [(String, GuardCommand, Bool, Int32, String)] = [
            ("1", .recover, true, 0, "0"),
            ("0", .recover, true, 0, "0"),
            ("?", .recover, true, 10, "?"),
            ("0", .start, true, 24, "0"),
            ("1", .recover, false, 24, "1"),
        ]
        for (initial, command, dedicated, code, expected) in recoveryCases {
            let (link, worker) = try start(.once, initial: initial, recovering: dedicated)
            link.observe(first: command) { _ in preconditionFailure("Лишний ответ при восстановлении") }
            wait { !worker.isRunning }
            precondition(worker.terminationStatus == code && state() == expected)
            link.close()
        }
        for policy in AccessPolicy.allCases {
            let (link, worker) = try start(policy)
            var replies = [UInt8]()
            link.observe(first: policy == .atLaunch ? .prepare : .start) { replies.append($0) }
            if policy == .atLaunch {
                wait { replies == [63] }
                precondition(state() == "0")
                replies.removeAll()
                link.send(.start)
            }
            wait { replies == [49] || !worker.isRunning }
            precondition(state() == "1" && worker.isRunning)
            if policy != .once {
                for round in 1...4 {
                    link.send(.stop)
                    wait { replies.count == round * 2 }
                    precondition(replies.last == 48 && state() == "0")
                    link.send(.start)
                    wait { replies.count == round * 2 + 1 }
                    precondition(replies.last == 49 && state() == "1")
                }
            }
            link.close()
            wait { !worker.isRunning }
            precondition(state() == "0" && worker.terminationStatus == 0)
        }
        // После выключения режима помощник не должен снимать новый чужой запрет при выходе.
        do {
            let (link, worker) = try start(.untilQuit)
            var reply: UInt8 = 0
            link.observe { reply = $0 }
            wait { reply == 49 }
            link.send(.stop)
            wait { reply == 48 }
            try "1".write(to: flag, atomically: true, encoding: .utf8)
            link.close()
            wait { !worker.isRunning }
            precondition(state() == "1")
        }
        do {
            let (link, worker) = try start(.atLaunch, initial: "1")
            link.observe(first: .prepare) { _ in preconditionFailure("Запуск при неверной контрольной сумме")
            }
            wait { !worker.isRunning }
            precondition(worker.terminationStatus == 23 && state() == "1")
            link.close()
        }
        // Даже при правильном хеше не принимаем ссылку вместо файла помощника.
        do {
            let alias = dir.appending(path: "helper-link")
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: mock)
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/bin/sh")
            task.arguments = ["-c", HelperLaunch.bootstrap, "awake", alias.path, digest, "invalid", "0", "0"]
            try task.run()
            task.waitUntilExit()
            precondition(task.terminationStatus == 23)
        }
        for foreign in [true, false] {
            let (link, worker) = try start(
                .hour, initial: foreign ? "1" : "0", pid: foreign ? getpid() : getpid() + 1)
            link.observe { _ in preconditionFailure("Недопустимый запуск") }
            wait { !worker.isRunning }
            precondition(worker.terminationStatus == (foreign ? 10 : 22))
            precondition(state() == (foreign ? "1" : "0"))
            link.close()
        }
        // Подготовка без запуска не должна менять чужой запрет при отключении.
        do {
            let (link, worker) = try start(.atLaunch)
            var reply: UInt8 = 0
            link.observe(first: .prepare) { reply = $0 }
            wait { reply == GuardCommand.prepare.rawValue }
            try "1".write(to: flag, atomically: true, encoding: .utf8)
            link.close()
            wait { !worker.isRunning }
            precondition(state() == "1" && worker.terminationStatus == 0)
        }
        for terminate in [false, true] {
            let (link, worker) = try start(.untilQuit)
            var reply: UInt8 = 0
            link.observe { reply = $0 }
            wait { reply == 49 }
            if terminate { worker.terminate() } else { link.send(.prepare) }
            wait { !worker.isRunning }
            precondition(state() == "0" && worker.terminationStatus == (terminate ? 0 : 24))
            link.close()
        }
        for active in [true, false] {
            let (link, worker) = try start(.quarterHour, short: true)
            var reply: UInt8 = 0
            link.observe { reply = $0 }
            wait { reply == 49 }
            if active {
                RunLoop.main.run(until: Date().addingTimeInterval(1.2))
                precondition(worker.isRunning && state() == "1")
            }
            link.send(.stop)
            wait { !worker.isRunning }
            precondition(state() == "0")
            link.close()
        }
        print(
            "Проверены пять вариантов доступа, повторный запуск, завершение, тайм-аут, проверка PID и чужой запрет сна"
        )
    }
}
