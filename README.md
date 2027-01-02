<div align="center">

  <img src=".github/assets/dash-manager-banner.png" alt="Dash Manager — Kernel Manager for Poco X8 Pro Max and Redmi Turbo 5 Max" width="100%">

  <h1>Dash Manager</h1>
  <p><strong>Your hardware. Your control.</strong></p>
  <p>Native kernel and hardware control, built specifically for Dash.</p>

  <p>
    <a href="https://github.com/afrizal1211/dash-manager/actions/workflows/ci.yml"><img src="https://github.com/afrizal1211/dash-manager/actions/workflows/ci.yml/badge.svg" alt="CI status"></a>
    <a href="https://github.com/afrizal1211/dash-manager/actions/workflows/build.yml"><img src="https://github.com/afrizal1211/dash-manager/actions/workflows/build.yml/badge.svg" alt="App and module build status"></a>
  </p>

  <p><code>dash</code> &nbsp; · &nbsp; <code>arm64</code> &nbsp; · &nbsp; Rust daemon &amp; Flutter UI</p>

  <p>
    <a href="https://github.com/afrizal1211/dash-manager/releases/latest"><strong>Download latest</strong></a>
    &nbsp; · &nbsp;
    <a href="#installation">Installation</a>
    &nbsp; · &nbsp;
    <a href="#controls">Controls</a>
    &nbsp; · &nbsp;
    <a href="#development">Development</a>
  </p>

</div>

---

## Built for Dash

Made for **POCO X8 Pro Max** and **Redmi Turbo 5 Max** — Xiaomi Dash
(`dash`, MediaTek MT6991, Immortalis-G925). Written from scratch, not a port.

<table>
  <tr>
    <td width="50%" valign="top">
      <strong>Performance, precisely</strong><br>
      GPU profiles, CPU governors, frequency ranges, and MediaTek FPSGO.
    </td>
    <td width="50%" valign="top">
      <strong>Power on your terms</strong><br>
      Charge limits, bypass charging, fast-charge profiles, and thermal guard.
    </td>
  </tr>
  <tr>
    <td valign="top">
      <strong>A more personal display</strong><br>
      Refresh rate, brightness, touch modes, and Material You colors.
    </td>
    <td valign="top">
      <strong>Memory control</strong><br>
      Swappiness, ZRAM size and algorithm, compaction, and DDR frequency limits.
    </td>
  </tr>
  <tr>
    <td valign="top">
      <strong>The right profile, automatically</strong><br>
      Per-app settings, global presets, and restoration when an app leaves.
    </td>
    <td valign="top">
      <strong>Know what changed</strong><br>
      Verified writes, per-control ownership, read-only self-tests, and persistent diagnostics.
    </td>
  </tr>
</table>

The app never runs as root. A separate privileged Rust daemon, `dashd`,
handles kernel and vendor controls through a local socket authenticated
against the installed app's UID.

## App experience

Five tabs organize hardware controls and live readings:

- **Overview** — live hardware metrics, CPU clusters, device status, active controls, and system tools.
- **Tuning** — GPU and CPU controls and power settings.
- **Monitor** — FPS source selection, hardware telemetry, callback diagnostics, and recent charts.
- **Per-App** — foreground context, saved profiles, and global presets.
- **Settings** — AMOLED Black, Dark, Light, System, or Dynamic color theme, interface density, reduced motion, overlay configuration, and access status.

The redesigned interface uses grouped cards and a floating navigation dock.
AMOLED Black is the default. Dark uses graphite surfaces. Existing theme choices
remain saved. Dynamic color uses the Android system accents where supported and
falls back to the fixed palette elsewhere. Density and reduced motion also persist.

