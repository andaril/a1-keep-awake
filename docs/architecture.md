# a1 Keep Awake architecture

[Русский](architecture.ru.md) · [README](../README.md) · [Project rules](../AGENTS.md)

## Design decisions

- **One process for the window and menu.** A hidden launch defers window creation until first use. Closing the window keeps it available for reuse. In a separate comparison, destroying the window saved about 3.4 MiB after 15 cycles. A separate UI process would require session synchronization and reconnection handling. Its potential savings have not been measured.
- **System events and fallback checks.** Settings changes, power notifications and wake events refresh the power source and recheck both modes. A single fallback timer repeats the check every 3 seconds in closed-lid mode, otherwise every 60 seconds while display mode is active or closed-lid mode is starting. If a required subscription is unavailable, the 60-second interval drops to 5 seconds. The timer stops when both modes end. Sensors and charts use separate timers.
- **Temporary helper.** Changing the system sleep restriction requires administrator privileges. Keeping a helper for the approved interval allows repeated sessions without storing passwords or installing a persistent service.
- **Local history.** SQLite stores events and readings on the Mac. The app uses the same database for viewing and user-initiated exports.
- **Charts.** An asynchronous task reads up to 10,080 samples through a separate read-only SQLite connection. Switching tabs or ranges cancels the previous task. The page releases its arrays when hidden. The chart keeps extrema, while statistics, pointer lookup and CSV use full samples. A separate pointer overlay leaves the vector paths intact.
- **Power history.** The existing recording timer reads capacity, power source and charging status together. Optional JSON fields preserve older records. The strip groups consecutive states before chart reduction. A gap longer than 1.5 recording intervals breaks both the battery line and strip. Current power uses the existing system notifications. For legacy samples without a recorded interval, the reader uses logged power transitions in the same app session and estimates the interval from the median spacing. It never infers active charging or rewrites history.
- **Manual updates.** The [update button](../Sources/Views/UpdateCheckView.swift) in Status and About starts one asynchronous request to GitHub’s `releases/latest` endpoint. An ephemeral URL session allows 5 seconds of inactivity and 10 seconds total. Leaving the current page cancels the request. The check runs independently of the sleep controllers and scheduler.

## Authorization and sleep restoration

