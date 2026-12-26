import AppKit
import SwiftUI

// Счётчики накопительные. Вход в сценарий и прогрев не входят в проценты CPU.
func usage(_ pid: pid_t) -> rusage_info_v2 {
    var sample = rusage_info_v2()
    let result = withUnsafeMutablePointer(to: &sample) { pointer in
        pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
        }
    }
    precondition(result == 0, "proc_pid_rusage")
    return sample
}

func pause(_ seconds: Double) async {
    try? await Task.sleep(for: .seconds(seconds))
}

func measure(_ label: String, _ seconds: Double, pid: pid_t = getpid()) async {
    if pid == getpid() { await pause(0.7) }
    let start = ProcessInfo.processInfo.systemUptime
    let a = usage(pid)
    var timebase = mach_timebase_info_data_t()
    mach_timebase_info(&timebase)
    await pause(seconds)
    let b = usage(pid)
    let elapsed = ProcessInfo.processInfo.systemUptime - start
    let cpu = Double((b.ri_user_time - a.ri_user_time) + (b.ri_system_time - a.ri_system_time))
    let mib = 1048576.0
    print(
        label,
        String(
            format: "%.1f s  %.2f MiB  RSS %.2f MiB  CPU %.3f%%  wake %llu  written %llu B",
            elapsed, Double(b.ri_phys_footprint) / mib, Double(b.ri_resident_size) / mib,
            cpu * Double(timebase.numer) / Double(timebase.denom) / elapsed / 1e7,
            b.ri_interrupt_wkups - a.ri_interrupt_wkups, b.ri_diskio_byteswritten - a.ri_diskio_byteswritten))
    fflush(stdout)
}

if CommandLine.arguments.count == 2, let pid = pid_t(CommandLine.arguments[1]), pid > 0 {
    Task {
        await measure("live", 30, pid: pid)
        exit(0)
    }
    dispatchMain()
}

// Длинные интервалы захватывают даже минутный таймер. Работает реальный
// планировщик без окна, системный сон и физическая крышка не затрагиваются.
if CommandLine.arguments.dropFirst().first == "--power" {
    Task { @MainActor in
        UserDefaults.standard.setVolatileDomain(
            [
                "sensors": false, "logEnabled": false, "displayMinutes": 0, "protect": false,
                "displayThreshold": 0, "displayAC": false, "lidAC": false, "onlyAC": false,
                "stopOnOpen": false, "keepExternal": false, "systemProtection": false,
            ], forName: UserDefaults.argumentDomain)
        var closed = true
        var checks = 0
        let environment = LidEnvironment(
            closed: {
                checks += 1
                return closed
            }, screens: { .other }, sleepLocked: { true },
            requestDisplaySleep: { preconditionFailure("Неожиданная команда отключения экрана") })
        let modes = SleepModeController(journal: Journal(store: nil), environment: environment)
        let scheduler = BackgroundScheduler(modes)
        modes.onModeChange = { [weak scheduler] in scheduler?.configure() }
        modes.refreshBattery()
        scheduler.start()
        await measure("idle", 12)
        modes.lid.phase = .running
        scheduler.configure()
        await measure("lid-simulated", 31)
        precondition(modes.lid.isActive)
        print("lid checks", checks)
        closed = false
        modes.lid.stop()
        modes.lid.phase = .idle
        checks = 0
        modes.display.start(blockedBy: nil, closed: closed)
        await measure("display", 65)
        precondition(modes.display.preventsIdleSleep)
        print("display checks", checks)
        modes.display.stop()
        checks = 0
        await measure("stopped", 12)
        print("checks after stop", checks)
        withExtendedLifetime(scheduler) {}
        exit(0)
    }
    RunLoop.main.run()
}

// Отдельный процесс, временная база и настройки. Привилегированный режим не запускается.
let app = NSApplication.shared
let prefs = UserDefaults.standard
let temporary = URL.temporaryDirectory.appending(path: UUID().uuidString)
let journal = Journal(file: temporary.appending(path: "bench.sqlite"))
let delegate = AppDelegate(controller: SleepModeController(journal: journal))
let controller = delegate.controller
let settings: [String: Any] = [
    "accessPolicy": 0, "auto": false, "autoDisplay": false, "hiddenStart": true,
    "logEnabled": true, "sensors": false, "sensorSeconds": 5, "batteryGraph": true, "temperatureGraph": true,
    "activeHistory": false, "historySeconds": 60, "limits": [String: Double](), "displayMinutes": 0,
    "delta": 0, "quitClose": false, "showMenu": false, "dock": true,
]
prefs.setVolatileDomain(settings, forName: UserDefaults.argumentDomain)
app.delegate = delegate

func set(_ changes: [String: Any]) {
    var domain = prefs.volatileDomain(forName: UserDefaults.argumentDomain)
    domain.merge(changes) { _, value in value }
    prefs.setVolatileDomain(domain, forName: UserDefaults.argumentDomain)
    delegate.background.configure()
}
Task { @MainActor in
    await pause(0.3)
    precondition(app.delegate === delegate)
    set(["batteryGraph": false, "temperatureGraph": false])
    await measure("cold-hidden", 8)
    controller.toggleDisplay()
    precondition(controller.display.current != nil)
    await measure("display-hidden", 8)
    controller.display.stop()
    set(["sensors": true, "batteryGraph": true, "temperatureGraph": true])
    await measure("sensors-5s", 11)
    print("sensors", controller.temperature.readings.count)
    let sampleStart = ProcessInfo.processInfo.systemUptime
    for _ in 0..<120 { autoreleasepool { delegate.background.saveSample() } }
    let ms = Int((ProcessInfo.processInfo.systemUptime - sampleStart) * 1000)
    let count = journal.fetch(samplesOnly: true).count
    print("samples", count, "ms", ms, "database bytes", journal.size)
    if !controller.temperature.readings.isEmpty || controller.percent != nil { precondition(count == 120) }
    set(["sensors": false, "logEnabled": false])
    await measure("modules-off", 6)
    set(["logEnabled": true, "batteryGraph": false, "temperatureGraph": false])
    // Окно отрисовывается за границей рабочего стола без перехвата фокуса.
    @MainActor func openPanel() async {
        let window = delegate.prepareWindow()
        precondition(window.contentView is NSHostingView<MainView>)
        window.setFrameOrigin(NSPoint(x: -30000, y: -30000))
        window.orderBack(nil)
        await pause(0.2)
        controller.visible = true
        window.contentView?.layoutSubtreeIfNeeded()
        window.contentView?.displayIfNeeded()
    }
    await openPanel()
    await measure("status", 6)
    controller.toggleDisplay()
    await measure("status-clock", 6)
    controller.display.stop()
    controller.page = .history
    await measure("history", 5)
    for round in 1...3 {
        for _ in 0..<5 {
            for page in [Page.settings, .temperature, .status, .history] {
                controller.page = page
                await pause(0.12)
            }
            delegate.window?.performClose(nil)
            await pause(0.1)
            await openPanel()
        }
        await measure("cycle-\(round * 5)", 1)
    }
    delegate.window?.performClose(nil)
    await measure("closed", 8)
    journal.close()
    try? FileManager.default.removeItem(at: temporary)
    exit(0)
}
app.run()
