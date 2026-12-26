import Darwin
import Foundation

let args = CommandLine.arguments
guard geteuid() == 0, args.count == 4, let parent = pid_t(args[2]),
    let ttl = Int(args[3] == "--recover" ? "0" : args[3]), [-2, -1, 0, 900, 3600].contains(ttl)
else { exit(20) }

let service = PrivilegedHelperService(state: sleepDisabled) { disabled in
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
    task.arguments = ["-a", "disablesleep", disabled ? "1" : "0"]
    guard (try? task.run()) != nil else { return false }
    task.waitUntilExit()
    return task.terminationStatus == 0 && sleepDisabled() == disabled
}
exit(service.run(path: args[1], parent: parent, ttl: ttl, recoveryOnly: args[3] == "--recover"))
