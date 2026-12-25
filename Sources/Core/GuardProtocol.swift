import Foundation

// Ответ совпадает с командой и отправляется только после её выполнения.
enum GuardCommand: UInt8 {
    case prepare = 63
    case stop = 48
    case start = 49
}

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
