import Foundation

// Ответ совпадает с командой и отправляется только после её выполнения.
enum GuardCommand: UInt8 {
    // Доступна только отдельному процессу с одноразовой авторизацией.
    case recover = 82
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
    guard p.terminationStatus == 0 else { return nil }
    return parseSleepDisabled(report)
}

/// Отсутствие флага допустимо. Незнакомое или повторное значение не даёт
/// права менять системную настройку или подтверждать возврат сна.
func parseSleepDisabled(_ report: String) -> Bool? {
    guard report.contains("System-wide power settings:") else { return nil }
    var value: Bool?
    for line in report.split(separator: "\n") {
        let fields = line.split(whereSeparator: { $0.isWhitespace })
        guard fields.first == "SleepDisabled" else { continue }
        guard value == nil, fields.count == 2, fields[1] == "0" || fields[1] == "1" else { return nil }
        value = fields[1] == "1"
    }
    return value ?? false
}