- [sudo and system authorization](../Sources/Core/PrivilegedAccess/HelperLaunch.swift#L27-L59). The Swift helper is bundled with the app. Touch ID depends on the Mac’s `sudo` configuration. **Authorize with macOS…** opens the system dialog as a fallback. The app does not store passwords, modify `sudoers` or install a persistent service.
- [Local connection](../Sources/Core/PrivilegedAccess/GuardChannel.swift). The app checks that the helper runs as root. The helper checks the app’s process ID and accepts [three session commands](../Sources/Core/PrivilegedAccess/GuardProtocol.swift) — confirm readiness, disable sleep and restore sleep.
- [Recovery](../Sources/Core/Power/SleepRecovery.swift). A pending marker is saved atomically before a session request and cleared once normal sleep is verified. For manual recovery a separate one-shot helper accepts only `recover`, checks the current state and can only allow sleep. The privileged process never reads the user snapshot.
- [Copy verification](../Sources/Core/PrivilegedAccess/HelperLaunch.swift#L12-L25). Before launch, `/bin/sh` copies the helper into a private, root-owned temporary directory and compares its SHA-256 against the digest embedded in the app. Normal exit removes the copy. This detects replacement of the helper alone. It cannot protect against replacement of the entire app.
- [Swift helper](../Sources/Helper/main.swift). The helper checks that sleep is allowed before running `pmset -a disablesleep 1`. This affects the **whole Mac** on all power sources. The display timeout and power mode remain unchanged.
- [Restoring sleep](../Sources/Core/ClosedLid/ClosedLidModeController.swift). On stop or disconnection, the helper removes its restriction with `pmset -a disablesleep 0` and verifies the result. The app checks again at the end of the session.

## Source guide

Start with `Sources/App/main.swift`. It starts AppKit and hands control to `AppDelegate`. The window and menu share one `SleepModeController` instance.

| Location | Responsibility |
|---|---|
| [`Sources/App/AppDelegate.swift`](../Sources/App/AppDelegate.swift) | Window setup, macOS notifications, and shutdown |
| [`Sources/App/BackgroundScheduler.swift`](../Sources/App/BackgroundScheduler.swift) | Power and lid notifications, deadlines and optional timers |
| [`Sources/Core/Preferences.swift`](../Sources/Core/Preferences.swift) | Language, menu actions and settings pages |
| [`Sources/Core/BackgroundSchedule.swift`](../Sources/Core/BackgroundSchedule.swift) | Sampling and history intervals |
| [`Sources/Core/Temperature/TemperatureThresholds.swift`](../Sources/Core/Temperature/TemperatureThresholds.swift) | Sensor thresholds, delay and which modes to stop |
| [`Sources/Core/Power/PowerRestrictions.swift`](../Sources/Core/Power/PowerRestrictions.swift) | Battery readings and shared and per-mode restrictions |
| [`Sources/Core/Display/DisplaySleepPreventer.swift`](../Sources/Core/Display/DisplaySleepPreventer.swift) | Lifetime of a display sleep assertion |
| [`Sources/Core/Temperature/Temperature.swift`](../Sources/Core/Temperature/Temperature.swift) | Experimental sensor readings |
| [`Sources/App/StatusMenu.swift`](../Sources/App/StatusMenu.swift) | Cup clicks, menu actions, and menu state |
| [`Sources/Views/MainView.swift`](../Sources/Views/MainView.swift) | Sidebar and page selection |
| [`Sources/Views/StatusView.swift`](../Sources/Views/StatusView.swift) | Mode controls and visible countdowns |
| [`Sources/Views/SystemComparison.swift`](../Sources/Views/SystemComparison.swift) | Power settings before and during sessions |
| [`Sources/Core/Power/PowerReport.swift`](../Sources/Core/Power/PowerReport.swift) | Read-only power reports and snapshots |
| [`Sources/Core/AppIdentity.swift`](../Sources/Core/AppIdentity.swift) | App name, build number and one-time preference migration |
| [`Sources/Core/GitHubUpdateChecker.swift`](../Sources/Core/GitHubUpdateChecker.swift) | Manual check, numeric release comparison and link to the matching GitHub release |
| [`Sources/Core/SleepModeController.swift`](../Sources/Core/SleepModeController.swift) | Event order and shared mode restrictions |
| [`Sources/Core/Display/DisplayModeController.swift`](../Sources/Core/Display/DisplayModeController.swift) | Display mode, pause and deadline |
| [`Sources/Core/ClosedLid/ClosedLidModeController.swift`](../Sources/Core/ClosedLid/ClosedLidModeController.swift) | Authorization, closed-lid mode and sleep restoration |
| [`Sources/Core/ClosedLid/LidEnvironment.swift`](../Sources/Core/ClosedLid/LidEnvironment.swift) | System operations replaced in tests |
| [`Sources/Core/Temperature/TemperatureProtection.swift`](../Sources/Core/Temperature/TemperatureProtection.swift) | System thermal state, sensor readings and alerts |
| [`Sources/Core/ModeDuration.swift`](../Sources/Core/ModeDuration.swift) | Presets, custom input validation and independent preferences in minutes. Each mode reads its preference at session start so later edits leave the deadline unchanged |
| [`Sources/Views/ModeDurationPicker.swift`](../Sources/Views/ModeDurationPicker.swift) | Duration picker for both modes and the custom dialog shared with the cup menu |
| [`Sources/Core/Display/DisplaySession.swift`](../Sources/Core/Display/DisplaySession.swift) | Display session deadline and battery threshold |
| [`Sources/Core/ClosedLid/LidMonitor.swift`](../Sources/Core/ClosedLid/LidMonitor.swift) | Lid sensor and connected display checks |
| [`Sources/Core/PrivilegedAccess/PrivilegedHelperClient.swift`](../Sources/Core/PrivilegedAccess/PrivilegedHelperClient.swift) | Helper lifecycle and command replies |
| [`Sources/Core/PrivilegedAccess/HelperLaunch.swift`](../Sources/Core/PrivilegedAccess/HelperLaunch.swift) | Helper verification and system authorization |
| [`Sources/Core/Journal/JournalCSV.swift`](../Sources/Core/Journal/JournalCSV.swift) | CSV field formatting |
| [`Sources/Helper/PrivilegedHelperService.swift`](../Sources/Helper/PrivilegedHelperService.swift) | PID checks, commands, access lifetime and sleep restoration |
| [`Sources/Core/Journal/Journal.swift`](../Sources/Core/Journal/Journal.swift) | Event storage and history clearing |
| [`Sources/Core/Journal/HistorySeries.swift`](../Sources/Core/Journal/HistorySeries.swift) | Statistics and chart points with preserved peaks |
| [`Sources/Core/Journal/HistorySource.swift`](../Sources/Core/Journal/HistorySource.swift) | Read-only chart queries and cancellation |
| [`Sources/Core/Journal/HistorySelection.swift`](../Sources/Core/Journal/HistorySelection.swift) | Remembered sensor selection and display names |
| [`Sources/Views/HistoryChart.swift`](../Sources/Views/HistoryChart.swift) | Chart axes, cursor, selection table and power strip |
| [`Sources/Views/HistoryLines.swift`](../Sources/Views/HistoryLines.swift) | Core Animation paths and gradient fill |
| [`Tests/ChartBenchmark/main.swift`](../Tests/ChartBenchmark/main.swift) | Chart rendering and memory comparison |
| [`Tests/Benchmarks/main.swift`](../Tests/Benchmarks/main.swift) | Isolated resource checks and process counters |
| [`Resources/Awake.icns`](../Resources/Awake.icns) | App icon copied into the bundle by local and CI builds |
| [`build.sh`](../build.sh) | Builds and signs the app inside `dist/` using the project’s unchanged `Info.plist`. |
| [`.github/scripts/package.zsh`](../.github/scripts/package.zsh) | Only a push to `master` builds the next release version. A manual run keeps the source version. The script restores the original plist even after a packaging failure. |
| [`Tools/install-distribution.zsh`](../Tools/install-distribution.zsh) | Checks the signed archive and checksum, then replaces the previous distribution with rollback on failure. |
| [`Tests/Distribution.zsh`](../Tests/Distribution.zsh) | Tests initial packaging, rollback, versioning and preservation of unrelated files. |
| [`Tools/generate-icon.sh`](../Tools/generate-icon.sh) | Regenerates the icon from [`Tools/Icon.swift`](../Tools/Icon.swift) on demand |
| [`Tests/Tests.swift`](../Tests/Tests.swift) | Scenario tests that run without launching the app |
| [`Tests/SleepModeBehavior.swift`](../Tests/SleepModeBehavior.swift) | Checks for independent modes, power changes, lid events and sensor limits |

### Execution paths

The window and menu share one `SleepModeController`. It forwards child updates to SwiftUI through Combine. Each mode owns a separate `DisplaySleepPreventer`, so stopping one leaves the other mode’s assertion intact.

1. **Display.** `toggleDisplay()` checks power and thermal restrictions. `DisplayModeController.start()` sets the deadline and calls `syncDisplay()`. Closing the lid releases this assertion while the timer keeps running.
2. **Lid.** `startLid()` checks restrictions. `ClosedLidModeController.start()` saves the recovery snapshot and calls `PrivilegedHelperClient`. The phase changes from `waiting` to `running` after the helper replies and the controller verifies the system sleep lock. The `stop()` method requests restoration. The `finishLid()` method checks the result and returns to `idle`.
3. **Screen changes.** In `tick()`, display mode updates before closed-lid mode. When the last external display disconnects, the lid controller releases its assertion before calling `displaysleepnow`. Tests use `LidEnvironment` to simulate readings and intercept the command.
4. **Temperature.** `BackgroundScheduler` passes readings to `applyReadings()`. `TemperatureProtection` evaluates thresholds and delays. The coordinator applies the selected action and returns notification text on the first breach.

## Updating the app icon

After editing `Tools/Icon.swift`, run `zsh Tools/generate-icon.sh` from the project root. The script renders ten PNGs in a temporary directory and replaces `Resources/Awake.icns` only after `iconutil` succeeds. It leaves the app version unchanged. Keep the updated ICNS alongside the drawing code so ordinary builds can copy it directly.

## Tests

The tests briefly prevent idle display sleep. The closed-lid test writes to a temporary file to simulate changes to system power settings.

The [update button test](../Tests/UpdateUI/main.swift) runs in an invisible SwiftUI window in English and Russian. A local `URLProtocol` leaves the first request unanswered. The test resizes the window, checks the button’s right alignment in Status and switches to About. It verifies cancellation, then simulates an offline error and retries from About. The test makes no external network requests.

```sh
zsh test.sh
swift format lint --strict --recursive Sources Tests Tools
```

## Reproducing the benchmark

The [benchmark](../Tests/Benchmarks/main.swift) uses an optimized Swift build (`-O`), temporary settings, a separate SQLite database, 120 sample writes and 15 close/reopen cycles. The window renders offscreen with a menu bar fallback while hidden. The test briefly prevents display sleep.

Memory is `ri_phys_footprint` at the end of each interval. CPU is the average percentage of one core over 5–12 seconds. Results vary with hardware and load. The tests excluded closed-lid mode, the privileged helper, other processes, WindowServer and energy usage.

The first command runs the scenarios. The second reads counters from a running instance for about 30 seconds. The third checks the test process for leaks.

Run `zsh benchmark.sh --power` to measure CPU, memory, interrupt wakeups and disk writes without a window, sensors or logging. It simulates a closed lid without the helper, prevents display sleep for 65 seconds and measures idle load again after stopping. Check counts include system events. This does not directly measure battery drain.

Run `zsh benchmark-charts.sh` to compare Swift Charts, SwiftUI Canvas and Core Animation in separate optimized processes. Each draws the same week of simulated one-minute readings for 3 and 17 sensors in a 580 × 210 pt area. For 17 sensors (13,226 plotted points), median time to submit the chart after warmup was 85.8, 1.3 and 1.6 ms respectively. Process footprint 150 ms after removing the sixth chart was 215.7, 134.0 and 14.3 MiB. We chose Core Animation for its lower retained footprint. The benchmark also exercises 60 cursor-overlay updates. It excludes database reads, the rest of the journal, GPU completion and WindowServer memory.

```sh
zsh benchmark.sh
zsh benchmark.sh "$(pgrep -x A1KeepAwake)"
leaks --noContent --atExit -- .build/ResourceCheck
```
