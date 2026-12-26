import Foundation

// Отдельный процесс для проверки сокета и аварийного завершения приложения.
// Производственный main.swift в эту сборку не входит.
let args = CommandLine.arguments
let service = PrivilegedHelperService {
    guard let value = try? String(contentsOfFile: "flag", encoding: .utf8), ["0", "1"].contains(value) else {
        return nil
    }
    return value == "1"
} change: { disabled in
    do {
        try (disabled ? "1" : "0").write(toFile: "flag", atomically: true, encoding: .utf8)
        return true
    } catch { return false }
}
exit(
    service.run(
        path: args[1], parent: pid_t(args[2])!, ttl: Int(args[3]) ?? 0, recoveryOnly: args[3] == "--recover"))
