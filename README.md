<img src="docs/icon.png" width="92" align="right" alt="a1 Keep Awake">

# a1 Keep Awake

**English** · [Русский](README.ru.md)

A native Swift app for macOS that controls display sleep and MacBook lid sleep independently. Keep a dashboard visible during a presentation, or close the lid while a build, download or local agent keeps running.

**Apple silicon · macOS 14+ · English and Russian · [MIT](LICENSE)**

| Mode | What happens | Administrator access |
|---|---|---|
| **Keep display on** | Prevents idle display sleep. Closing the lid pauses this mode while its timer keeps counting down. | No |
| **Run with lid closed** | Keeps the Mac awake with the lid shut. By default, the app requests display sleep if only the built-in screen is connected. | [Required](#why-sudo) |

Each mode has its own timer and battery cutoff. You can run both together. When you reopen the lid, display mode resumes if its timer is still active.

Under **Modes → Run with lid closed**, turn on **Keep external displays on** to prevent idle display sleep during a closed-lid session. This option is off by default and works independently of **Keep display on**. It applies to all active screens until you open the lid, disconnect the last external display or end the session. macOS controls the built-in panel while an external display is connected.

![a1 Keep Awake showing an active display session and the Mac’s power settings](docs/status.png)

*In this example, another session already holds the sleep lock, so closed-lid mode is unavailable.*

<details>
<summary>Explore settings, authorization and temperature limits</summary>

**General** · Choose what clicking the cup does and when the Dock icon appears.

![General settings](docs/settings.png)

**Modes** · Set independent limits and choose when to authorize closed-lid mode.

![Mode settings and authorization](docs/modes.png)

**Temperature** · Use the macOS thermal state or add experimental sensor limits.

![Thermal protection and sensor settings](docs/temperature.png)

</details>

[Changelog](CHANGELOG.md) · [Privacy and removal](#privacy)

## Build and run

Install the Xcode Command Line Tools. Quit any running copy before rebuilding. The [build script](build.sh) compiles for arm64, copies the bundled icon from `Resources/Awake.icns` and ad hoc signs the local app. No third-party packages are required.

```sh
git clone --branch develop https://github.com/andaril/a1-keep-awake.git
cd a1-keep-awake
zsh build.sh
open "dist/a1 Keep Awake.app"
```

If you already have the source, run the last two commands from the project root. Local builds keep the version from `Info.plist`. Each successful build replaces the app, ZIP and SHA-256 checksum in `dist/` after verifying the signed app and unpacked archive. On first launch, the app [copies supported settings and history](Sources/Core/AppIdentity.swift) from the older Awake profile and leaves it intact.

### Installing without a Developer ID

Build from source using the steps above. You can move the finished app to Applications after quitting it. The app is signed locally (ad hoc) and has no Apple notarization. This signature does not establish the publisher’s identity.

If you received a ZIP, verify its source before opening it. Extract the app, move it to Applications and open it once. If macOS cannot verify the developer, review [Apple’s instructions](https://support.apple.com/en-us/102445). For a copy you trust, choose **System Settings → Privacy & Security → Open Anyway** and confirm. Do not override malware or damage warnings. Leave Gatekeeper enabled.

## Quick start

Choose **Custom…** in **Status**, **Settings → Modes** or the cup menu to set a timer from 1 minute to 7 days. Enter `1` for one minute. Both `75` and `1:15` give you an hour and 15 minutes. Each mode remembers its own duration for the next session. Choose **Indefinitely** to run without a timer.

1. Open **Status**, choose a duration and switch on a mode. For closed-lid mode, authorize the request and **wait for “Ready to close the lid”** before closing it. Keep the running MacBook on a ventilated surface and out of closed bags.
2. **Left-click the cup** to toggle display mode. Under **Settings → General → Left click on cup**, you can assign closed-lid mode or the main window instead. Right-click, Control-click or Option-click opens the menu. A filled cup means display mode is enabled. A crescent means closed-lid mode is active. Both symbols can appear together.
3. By default, **⌘W** hides the window and leaves sessions running. Hiding or minimizing the window removes the app icon from the Dock. Right-click the menu bar cup and choose **Open a1 Keep Awake** to return. The cup stays available while the window is hidden, even if you normally hide it. **Stop all** ends both sessions. **⌘Q** ends them and quits.

<a id="why-sudo"></a>

## Why does the app ask for `sudo`?

**Closed-lid mode and manual sleep recovery require administrator privileges.** That includes a request at launch if you enable that option. Display mode uses a [temporary macOS activity](Sources/Core/Display/DisplaySleepPreventer.swift). Reading power settings, monitoring sensors and viewing history do not require `sudo`.

Choose a policy in **Settings → Modes → Closed-lid authorization**.

| Policy | When approval is needed again |
|---|---|
| Every time (default) | Each time you start closed-lid mode |
| 15 minutes or 1 hour | The first start after expiry. Repeated starts do not extend the deadline |
| Until quit | After you quit the app or revoke access |
| At launch until quit | Once when the app launches. Approval alone leaves sleep unchanged. Automatic closed-lid mode is a separate setting |

**Stopping the mode restores normal sleep immediately.** During the selected interval, a privileged helper stays in memory so the app can disable sleep again without another prompt. Expiry leaves a running session alone. **Revoke access** ends both the closed-lid session and the helper. Stop the mode before changing the policy. Only the policy preference survives quitting.

- [sudo and system authorization](Sources/Core/PrivilegedAccess/HelperLaunch.swift#L27-L59). The Swift helper is bundled with the app. Touch ID depends on the Mac’s `sudo` configuration. **Authorize with macOS…** opens the system dialog as a fallback. The app does not store passwords, modify `sudoers` or install a persistent service.
- [Swift helper](Sources/Helper/main.swift). The helper checks that sleep is allowed before running `pmset -a disablesleep 1`. This affects the **whole Mac** on all power sources. The display timeout and power mode remain unchanged.
- [Restoring sleep](Sources/Core/ClosedLid/ClosedLidModeController.swift). On stop or disconnection, the helper removes its restriction with `pmset -a disablesleep 0` and verifies the result. The app checks again at the end of the session.

Avoid changing `disablesleep` in another utility during a session. Power loss or forcibly terminating the helper can interrupt recovery.

### Recovery after an interruption

Open **Settings → Recovery** to compare the current system sleep lock with the first successful check. For existing installations, this starts with the first launch of a version that supports recovery. The snapshot lives in `~/Library/Application Support/net.andaril.keepawake/sleep-recovery.json` and survives resetting app preferences.

If the lock remains after an interrupted session, the app opens Recovery and skips automatic closed-lid startup. Check that no other utility needs the lock. Click **Restore sleep…** and confirm. The app requests separate authorization and verifies the result.

Recovery can only clear `SleepDisabled` on AC and battery. It never imposes a sleep lock or changes display timers or power modes. If sleep was already disabled at the first check, recovery requires a recorded unfinished session that started with sleep allowed.

### If the Mac still won’t sleep

End the session and check the system state in Terminal.

```sh
pmset -g
pmset -g assertions
```

If `SleepDisabled` is 0 or absent, check **Sleep blockers** for other processes. **Only if it remains 1 after the session and no other utility needs it**, restore normal sleep with `sudo pmset -a disablesleep 0`, then check `pmset -g` again.

## Settings and local data

- **Power and battery.** Set independent time limits, stop at low charge (15% by default) or require AC power. Unplugging stops AC-only sessions. Reconnecting does not restart them.
- **Temperature.** By default, a serious or critical macOS thermal state stops both modes. Optional per-sensor limits can warn you or end sessions after a delay. [Sensor readings](Sources/Core/Temperature/Temperature.swift) use an unofficial interface and can be missing or inaccurate. Keep the macOS thermal check enabled.
- **History.** Filter events, record battery and temperature charts independently and export CSV. The local [SQLite database](Sources/Core/Journal/Journal.swift) is stored at `~/Library/Application Support/net.andaril.keepawake/history.sqlite`. Default limits are 7 days and 10 MiB. Turning recording off preserves existing entries.
- **Temperature chart.** Use **All sensors** to select or clear all sensors. A dash in the checkbox means some are selected. Click the target icon to isolate one sensor. The app remembers your selection, even if you clear it. Hover over a row to highlight its line or over the chart to inspect recorded values. A dash in the readings means the sensor had no sample at that time. CSV includes the original readings for all selected sensors.
- **Battery chart.** **Now** shows the current charge and power source. Green shading marks periods on external power, including when charging is paused. The strip distinguishes charging, external power without charging and battery use. For older samples, the app can infer the power source from recorded transitions, but cannot tell whether the battery was charging. Brief changes between samples may be missed.
- **Diagnostics.** Status compares the original settings with each mode. Power settings explains the values for AC and battery. Sleep blockers lists active restrictions.

<a id="privacy"></a>

## Privacy and removal

Click **Check for Updates** in **Status** or **About** to [check the latest stable release on GitHub](Sources/Core/GitHubUpdateChecker.swift). The app contacts GitHub only when you click the button. If a newer version is available, follow the link to its release page. Downloads and installation are manual. If GitHub is unreachable, you can keep using both modes and try again later.

The app has no telemetry, analytics SDK or automatic uploads. Events and optional temperature and battery readings stay on this Mac. [CSV export](Sources/Views/JournalView.swift) writes to a location you choose. A folder synced by a cloud service may upload that file. Review exports before sharing them.

### Uninstall

1. Export any history you want to keep. Disable **General → Open at login**. Stop both modes, revoke any remaining access under **Modes**, then quit with **⌘Q**. If the app reports a restoration problem, follow [the sleep checks above](#why-sudo) first.
2. Move **a1 Keep Awake.app** to the Trash. The helper is included in the bundle. There is no separate system service to uninstall.
3. **Optional permanent data removal.** In Finder, use **Go → Go to Folder** to move `~/Library/Application Support/net.andaril.keepawake` to the Trash. This removes the local journal, charts and recovery snapshot. To erase preferences, run the command below after quitting.

```sh
defaults delete net.andaril.keepawake
```

If you previously used Awake, the old `local.a1.Awake` profile may still exist. Deleting current preferences resets the migration marker. To prevent a future reimport, remove the old profile too with `defaults delete local.a1.Awake` **only if you no longer need its settings and history**. Remove exported CSV files and any source checkout separately if desired.

## Performance

Measured on a MacBook Pro with Apple M4 Pro and macOS 27.3. For the lowest startup footprint, enable **General → Start with window hidden**.

| Scenario | Memory | CPU (one core) |
|---|---:|---:|
| Hidden launch | 14.49 MiB | 0.037% |
| Keep display on, window hidden | 14.88 MiB | 0.004% |
| 17 sensors polled every 5 seconds | 15.38 MiB | 0.107% |
| Status | 37.81 MiB | 0.018% |
| Status with live timer | 37.95 MiB | 1.020% |
| History | 55.47 MiB | 0.016% |
| Window hidden after 15 cycles | 59.14 MiB | 0.016% |

In a separate run, `leaks` found no leaks after 15 close/reopen cycles. This short test cannot rule out leaks during extended use.

Memory is `ri_phys_footprint` at the end of each interval. CPU is the average percentage of one core over 5–12 seconds. Results vary with hardware and load. The tests excluded closed-lid mode, the privileged helper, other processes, WindowServer and energy usage.

## Support

When [reporting an issue](https://github.com/andaril/a1-keep-awake/issues), include your Mac model, macOS version, power source and steps to reproduce. Remove personal data from diagnostics before posting.

[Architecture, tests and benchmark instructions](docs/architecture.md)

## License

[MIT](LICENSE) © 2026 andaril
