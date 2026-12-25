import Foundation

// В привилегированный процесс передаём только фиксированный код и числовой PID.
// У cat единственный источник данных — канал приложения. При его закрытии cat завершается.
let guardScript = #"""
    export PATH=/usr/bin:/bin:/usr/sbin:/sbin
    alive() { kill -0 "$1" 2>/dev/null; }
    state() {
        local report
        report=$(pmset -g) || return 1
        [[ "$report" == *"System-wide power settings:"* ]] || return 1
        print -r -- "$report" | awk '/^ *SleepDisabled/ { print $2; found=1 } END { if (!found) print 0 }'
    }
    restore() {
        trap '' HUP INT TERM
        for attempt in 1 2 3; do
            pmset -a disablesleep 0 && [[ $(state) == 0 ]] && return 0
            sleep 1
        done
        exit 12
    }
    alive "$1" || exit 0
    [[ $(state) == 0 ]] || exit 10
    trap restore EXIT
    trap 'exit 0' HUP TERM INT
    pmset -a disablesleep 1 && [[ $(state) == 1 ]] || exit 11
    # Встроенное ожидание не создаёт новый процесс sleep каждую секунду.
    if zmodload zsh/zselect; then
        while alive "$1"; do zselect -t 100; done
    else
        while alive "$1"; do sleep 1; done
    fi
    exit 0
    """#

/// В исходном состоянии macOS может не выводить SleepDisabled вообще.
/// Ошибка чтения отличается от разрешённого сна, поэтому результат опциональный.
func sleepDisabled() -> Bool? {
    let p = Process()
    let pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
    p.arguments = ["-g"]
    p.standardOutput = pipe
    guard (try? p.run()) != nil else { return nil }
    let report = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    p.waitUntilExit()
    guard p.terminationStatus == 0, report.contains("System-wide power settings:") else { return nil }
    for line in report.split(separator: "\n") {
        let fields = line.split(whereSeparator: { $0.isWhitespace })
        if fields.first == "SleepDisabled" { return fields.last == "1" }
    }
    return false
}

/// Владеет процессами одного сеанса. Права администратора нужны только
/// дочернему скрипту, который устанавливает запрет и сам его снимает.
final class SleepGuard {
    private var channel: Pipe?
    private var sentinel: Process?
    private var worker: Process?

    func launch(password: Bool, onExit: @escaping (Int32) -> Void) throws {
        let cat = Process()
        let pipe = Pipe()
        let task = Process()
        cat.executableURL = URL(fileURLWithPath: "/bin/cat")
        cat.standardInput = pipe
        cat.standardOutput = FileHandle.nullDevice
        try cat.run()
        sentinel = cat
        channel = pipe
        let pid = String(cat.processIdentifier)
        // Системное окно служит запасным вариантом, если sudo не принял Touch ID.
        if password {
            task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            task.arguments = [
                "-e",
                """
                on run argv
                    do shell script "/bin/zsh -f -c " & quoted form of (item 1 of argv) & " awake " & quoted form of (item 2 of argv) with administrator privileges
                end run
                """, guardScript, pid,
            ]
        } else {
            task.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
            task.arguments = ["-k", "-S", "/bin/zsh", "-f", "-c", guardScript, "awake", pid]
        }
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        task.terminationHandler = { [weak self] p in
            let status = p.terminationStatus
            DispatchQueue.main.async { [weak self] in
                self?.worker = nil
                onExit(status)
            }
        }
        try task.run()
        worker = task
    }

    // Закрытие канала завершает cat. Скрипт замечает это и выполняет restore.
    // Убивать сам скрипт нельзя — системная настройка может остаться включённой.
    func releaseChannel() {
        try? channel?.fileHandleForWriting.close()
        channel = nil
        sentinel = nil
    }
}
