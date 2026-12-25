import Darwin
import Foundation

/// Приложение принимает ровно одно соединение из приватного каталога. После
/// подключения удаляет адрес. Ожидание команд не требует периодического опроса.
final class GuardChannel {
    let path: String
    private let directory: String
    private var listener: DispatchSourceRead?
    private var reader: DispatchSourceRead?
    private let expectedUID: uid_t
    var connected: Bool { reader != nil }

    init(expectedUID: uid_t = 0) throws {
        self.expectedUID = expectedUID
        directory = "/private/tmp/a1-" + UUID().uuidString
        path = directory + "/control"
        guard mkdir(directory, 0o700) == 0 else { throw POSIXError(.EACCES) }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            rmdir(directory)
            throw POSIXError(.EMFILE)
        }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        address.sun_len = UInt8(size)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, size) }
        }
        guard result == 0, listen(fd, 1) == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else {
            Darwin.close(fd)
            unlink(path)
            rmdir(directory)
            throw POSIXError(.EIO)
        }
        listener = source(fd)
        listener?.resume()
    }

    private func source(_ fd: Int32) -> DispatchSourceRead {
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setCancelHandler { Darwin.close(fd) }
        return source
    }

    func observe(first: GuardCommand = .start, _ event: @escaping (UInt8) -> Void) {
        listener?.setEventHandler { [weak self] in
            guard let self, let listener = self.listener else { return }
            let fd = accept(Int32(listener.handle), nil, nil)
            guard fd >= 0 else { return }
            var uid: uid_t = 0
            var gid: gid_t = 0
            var yes: Int32 = 1
            guard getpeereid(fd, &uid, &gid) == 0, uid == self.expectedUID,
                fcntl(fd, F_SETFL, O_NONBLOCK) == 0,
                setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout.size(ofValue: yes)))
                    == 0
            else {
                Darwin.close(fd)
                return
            }
            self.removeListener()
            let stream = self.source(fd)
            self.reader = stream
            stream.setEventHandler { [weak self] in
                guard let self, self.reader != nil else { return }
                var byte: UInt8 = 0
                let n = Darwin.read(fd, &byte, 1)
                if n == 1 {
                    event(byte)
                } else if n == 0 || (errno != EAGAIN && errno != EINTR) {
                    self.close()
                }
            }
            stream.resume()
            self.send(first)
        }
    }

    func send(_ command: GuardCommand) {
        var value = command.rawValue
        guard let reader, Darwin.write(Int32(reader.handle), &value, 1) == 1 else {
            close()
            return
        }
    }

    private func removeListener() {
        guard let listener else { return }
        listener.cancel()
        self.listener = nil
        unlink(path)
        rmdir(directory)
    }

    func close() {
        removeListener()
        if let reader {
            shutdown(Int32(reader.handle), SHUT_RDWR)
            reader.cancel()
            self.reader = nil
        }
    }
    deinit { close() }
}
