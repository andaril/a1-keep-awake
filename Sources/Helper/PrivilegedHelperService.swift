import Darwin
import Foundation

/// Единственный клиент соединяется с процессом, который запросил авторизацию.
/// Через сокет передаются только байты GuardCommand, без путей и аргументов.
struct PrivilegedHelperService {
    let state: () -> Bool?
    let change: (Bool) -> Bool

    func run(path: String, parent: pid_t, ttl: Int, recoveryOnly: Bool = false) -> Int32 {
        let parts = path.split(separator: "/")
        guard parts.count == 4, let uuid = UUID(uuidString: String(parts[2].dropFirst(3))),
            path == "/private/tmp/a1-\(uuid.uuidString)/control", parent > 1
        else { return 20 }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return 21 }
        defer { close(fd) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let size = socklen_t(address.sun_len)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, size) }
        }
        var peer: pid_t = 0
        var length = socklen_t(MemoryLayout<pid_t>.size)
        guard result == 0, fcntl(fd, F_SETFD, FD_CLOEXEC) == 0 else { return 21 }
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &peer, &length) == 0, peer == parent else { return 22 }

        // При штатном сигнале прерываем ожидание и даём циклу вернуть настройку.
        let signals = [SIGTERM, SIGINT, SIGHUP].map { number in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
            source.setEventHandler { shutdown(fd, SHUT_RDWR) }
            source.resume()
            return source
        }
        defer { for source in signals { source.cancel() } }
        signal(SIGPIPE, SIG_IGN)
        if recoveryOnly {
            // Отдельная авторизация позволяет только снять запрет, ровно один раз.
            // Снимок пользователя и его содержимое процесс root не читает.
            var byte: UInt8 = 0
            guard read(fd, &byte, 1) == 1, byte == GuardCommand.recover.rawValue else { return 24 }
            guard let disabled = state() else { return 10 }
            if !disabled { return 0 }
            return change(false) ? 0 : 12
        }
        return serve(fd, ttl: ttl)
    }

    private func serve(_ fd: Int32, ttl: Int) -> Int32 {
        var owned = false
        // Перевод системных часов назад не должен продлевать выданный доступ.
        let clock = ContinuousClock()
        let deadline = ttl > 0 ? clock.now.advanced(by: .seconds(ttl)) : nil
        func restore() -> Bool {
            guard owned else { return true }
            for attempt in 0..<3 {
                if attempt > 0 { sleep(1) }
                if change(false) {
                    owned = false
                    return true
                }
            }
            return false
        }

        // По истечении срока завершаем только ожидание нового сеанса.
        // Активный запрет остаётся под контролем помощника до остановки.
        var status: Int32 = 0
        loop: while true {
            var item = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            var timeout: Int32 = -1
            if !owned, let deadline {
                let remaining = clock.now.duration(to: deadline)
                guard remaining > .zero else { break }
                let parts = remaining.components
                // Округление вверх до миллисекунд для poll.
                timeout = Int32(
                    clamping: parts.seconds * 1000 + parts.attoseconds / 1_000_000_000_000_000 + 1)
            }
            let ready = poll(&item, 1, timeout)
            if ready < 0 && errno == EINTR { continue }
            var byte: UInt8 = 0
            guard ready > 0, read(fd, &byte, 1) == 1 else { break }
            switch GuardCommand(rawValue: byte) {
            case .prepare where !owned && ttl == -2: break
            case .start where !owned:
                if let deadline, deadline <= clock.now { break loop }
                guard state() == false else { return 10 }
                // Даже если проверка после записи не удалась, попробуем вернуть сон.
                owned = true
                guard change(true) else {
                    status = 11
                    break loop
                }
            case .stop where owned:
                guard restore() else { return 12 }
                if ttl == 0 || (deadline.map { $0 <= clock.now } ?? false) { break loop }
            default:
                status = 24
                break loop
            }
            guard write(fd, &byte, 1) == 1 else { break }
        }
        return restore() ? status : 12
    }
}
