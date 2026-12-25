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
- [Swift helper](../Helper/main.swift). The helper checks that sleep is allowed before running `pmset -a disablesleep 1`. This affects the **whole Mac** on all power sources. The display timeout and power mode remain unchanged.
- [Restoring sleep](../Sources/Core/Session.swift#L420-L467). On stop or disconnection, the helper removes its restriction with `pmset -a disablesleep 0` and verifies the result. The app checks again at the end of the session.

## Source guide

Start with `Sources/App/main.swift`. It starts AppKit and hands control to `AppDelegate`. The window and menu share one `Session` instance.

| Location | Responsibility |
|---|---|
| [`Sources/App/AppDelegate.swift`](../Sources/App/AppDelegate.swift) | Window setup, macOS notifications, and shutdown |
| [`Sources/App/Background.swift`](../Sources/App/Background.swift) | Power and lid notifications, deadlines and optional timers |
| [`Sources/Core/Preferences.swift`](../Sources/Core/Preferences.swift) | Language, scheduling and threshold rules |
| [`Sources/Core/Temperature.swift`](../Sources/Core/Temperature.swift) | Experimental sensor readings |
| [`Sources/App/StatusMenu.swift`](../Sources/App/StatusMenu.swift) | Cup clicks, menu actions, and menu state |
| [`Sources/Views/MainView.swift`](../Sources/Views/MainView.swift) | Sidebar and page selection |
| [`Sources/Views/StatusView.swift`](../Sources/Views/StatusView.swift) | Mode controls and visible countdowns |
| [`Sources/Views/SystemComparison.swift`](../Sources/Views/SystemComparison.swift) | Power settings before and during sessions |
| [`Sources/Core/PowerReport.swift`](../Sources/Core/PowerReport.swift) | Read-only power reports and snapshots |
| [`Sources/Core/AppIdentity.swift`](../Sources/Core/AppIdentity.swift) | App name and one-time preference migration |
| [`Sources/Core/Session.swift`](../Sources/Core/Session.swift) | Mode coordination, battery, power, and thermal checks |
| [`Sources/Core/DisplaySession.swift`](../Sources/Core/DisplaySession.swift) | Display session deadline and battery threshold |
| [`Sources/Core/LidMonitor.swift`](../Sources/Core/LidMonitor.swift) | Lid sensor and connected display checks |
| [`Sources/Core/SleepGuard.swift`](../Sources/Core/SleepGuard.swift) | Helper lifecycle and command replies |
| [`Sources/Core/HelperLaunch.swift`](../Sources/Core/HelperLaunch.swift) | Helper verification and system authorization |
| [`Sources/Core/JournalCSV.swift`](../Sources/Core/JournalCSV.swift) | CSV field formatting |
| [`Helper/GuardService.swift`](../Helper/GuardService.swift) | PID checks, commands, access lifetime and sleep restoration |
| [`Sources/Core/Journal.swift`](../Sources/Core/Journal.swift) | Event storage and history clearing |
| [`Sources/Core/HistorySeries.swift`](../Sources/Core/HistorySeries.swift) | Statistics and chart points with preserved peaks |
| [`Benchmarks/main.swift`](../Benchmarks/main.swift) | Isolated resource checks and process counters |
| [`Tools/Icon.swift`](../Tools/Icon.swift) | Build-time icon generation |
| [`Tests/Tests.swift`](../Tests/Tests.swift) | Scenario tests that run without launching the app |

### Execution paths

1. **Display.** The display switch or a cup click assigned to display mode calls `toggleDisplay()`. The `syncDisplay()` method manages the temporary display sleep restriction. Closing the lid releases it while the timer keeps running.
2. **Lid.** The `startLid()` method checks the safeguards and launches `SleepGuard`. The session moves from `waiting` to `running` when macOS confirms that sleep is disabled. `stopLid()` requests restoration. Once the helper confirms or exits, `finished()` checks sleep and returns the session to `idle`.

On system events, deadlines and fallback checks, `tick()` checks the safeguards, updates display mode, then handles the lid. This order lets the app release the display restriction before it calls `displaysleepnow`.

## Tests

The tests briefly prevent idle display sleep. The closed-lid test writes to a temporary file to simulate changes to system power settings.

```sh
zsh test.sh
swift format lint --strict --recursive Sources Tests Helper Tools Benchmarks
```

## Reproducing the benchmark

The [benchmark](../Benchmarks/main.swift) uses an optimized Swift build (`-O`), temporary settings, a separate SQLite database, 120 sample writes and 15 close/reopen cycles. The window renders offscreen with a menu bar fallback while hidden. The test briefly prevents display sleep.

Memory is `ri_phys_footprint` at the end of each interval. CPU is the average percentage of one core over 5–12 seconds. Results vary with hardware and load. The tests excluded closed-lid mode, the privileged helper, other processes, WindowServer and energy usage.

The first command runs the scenarios. The second reads counters from a running instance for about 30 seconds. The third checks the test process for leaks.

```sh
zsh benchmark.sh
zsh benchmark.sh "$(pgrep -x A1KeepAwake)"
leaks --noContent --atExit -- .build/ResourceCheck
```