GPU clock telemetry uses the selected physical operating point reported by GED.
Dash's generic devfreq clock can retain a stale value, including 910 MHz.
Unavailable GED readings display as unavailable; the selected operating point
does not measure a powered-off GPU clock. See the [device verification](docs/ui-redesign-roadmap.md#gpu-clock-telemetry-correction--2027-01-02).

Per-App editing now uses a dedicated page with expandable sections and persistent save actions. See the [editor verification](docs/ui-redesign-roadmap.md#dedicated-per-app-editor--2027-01-02).
Governor and UFS scheduler overrides use kernel-published choices. Unsupported saved values must be corrected or disabled before saving a profile or preset.
CPU/GPU and Memory DVFS ranges also require published frequency steps. Missing tables disable
range controls; unsupported saved ranges must be corrected or disabled.
Per-App touch and refresh rates also use device-published choices. Missing rates
disable new overrides; unsupported saved rates must be corrected or disabled
before saving a profile or preset.
CPU hotplug overrides require a complete daemon state report and start from
the live online cores. Invalid selections must be corrected or disabled; each
CPU policy keeps at least one core online.
Charging overrides require independent daemon support for fast-charge limits,
charge limits, and bypass charging. Invalid saved values must be corrected or
disabled before saving; valid custom charge limits remain unchanged.
Display overrides require the daemon's display service capability. Colour and
white-balance choices follow its published modes. Sunlight, Silky, Video, and
Dolby overrides provide explicit On/Off choices, separate from enabling an override.
FPSGO overrides require a readable kernel switch state. New drafts use its live
On/Off value; unavailable overrides must be removed before saving a profile or
preset. FPSGO controls frame scheduling separately from FPS measurement.
Search profiles by package name and sort by package or enabled state. Duplicate
opens a draft for another app; saving a new profile cannot overwrite an existing
package. Profile actions wrap on narrow screens.
Profile cards, foreground context, the editor, and the installed-app picker
resolve application names and icons. Icons load per visible package; unavailable
apps retain their package name and a generic icon. The picker shows loading,
empty, no-match, and access-error states.
The editor previews Balanced, Performance, and Battery Friendly frequency
templates before staging changes. They use published CPU/GPU steps, with maximum
caps of 75%, 100%, and 50% respectively, rounded down to a supported step (or
the lowest step when necessary). Custom keeps the current draft. These are
starting points, not measured performance or battery guarantees. Save Profile
persists the draft. Saved global presets have a separate preview and explicit
Apply globally action.

The UI redesign is in progress. See the [implementation milestones](docs/ui-redesign-roadmap.md)
and [repository audit](docs/ui-redesign-m1-2027-01-02.md) for scope and verification gates.

![UI foundation running on Xiaomi Dash MT6991](docs/verification-2027-01-02/primary-screens.jpg)

These device captures show the UI foundation. Screen restructuring, additional
FPS providers, and final QA remain in progress.

## Games, recording, and analytics

Open **Monitor → Games** to search installed applications, choose automatic
overlay targets, and enable recording per game. **Auto-record all games**
also recognizes Android game metadata and explicitly selected applications.
Recording and overlay automation are independent and disabled by default.
Launch normally or choose **Launch & record** for a single session.
The existing Accessibility service detects the focused application; leaving
the game or switching the screen off ends recording. Stop suppresses automatic
recording until that application leaves the foreground.

**Performance history** groups sessions by game. Open a game for sampled FPS
statistics, coverage, temperatures, utilization, signed battery power, charts,
session selection, and comparison. Export complete sessions as JSON through
Android's document picker. Deletion requires confirmation and preserves active
recordings. The daemon retains 30 completed sessions, samples every two seconds,
and checkpoints active recordings every 30 seconds. Sessions split at 3600
samples; interrupted checkpoints recover after a restart.

Choose **Overlay & recording source** in Games: FPSGO scheduler (default) or
SurfaceFlinger presentation through the existing root daemon. Stop an active or
armed recording before changing source. Each session retains its source. History
filters by source before calculating aggregates or opening analytics; exports
retain that identity. Missing, stale, conflicting, or unmatched readings stay
unavailable without switching providers. FPSGO matches rendering-thread process
identity; SurfaceFlinger matches the exact foreground SurfaceView.
FPSGO intervals are estimates of `1000 / FPS`. SurfaceFlinger stores the mean
interval between actual presentations in each sampled window. Neither is a
rendering duration or a per-frame trace; percentiles describe samples. Recording does not
change tuning profiles. Automatic overlays preserve overlays started manually.
See the [gaming verification report](docs/gaming-verification-2027-01-02.md)
for completed checks and remaining limitations.

<p align="center">
  <img src="docs/verification-2027-01-02/gaming-games.jpg" width="30%" alt="Games and automatic recording on MT6991" />
  <img src="docs/verification-2027-01-02/gaming-history.jpg" width="30%" alt="Recorded game history on MT6991" />
  <img src="docs/verification-2027-01-02/gaming-charts.jpg" width="30%" alt="Sampled FPS and temperature analytics on MT6991" />
</p>

## Monitoring and floating overlay

Monitor samples hardware once per second while open. Its **FPS meter** offers
**Scheduler (FPSGO)** and **Presentation (root)** sources. Selection affects the
meter only and defaults to FPSGO when the meter is recreated. Overlay styles
and new sessions use the separate Games source setting, which defaults to FPSGO.
FPSGO scheduler rates are attributed to the detected foreground
package through rendering-thread process identity. They never choose the fastest
unrelated layer. Missing access, expired foreground detection, unreadable data,
and conflicting matching layers produce unavailable FPS. The meter shows the
measurement source and daemon-read age; FPSGO does not expose frame timestamps.
These scheduler rates are not measured presentation timing. Missing sensors
remain unavailable.

Expand **Monitor → Application callbacks** for optional Choreographer diagnostics
inside Dash Manager. This reports callback cadence and mean callback interval,
not game FPS, presentation timing, or rendering time. Sampling starts only when
expanded and stops when collapsed, covered by another route, hidden by another
tab, or paused. Callback readings never feed gaming overlays or session history.
Enabling the diagnostic requests frame callbacks and can increase display work.

Hardware monitoring, overlays, and session recording share one on-demand daemon
snapshot per second. CPU utilization uses counter differences between fresh
snapshots. The first read, missing counters, and gaps longer than five seconds
show unavailable CPU until the next valid interval. No telemetry worker polls
while no consumer requests readings.

The daemon also exposes opt-in **SurfaceFlinger presentation diagnostics** through
`GET fps.presentation`. This uses the existing root daemon and exact foreground
SurfaceView names. It reports recent presentation intervals, sample age, and
explicit unavailable states. Select **Monitor → FPS meter → Presentation (root)**
to inspect this provider. It reports actual presentation cadence and mean
presentation interval, which is not rendering time. Invalid, ambiguous, stale,
or missing presentation records remain unavailable without a scheduler fallback.
Sampling pauses across hidden tabs, covered routes, and activity pause. The
same root provider can be selected for all overlay styles and new recordings
through Games. Shizuku is not required or integrated. See the
[M4 integration verification](docs/ui-redesign-roadmap.md#m4-root-overlay-and-recording-integration--2027-01-02).

Enable **Settings → Floating overlay → Show overlay**, then grant Android's
**display over other apps** permission. One foreground service draws three styles:

| Style | Display |
|-------|---------|
| **Default** | Compact grouped readings with a configurable FPS color |
| **RTSS** | Aligned hardware rows with category colors |
| **Chart** | FPS history, source-labeled frame interval, optional average, and CPU/GPU utilization gauges |

Choose individual CPU, GPU, NPU, SoC, battery, RAM, and swap metrics. Customize
colors, sample interval (500/1000/2000 ms), chart history (15/30/60 seconds),
and position. Drag to move and snap to an edge; tap to toggle compact/expanded
view or double-tap to open the app. Temporary hide keeps the service running.
Existing overlay metric choices migrate when the new settings are saved.

Settings distinguish the saved preference, permission, running service, and
attached window. Disabling the overlay prevents sticky restart from reviving it.
Sampling requests do not overlap; responses for changed settings are discarded.

The frame interval is **estimated as 1000/FPS with FPSGO**. With SurfaceFlinger,
it is the **mean interval between actual presentations** in the sampled window.
Neither measures rendering time or per-frame latency. The average uses sampled
FPS history. Missing readings leave chart gaps; a source or attributed package
change starts a new history. Root readings expire after two seconds, including
transport delay, without falling back to FPSGO.

**SF root** identifies SurfaceFlinger measurement through the root daemon. It is
separate from the game's graphics API. **VK/Vulkan** or **OGL/OpenGL** labels
require reliable API attribution and remain hidden when unavailable. Settings
previews are illustrative. Unavailable sensor readings are never fabricated.
Overlay positions use measured window dimensions and system/cutout insets,
with bounds recalculated after resizing, dragging, and rotation.

These changes are on the main branch; published releases may contain older code.
See the [overlay engineering report](docs/overlay-report-2027-01-02.md) for
verification and remaining device checks.

## Installation

**Requirements:** a supported `dash` device with KernelSU Next or Magisk.

1. Download the module ZIP from the [latest release](https://github.com/afrizal1211/dash-manager/releases/latest).
   Choose `Dash-Manager-<version>-KernelSU-Next-Magisk.zip` and flash it in
   KernelSU Next or Magisk.
2. Reboot.
3. Open Dash Manager and enable its Accessibility service in Android Settings
   so foreground app changes reach the daemon (required for automatic per-app
   profiles).
   Detection reads the package of the focused application window, without
   reading text or traversing its contents. Game assistant panels do not
   replace the foreground game merely because they emit a window event.
   The **Per-App** context shows the current access and service connection.
   Expand **Automatic activation access** for **Accessibility settings** or
   **Check status**. Status also refreshes when returning to the app.
4. Create an enabled per-app profile in the **Per-App** tab and tap **Save Profile**.
   The profile activates automatically when its game opens. **Apply now** is an
   optional manual action; it is not required before opening the game.

<details>
<summary><strong>What installation and removal change</strong></summary>

The module installs `bin/dashd` and `DashManager.apk`, writes the app UID to
`/data/adb/dash-manager/app.uid`, and starts the daemon on boot.

Uninstalling the module removes `/data/adb/dash-manager`. The APK stays
installed and shows a connection error once the daemon is gone.

</details>

## Controls

Expand a category for supported controls, ranges, and restore behavior.

<details>
<summary><strong>Performance &amp; memory</strong> — GPU, CPU, FPSGO, ZRAM, and DDR</summary>

- **GPU**: profile 0 (driver default) / 1 (balanced) / 2 (max) / 3 (power
  save), or explicit floor/ceiling on the GED ladder.
- **CPU**: per-cluster governors and frequency ranges for policy0, policy4,
  and policy7, validated against each live OPP table.
- **Memory**: kernel swappiness 0..200; ZRAM size/algorithm, ZRAM compaction,
  and the memory (DDR) DVFS floor/ceiling from the published kernel steps.
- **FPSGO**: MediaTek frame scheduler switch. Also a per-app profile control,
  restored on release like every other control.

</details>

<details>
<summary><strong>Display &amp; touch</strong> — brightness, refresh rate, colors, and touch modes</summary>

- **Display**: backlight level 1..255 mapped onto the panel raw scale (0..16383).
- **Refresh**: the panel's preferred rate at the native canvas, through the
  display service; the ROM keeps deciding until one is set.
- **System Colors**: Material You seed colour, style and contrast. The daemon
  validates and builds the setting; the app writes it as the logged-in user.
- **Touch**: panel report rate 120 or 240 Hz, or 1000 Hz Output. 1000 Hz
  Output is resampled output, not a 1000 Hz panel: the panel stays at 240 Hz
  and the daemon interpolates touch frames to a 1 ms stream (TouchFeature HAL
  profile 2 + touch boost). The HAL is put back to its native profile when
  the mode is released.

</details>

<details>
<summary><strong>Charging &amp; thermals</strong> — charge limits, bypass, and thermal guard</summary>

- **Charging**: fast-charge profile (0/25/33/65/85/90), bypass charging
  above a threshold, and a charge limit through
  `/sys/class/power_supply/usb/soc_limit` (0 off, 50..100 stops charging at
  that percent). Charge limit is also a per-app control (`charge_limit`).
- **Thermal guard**: caps each CPU cluster at its minimum frequency through
  `/sys/devices/virtual/thermal/thermal_message/cpu_limits` when the hottest
  thermal zone reaches a ceiling (0 off, 35..60 °C, 3 °C hysteresis). Writing
  the node takes one `cpuN <kHz>` line per write and rejects `-1`; clearing
  writes each cluster's ceiling back (or the maximum of a CPU range the daemon
  still owns). The guard touches only its own limits, never another control's
  ownership; the ceiling is kept in `/data/adb/dash-manager/thermal-guard.txt`.

</details>

<details>
<summary><strong>Profiles &amp; ownership</strong> — per-app settings, presets, and automatic restore</summary>

- **Reassert**: every owned override is saved to
  `/data/adb/dash-manager/owned.json` and re-applied on daemon start and when
  the screen comes back, so a reboot or a vendor reset does not silently drop
  a limit.
- **Per-app**: GPU, CPU, brightness, swappiness, charging, bypass, charge
  limit, touch, display color/temperature, sunlight, silky, video, Dolby,
  memory DVFS, refresh rate and FPSGO per foreground package. Profiles are stored in
  `/data/adb/dash-manager/app-profiles.json` (atomic save). When an app
  leaves, every control it owned is restored to the value the device held
  before. Global writes to controls owned by an active profile are refused.
- **Presets**: named global control sets stored beside the profiles. Applying
  a preset is all-or-nothing: a failed control rolls back to the previous
  global state. `preset.release` gives back only the controls the preset took.
- **Per-control release**: `GET settings` lists every owned control with its
  owner, original and applied value; `ACTION release <control>` gives one
  control back without touching the rest.
- **Profiles import/export**: the Per-App screen shows the whole document as
  JSON; import accepts JSON, base64, or `base64:` and merges profiles and presets.
  Matching names are replaced. Multiline documents travel as one encoded protocol
  line, and malformed documents are rejected before sending.
- **Foreground detection**: the accessibility service sends
  `ACTION app.foreground <package>` to the daemon directly over the socket,
  so per-app profiles keep switching while the app is closed. When the app is
  open, the Flutter layer also refreshes to reflect the new state.

</details>

<details>
<summary><strong>Diagnostics &amp; recovery</strong> — self-test, persistent logs, and daemon restart</summary>

- **Self-test**: `ACTION selftest` is read-only. It reports `{device,
  gpuLadderSteps, cpuPolicies, backlightMaxRaw, checks:[{name, state,
  detail}], summary:{ok, drift, unsupported, idle, other}}` for daemon,
  socket, module, app-uid, cpu-policy-0/4/7, gpu, display, charging,
  charge-limit, bypass, touch, touch-resampler, zram, memory-dvfs,
  thermal-guard, system-colors, resolution, per-app and fpsgo. The Diagnostics
  screen runs it automatically when opened and can copy the whole report as
  text. The self-test never writes to the daemon log.
- **Diagnostics log**: failures and refusals are kept in memory and in
  `diagnostics.json` inside the state directory (at most 200 entries), so the
  log survives a daemon restart or reboot. `ACTION diagnostics.clear` empties
  both.
- **Daemon restart**: `ACTION daemon.restart` releases every owned control,
  then replaces the daemon process with a fresh one (the lock is inherited, so
  no second daemon can race it).

</details>

## Development

### Architecture

The APK does not request privileged Android permissions. The privileged
daemon owns every kernel and vendor node, reached over an abstract Unix
socket guarded by `SO_PEERCRED` against the installed app's UID.

| Path | Role |
|------|------|
| [`daemon/`](daemon/) | Privileged Rust daemon: node inventory, verified writes, ownership and restore, per-app profiles, abstract socket |
| [`app/`](app/) | Flutter UI (Overview, Tuning, Monitor, Per-App, Settings) + Android socket, foreground detection, and overlay service |
| [`module/`](module/) | KernelSU Next / Magisk root module (`module.prop`, `customize.sh`, `service.sh`, `action.sh`, `uninstall.sh`) |
| [`tools/`](tools/) | Module ZIP assembly and contract checks |
| [`.github/workflows/`](.github/workflows/) | CI checks and APK/module release builds |

<details>
<summary><strong>Socket protocol reference</strong></summary>

One request per line, one answer per line over `@dash-manager-dashd`:

```text
GET settings | cpu | memory | status | app.profiles | daemon
GET gpu | charging | touch | display | display.studio | resolution | zram
GET system.colors | diagnostics | fpsgo | thermal | fps | metrics
SET brightness <1..255> | swappiness <0..200> | gpu.profile <0..3>
SET gpu.range <minHz> <maxHz> | cpu.range <policy> <minKHz> <maxKHz>
SET cpu.governor <policy> <governor> | fpsgo <0|1>
SET charging.profile <0|25|33|65|85|90> | bypass <0|1> <threshold>
SET charge.limit <0|50..100>
SET touch.profile <120|240|1000> | display.color <mode> | display.temp <mode>
SET memory.dvfs <minHz> <maxHz> | refresh <hz> | zram <MiB> <algorithm>
SET thermal.guard <0|35..60>
SET system.colors wallpaper | <seedHex> <styleIndex>
SET system.contrast <-1..1>
SET app.profile {"package":"...","profile":{...}}
SET app.profiles.import <json | base64:...>
ACTION app.foreground <package> | app.leave | app.clear <package>
ACTION release <control> | release.all | selftest | zram.compact
ACTION resolution.reset | refresh.reset | diagnostics.clear
ACTION daemon.restart
ACTION preset.save <name> <json> | preset.delete <name>
ACTION preset.apply <name> | preset.release
```

Answers are `OK <json>` or `ERR <message>`.

`GET charging` includes `chargeLimitSupported` and `chargeLimit`; `GET
settings` includes the same two fields. The charge limit is ownership bit
`1 << 28` (`chargeLimit`, JSON target `{"limit": n}`).

`GET gpu` includes `ladderHz` (the Mali frequency ladder in Hz, fastest
first) and `GET cpu` includes `frequencies` per cluster (the cpufreq OPP
table in kHz, fastest first). The app's range editors move only along those
kernel steps, for global controls and per-app profiles alike.

`GET fps` preserves its diagnostic `layers`, `processes`, GPU load, and ceiling
fields. Its additive `measurement` object contains `source`, `status`, `package`,
`fps`, `readAtUnixMs`, and `frameTimestampAvailable`. The source is
`fpsgo_scheduler`; only `status: available` carries an attributed rate. Foreground
heartbeats expire after eight seconds. The read timestamp records when the daemon
examines scheduler data, not when an individual frame was presented.

`GET fps.presentation` is an independent diagnostic endpoint. It returns
`source: surfaceflinger_presentation`, `access: root_daemon`, `status`, and the
detected `package`. Available readings include `fps`, `meanPresentIntervalMs`,
`frameAgeMs`, `frameCount`, `windowMs`, and the exact `layer`. Intervals come from
actual presentation timestamps in a recent two-second window; the displayed
mean interval is not CPU/GPU rendering duration. Multiple live matching layers,
missing timestamps, expired foreground heartbeats, and frames older than two
seconds remain unavailable. Display refresh period alone never produces FPS.
Reads are cached per package for one second, recheck frame age on each response,
and run outside the kernel-control ownership lock. This endpoint does not change
the existing `GET fps` contract or recording source.

`GET metrics` keeps its existing nullable hardware fields and adds
`readAtUnixMs` and `cpuIntervalMs`. Responses within one second share the same
snapshot, including its read timestamp. CPU utilization is calculated over
`cpuIntervalMs`; this field is null whenever CPU utilization is unavailable.
Hardware telemetry reads do not hold the kernel-control ownership lock.

</details>

### Local verification

```sh
cargo fmt --check
cargo clippy --all-targets -- -D warnings
cargo test
shellcheck -x module/*.sh tools/*.sh
(cd app && flutter analyze && flutter test)
(cd app/android && ./gradlew :app:testDebugUnitTest)
```

Building the APK and the arm64 daemon requires Android SDK/NDK; use
`.github/workflows/build.yml` (or `gh workflow run build.yml`). Pushing a
`v*` tag publishes the APK, module ZIP and checksum as a GitHub release.
