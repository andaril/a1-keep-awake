import Foundation

enum PowerReport {
    static func read(_ args: [String]) -> String {
        let task = Process()
        let pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        task.arguments = args
        task.standardOutput = pipe
        guard (try? task.run()) != nil else { return "—" }
        let result = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        task.waitUntilExit()
        return task.terminationStatus == 0 ? result : "—"
    }
    static func parse(_ text: String) -> [String: [String: String]] {
        var section = "global"
        var values = [String: [String: String]]()
        for line in text.components(separatedBy: .newlines) {
            if line.hasSuffix(":") {
                if line.contains("Battery") {
                    section = "battery"
                } else if line.contains("AC Power") {
                    section = "ac"
                } else {
                    section = "global"
                }
                continue
            }
            let parts = line.split(whereSeparator: \.isWhitespace)
            if parts.count >= 2 {
                values[parts.dropLast().joined(separator: " "), default: [:]][section] = String(
                    parts[parts.count - 1])
            }
        }
        return values
    }
}

// В отличие от сохранённых профилей, pmset -g может дописывать причины блокировок после числа.
struct PowerSnapshot: Sendable {
    let displayMinutes: Int?
    let sleepDisabled: Int?
    let plugged: Bool

    init(plugged: Bool, report: String = PowerReport.read(["-g"])) {
        self.plugged = plugged
        var fields = [String: Int]()
        for line in report.split(separator: "\n") {
            let parts = line.split(whereSeparator: \.isWhitespace)
            guard parts.count >= 2, let value = Int(parts[1]) else { continue }
            fields[String(parts[0])] = value
        }
        displayMinutes = fields["displaysleep"]
        sleepDisabled = fields["SleepDisabled"] ?? (report.contains("System-wide power settings:") ? 0 : nil)
    }
}
