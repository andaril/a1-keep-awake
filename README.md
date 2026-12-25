<img src="docs/icon.png" width="92" align="right" alt="a1 Keep Awake">

# a1 Keep Awake

**English** · [Русский](README.ru.md)

A native Swift app for macOS that controls display sleep and MacBook lid sleep independently. Keep a dashboard visible during a presentation, or close the lid while a build, download or local agent keeps running.

**Apple silicon · macOS 14+ · English and Russian · [MIT](LICENSE)**

| Mode | What happens | Administrator access |
|---|---|---|
| **Keep display on** | Prevents idle display sleep. Closing the lid pauses this mode while its timer keeps counting down. | No |
| **Run with lid closed** | Keeps the Mac awake with the lid shut. By default, the app requests display sleep if only the built-in screen is connected. | [Required for the session](#why-sudo) |

Each mode has its own timer and battery cutoff. You can run both together. When you reopen the lid, display mode resumes if its timer is still active.

## Build and run

Install the Xcode Command Line Tools. Quit any running copy before rebuilding. The [build script](build.sh) compiles for arm64, generates the icon and ad hoc signs the local app. No third-party packages are required.

```sh
git clone --branch develop https://github.com/andaril/a1-keep-awake.git
cd a1-keep-awake
zsh build.sh
open "a1 Keep Awake.app"
```

If you already have the source, run the last two commands from the project root. On first launch, the app [copies supported settings and history](Sources/Core/AppIdentity.swift) from the older Awake profile and leaves it intact.

## Quick start

1. Open **Status**, choose a duration and switch on a mode. For closed-lid mode, authorize the request and **wait for “Ready to close the lid”** before closing it. Keep the running MacBook on a ventilated surface and out of closed bags.
2. **Left-click the cup** to toggle display mode. Under **Settings → General → Left click on cup**, you can assign closed-lid mode or the main window instead. Right-click, Control-click or Option-click opens the menu. A filled cup means display mode is enabled. A crescent means closed-lid mode is active. Both symbols can appear together.
3. By default, **⌘W** hides the window and leaves sessions running. **Stop all** ends both sessions. **⌘Q** ends them and quits.

<a id="why-sudo"></a>

## Why does the app ask for `sudo`?

**Only closed-lid mode needs administrator privileges.** That includes a request at launch if you enable that option. Display mode uses a [temporary macOS activity](Sources/Core/Session.swift#L207-L221). Reading power settings, monitoring sensors and viewing history do not require `sudo`.

The privileged code is in **[Sources/Core/SleepGuard.swift](Sources/Core/SleepGuard.swift)**. You can inspect each step before authorizing it.

- [Authorization and the exact sudo call](Sources/Core/SleepGuard.swift#L73-L90) — the app launches a fixed script using `/usr/bin/sudo` and `/bin/zsh -f`. Touch ID depends on the Mac’s `sudo` configuration. If needed, **Authorize with macOS…** runs the same script through the system authorization dialog. The app does not collect or store your password.
- [System change and restoration](Sources/Core/SleepGuard.swift#L5-L35) — the script checks that sleep is allowed, then runs `pmset -a disablesleep 1` for all power sources. This affects the **whole Mac**. If sleep is already disabled, the app refuses to take over. The display timeout and power mode remain unchanged.
- [End of session](Sources/Core/SleepGuard.swift#L101-L109) — the app closes a pipe watched by a helper. The helper also detects an unexpected app exit. It runs `pmset -a disablesleep 0` and verifies the result, with up to three attempts. [Session.swift](Sources/Core/Session.swift#L299-L331) checks again when the helper exits.

Avoid changing `disablesleep` in another utility during a session. Power loss or forcibly terminating the helper can interrupt recovery.

### If the Mac still won’t sleep

End the session and check the system state in Terminal.

```sh
pmset -g
pmset -g assertions
```

If `SleepDisabled` is 0 or absent, check **Sleep blockers** for other processes. **Only if it remains 1 after the session and no other utility needs it**, restore normal sleep with `sudo pmset -a disablesleep 0`, then check `pmset -g` again.

## Settings and local data

- **Power and battery.** Set independent time limits, stop at low charge (15% by default) or require AC power. Unplugging stops AC-only sessions. Reconnecting does not restart them.
- **Temperature.** By default, a serious or critical macOS thermal state stops both modes. Optional per-sensor limits can warn you or end sessions after a delay. [Sensor readings](Sources/Core/Temperature.swift) use an unofficial interface and can be missing or inaccurate. Keep the macOS thermal check enabled.
- **History.** Filter events, record battery and temperature charts independently and export CSV. The local [SQLite database](Sources/Core/Journal.swift) is stored at `~/Library/Application Support/net.andaril.keepawake/history.sqlite`. Default limits are 7 days and 10 MiB. Turning recording off preserves existing entries.
- **Diagnostics.** Status compares the original settings with each mode. Power settings explains the values for AC and battery. Sleep blockers lists active restrictions.

## Performance

**9.52 MiB at hidden launch** on a MacBook Pro with Apple M4 Pro and macOS 27.3. Creating the window on first use reduced startup memory by about 73%. The app reuses the window once opened. Closing it does not bring memory back to 9.52 MiB.

| Scenario | Memory before optimization | After | CPU after |
|---|---:|---:|---:|
| Hidden launch | 35.27 MiB | 9.52 MiB | 0.025% |
| Display mode, window hidden | 35.56 MiB | 9.63 MiB | 0.002% |
| 17 sensors every 5 seconds | 40.41 MiB | 10.03 MiB | 0.040% |
| Status | 37.78 MiB | 35.24 MiB | 0.011% |
| Status with live timer | 37.83 MiB | 35.69 MiB | 0.966% |
| History | 44.36 MiB | 45.16 MiB | 0.018% |
| Window closed after 15 cycles | 47.06 MiB | 48.02 MiB | 0.036% |

Enable **General → Start with window hidden** if you normally use the menu bar. Hiding the window stops the onscreen one-second countdown. With both modes and measurements off, the app listens for system events without periodic polling.

<details>
<summary>Test conditions and reproduction</summary>

The [benchmark](Benchmarks/main.swift) used optimized Swift builds (`-O`) with the same scenarios before and after the changes. It used temporary settings, a separate SQLite database, 120 sample writes and 15 close/reopen cycles. The window rendered offscreen with the menu bar icon disabled. The test briefly prevents display sleep.

Memory is `ri_phys_footprint` at the end of each interval. CPU is the average percentage of one core over 5–12 seconds. Results vary with hardware and load. The tests excluded closed-lid mode, child processes, WindowServer and energy usage.

The first command runs the scenarios. The second reads counters from a running instance for about 30 seconds.

```sh
zsh benchmark.sh
zsh benchmark.sh "$(pgrep -x A1KeepAwake)"
```

</details>

## Development

Development happens on `develop`. When [reporting an issue](https://github.com/andaril/a1-keep-awake/issues), include your Mac model, macOS version, power source and steps to reproduce. Remove personal data from diagnostics before posting.


The tests briefly prevent idle display sleep. The closed-lid test writes to a temporary file to simulate changes to system power settings.

```sh
zsh test.sh
swift format lint --strict --recursive Sources Tests Tools Benchmarks
```

<details>
<summary>Source guide and session lifecycle</summary>

Start with `Sources/App/main.swift`. It starts AppKit and hands control to `AppDelegate`. The window and menu share one `Session` instance. When a button and a menu item perform the same action, update the shared logic in `Session`.

| Location | Responsibility |
|---|---|
| [`Sources/App/AppDelegate.swift`](Sources/App/AppDelegate.swift) | Window setup, macOS notifications, and shutdown |
| [`Sources/App/Background.swift`](Sources/App/Background.swift) | Power and lid notifications, deadlines and optional timers |
| [`Sources/Core/Preferences.swift`](Sources/Core/Preferences.swift) | Language, scheduling and threshold rules |
| [`Sources/Core/Temperature.swift`](Sources/Core/Temperature.swift) | Experimental sensor readings |
| [`Sources/App/StatusMenu.swift`](Sources/App/StatusMenu.swift) | Cup clicks, menu actions, and menu state |
| [`Sources/Views/MainView.swift`](Sources/Views/MainView.swift) | Sidebar and page selection |
| [`Sources/Views/StatusView.swift`](Sources/Views/StatusView.swift) | Mode controls and visible countdowns |
| [`Sources/Views/SystemComparison.swift`](Sources/Views/SystemComparison.swift) | Power settings before and during sessions |
| [`Sources/Core/PowerReport.swift`](Sources/Core/PowerReport.swift) | Read-only power reports and snapshots |
| [`Sources/Core/AppIdentity.swift`](Sources/Core/AppIdentity.swift) | App name and one-time preference migration |
| [`Sources/Core/Session.swift`](Sources/Core/Session.swift) | Mode coordination, battery, power, and thermal checks |
| [`Sources/Core/DisplaySession.swift`](Sources/Core/DisplaySession.swift) | Display session deadline and battery threshold |
| [`Sources/Core/LidMonitor.swift`](Sources/Core/LidMonitor.swift) | Lid sensor and connected display checks |
| [`Sources/Core/SleepGuard.swift`](Sources/Core/SleepGuard.swift) | Authorization, child processes, and restoration of the system sleep setting |
| [`Sources/Core/Journal.swift`](Sources/Core/Journal.swift) | Event storage and history clearing |
| [`Sources/Core/HistorySeries.swift`](Sources/Core/HistorySeries.swift) | Statistics and chart points with preserved peaks |
| [`Benchmarks/main.swift`](Benchmarks/main.swift) | Isolated resource checks and process counters |
| [`Tools/Icon.swift`](Tools/Icon.swift) | Build-time icon generation |
| [`Tests/Tests.swift`](Tests/Tests.swift) | Scenario tests that run without launching the app |

### Execution paths

1. **Display.** The display switch or a cup click assigned to display mode calls `toggleDisplay()`. The `syncDisplay()` method manages the temporary display sleep restriction. Closing the lid releases it while the timer keeps running.
2. **Lid.** The `startLid()` method checks the safeguards and launches `SleepGuard`. The session moves from `waiting` to `running` when macOS confirms that sleep is disabled. The `stopLid()` method closes the pipe and moves the session to `stopping`. After the script exits, `finished()` checks that sleep is allowed again and returns the session to `idle`.

On system events, deadlines and fallback checks, `tick()` checks the safeguards, updates display mode, then handles the lid. This order lets the app release the display restriction before it calls `displaysleepnow`.

</details>

## License

[MIT](LICENSE) © 2026 andaril
