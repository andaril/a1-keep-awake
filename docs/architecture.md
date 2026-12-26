# a1 Keep Awake architecture

[Русский](architecture.ru.md) · [README](../README.md) · [Project rules](../AGENTS.md)

## Design decisions

- **One process for the window and menu.** A hidden launch defers window creation until first use. Closing the window keeps it available for reuse. In a separate comparison, destroying the window saved about 3.4 MiB after 15 cycles. A separate UI process would require session synchronization and reconnection handling. Its potential savings have not been measured.
- **System events and targeted checks.** Power and thermal changes arrive through notifications. During closed-lid mode the app also checks every three seconds because lid notifications can be missed. Sensor readings and chart recording have independent timers.
- **Temporary helper.** Changing the system sleep restriction requires administrator privileges. Keeping a helper for the approved interval allows repeated sessions without storing passwords or installing a persistent service.
- **Local history.** SQLite stores events and readings on the Mac. The app uses the same database for viewing and user-initiated exports.

## Authorization and sleep restoration

- [sudo and system authorization](../Sources/Core/HelperLaunch.swift#L27-L59). The Swift helper is bundled with the app. Touch ID depends on the Mac’s `sudo` configuration. **Authorize with macOS…** opens the system dialog as a fallback. The app does not store passwords, modify `sudoers` or install a persistent service.
- [Local connection](../Sources/Core/GuardChannel.swift). The app checks that the helper runs as root. The helper checks the app’s process ID and accepts [three session commands](../Sources/Core/GuardProtocol.swift) — confirm readiness, disable sleep and restore sleep.
- [Recovery](../Sources/Core/SleepRecovery.swift). A pending marker is saved atomically before a session request and cleared once normal sleep is verified. For manual recovery a separate one-shot helper accepts only `recover`, checks the current state and can only allow sleep. The privileged process never reads the user snapshot.
- [Copy verification](../Sources/Core/HelperLaunch.swift#L12-L25). Before launch, `/bin/sh` copies the helper into a private, root-owned temporary directory and compares its SHA-256 against the digest embedded in the app. Normal exit removes the copy. This detects replacement of the helper alone. It cannot protect against replacement of the entire app.
- [Swift helper](../Sources/Helper/main.swift). The helper checks that sleep is allowed before running `pmset -a disablesleep 1`. This affects the **whole Mac** on all power sources. The display timeout and power mode remain unchanged.
- [Restoring sleep](../Sources/Core/ClosedLidModeController.swift). On stop or disconnection, the helper removes its restriction with `pmset -a disablesleep 0` and verifies the result. The app checks again at the end of the session.

## Source guide

Start with `Sources/App/main.swift`. It starts AppKit and hands control to `AppDelegate`. The window and menu share one `SleepModeController` instance.

| Location | Responsibility |
|---|---|
| [`Sources/App/AppDelegate.swift`](../Sources/App/AppDelegate.swift) | Window setup, macOS notifications, and shutdown |
| [`Sources/App/BackgroundScheduler.swift`](../Sources/App/BackgroundScheduler.swift) | Power and lid notifications, deadlines and optional timers |
| [`Sources/Core/Preferences.swift`](../Sources/Core/Preferences.swift) | Language, menu actions and settings pages |
| [`Sources/Core/BackgroundSchedule.swift`](../Sources/Core/BackgroundSchedule.swift) | Sampling and history intervals |
| [`Sources/Core/TemperatureThresholds.swift`](../Sources/Core/TemperatureThresholds.swift) | Sensor thresholds, delay and which modes to stop |
| [`Sources/Core/PowerRestrictions.swift`](../Sources/Core/PowerRestrictions.swift) | Battery readings and shared and per-mode restrictions |
| [`Sources/Core/DisplaySleepPreventer.swift`](../Sources/Core/DisplaySleepPreventer.swift) | Lifetime of a display sleep assertion |
| [`Sources/Core/Temperature.swift`](../Sources/Core/Temperature.swift) | Experimental sensor readings |
| [`Sources/App/StatusMenu.swift`](../Sources/App/StatusMenu.swift) | Cup clicks, menu actions, and menu state |
| [`Sources/Views/MainView.swift`](../Sources/Views/MainView.swift) | Sidebar and page selection |
| [`Sources/Views/StatusView.swift`](../Sources/Views/StatusView.swift) | Mode controls and visible countdowns |
| [`Sources/Views/SystemComparison.swift`](../Sources/Views/SystemComparison.swift) | Power settings before and during sessions |
| [`Sources/Core/PowerReport.swift`](../Sources/Core/PowerReport.swift) | Read-only power reports and snapshots |
| [`Sources/Core/AppIdentity.swift`](../Sources/Core/AppIdentity.swift) | App name and one-time preference migration |
| [`Sources/Core/SleepModeController.swift`](../Sources/Core/SleepModeController.swift) | Event order and shared mode restrictions |
| [`Sources/Core/DisplayModeController.swift`](../Sources/Core/DisplayModeController.swift) | Display mode, pause and deadline |
| [`Sources/Core/ClosedLidModeController.swift`](../Sources/Core/ClosedLidModeController.swift) | Authorization, closed-lid mode and sleep restoration |
| [`Sources/Core/LidEnvironment.swift`](../Sources/Core/LidEnvironment.swift) | System operations replaced in tests |
| [`Sources/Core/TemperatureProtection.swift`](../Sources/Core/TemperatureProtection.swift) | System thermal state, sensor readings and alerts |
| [`Sources/Views/LidDurationPicker.swift`](../Sources/Views/LidDurationPicker.swift) | Shared duration picker in Status and Settings |
| [`Sources/Core/DisplaySession.swift`](../Sources/Core/DisplaySession.swift) | Display session deadline and battery threshold |
| [`Sources/Core/LidMonitor.swift`](../Sources/Core/LidMonitor.swift) | Lid sensor and connected display checks |
| [`Sources/Core/PrivilegedHelperClient.swift`](../Sources/Core/PrivilegedHelperClient.swift) | Helper lifecycle and command replies |
| [`Sources/Core/HelperLaunch.swift`](../Sources/Core/HelperLaunch.swift) | Helper verification and system authorization |
| [`Sources/Core/JournalCSV.swift`](../Sources/Core/JournalCSV.swift) | CSV field formatting |
| [`Sources/Helper/PrivilegedHelperService.swift`](../Sources/Helper/PrivilegedHelperService.swift) | PID checks, commands, access lifetime and sleep restoration |
| [`Sources/Core/Journal.swift`](../Sources/Core/Journal.swift) | Event storage and history clearing |
| [`Sources/Core/HistorySeries.swift`](../Sources/Core/HistorySeries.swift) | Statistics and chart points with preserved peaks |
| [`Tests/Benchmarks/main.swift`](../Tests/Benchmarks/main.swift) | Isolated resource checks and process counters |
| [`Tools/Icon.swift`](../Tools/Icon.swift) | Build-time icon generation |
| [`Tests/Tests.swift`](../Tests/Tests.swift) | Scenario tests that run without launching the app |
| [`Tests/SleepModeBehavior.swift`](../Tests/SleepModeBehavior.swift) | Checks for independent modes, power changes, lid events and sensor limits |

### Execution paths

The window and menu share one `SleepModeController`. It forwards child updates to SwiftUI through Combine. Each mode owns a separate `DisplaySleepPreventer`, so stopping one leaves the other mode’s assertion intact.

1. **Display.** `toggleDisplay()` checks power and thermal restrictions. `DisplayModeController.start()` sets the deadline and calls `syncDisplay()`. Closing the lid releases this assertion while the timer keeps running.
2. **Lid.** `startLid()` checks restrictions. `ClosedLidModeController.start()` saves the recovery snapshot and calls `PrivilegedHelperClient`. The phase changes from `waiting` to `running` after the helper replies and the controller verifies the system sleep lock. The `stop()` method requests restoration. The `finishLid()` method checks the result and returns to `idle`.
3. **Screen changes.** In `tick()`, display mode updates before closed-lid mode. When the last external display disconnects, the lid controller releases its assertion before calling `displaysleepnow`. Tests use `LidEnvironment` to simulate readings and intercept the command.
4. **Temperature.** `BackgroundScheduler` passes readings to `applyReadings()`. `TemperatureProtection` evaluates thresholds and delays. The coordinator applies the selected action and returns notification text on the first breach.

## Tests

The tests briefly prevent idle display sleep. The closed-lid test writes to a temporary file to simulate changes to system power settings.

```sh
zsh test.sh
swift format lint --strict --recursive Sources Tests Tools
```

## Reproducing the benchmark

The [benchmark](../Tests/Benchmarks/main.swift) uses an optimized Swift build (`-O`), temporary settings, a separate SQLite database, 120 sample writes and 15 close/reopen cycles. The window renders offscreen with a menu bar fallback while hidden. The test briefly prevents display sleep.

Memory is `ri_phys_footprint` at the end of each interval. CPU is the average percentage of one core over 5–12 seconds. Results vary with hardware and load. The tests excluded closed-lid mode, the privileged helper, other processes, WindowServer and energy usage.

The first command runs the scenarios. The second reads counters from a running instance for about 30 seconds. The third checks the test process for leaks.

```sh
zsh benchmark.sh
zsh benchmark.sh "$(pgrep -x A1KeepAwake)"
leaks --noContent --atExit -- .build/ResourceCheck
```
