# Dash Manager

Native hardware-control app for Xiaomi Dash (`dash`, MediaTek MT6991,
Immortalis-G925), written from scratch — not a port.

The APK never runs as root and does not request privileged Android
permissions. A separate privileged Rust daemon (`dashd`) owns every kernel and
vendor node, reached over an abstract Unix socket guarded by `SO_PEERCRED`
against the installed app's UID.

## Components

| Path | Role |
|------|------|
| `daemon/` | Privileged Rust daemon: node inventory, verified writes, ownership and restore, per-app profiles, abstract socket |
| `app/` | Flutter UI (Overview, Performance, System, Per-App) + Android socket/foreground channels |
| `module/` | KernelSU Next / Magisk root module (`module.prop`, `customize.sh`, `service.sh`, `action.sh`, `uninstall.sh`) |
| `tools/` | Module ZIP assembly and contract checks |
| `.github/workflows/` | CI checks and APK/module release builds |

## Install

1. Flash `Dash-Manager-0.1.6-KernelSU-Next-Magisk.zip` in KernelSU Next or
   Magisk. It installs `bin/dashd`, installs `DashManager.apk`, writes the app
   UID to `/data/adb/dash-manager/app.uid`, and starts the daemon on boot.
2. Reboot.
3. Open Dash Manager and enable its Accessibility service in Android Settings
   so foreground app changes reach the daemon (required for automatic per-app
   profiles).
4. Create a per-app profile in the **Per-App** tab.

Uninstalling the module removes `/data/adb/dash-manager`. The APK stays
installed and shows a connection error once the daemon is gone.

## Controls

- **GPU**: profile 0 (driver default) / 1 (balanced) / 2 (max) / 3 (power
  save), or explicit floor/ceiling on the GED ladder.
- **CPU**: policy7 governor and frequency range, validated against the live
  OPP table.
- **Display**: backlight level 1..255 mapped onto the panel raw scale (0..16383).
- **Memory**: kernel swappiness 0..200; ZRAM size/algorithm, ZRAM compaction,
  and the memory (DDR) DVFS floor/ceiling from the published kernel steps.
- **Refresh**: the panel's preferred rate at the native canvas, through the
  display service; the ROM keeps deciding until one is set.
- **System Colors**: Material You seed colour, style and contrast. The daemon
  validates and builds the setting; the app writes it as the logged-in user.
- **FPSGO**: MediaTek frame scheduler switch. Also a per-app profile control,
  restored on release like every other control.
- **Touch**: panel report rate 120 or 240 Hz, or 1000 Hz Output. 1000 Hz
  Output is resampled output, not a 1000 Hz panel: the panel stays at 240 Hz
  and the daemon interpolates touch frames to a 1 ms stream (TouchFeature HAL
  profile 2 + touch boost). The HAL is put back to its native profile when
  the mode is released.
- **Thermal guard**: caps each CPU cluster at its minimum frequency through
  `/sys/devices/virtual/thermal/thermal_message/cpu_limits` when the hottest
  thermal zone reaches a ceiling (0 off, 35..60 °C, 3 °C hysteresis). Writing
  the node takes one `cpuN <kHz>` line per write and rejects `-1`; clearing
  writes each cluster's ceiling back (or the maximum of a CPU range the daemon
  still owns). The guard touches only its own limits, never another control's
  ownership; the ceiling is kept in `/data/adb/dash-manager/thermal-guard.txt`.
- **Reassert**: every owned override is saved to
  `/data/adb/dash-manager/owned.json` and re-applied on daemon start and when
  the screen comes back, so a reboot or a vendor reset does not silently drop
  a limit.
- **Charging**: fast-charge profile (0/25/33/65/85/90), bypass charging
  above a threshold, and a charge limit through
  `/sys/class/power_supply/usb/soc_limit` (0 off, 50..100 stops charging at
  that percent). Charge limit is also a per-app control (`charge_limit`).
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
  JSON; import accepts JSON or `base64:` and merges profiles and presets.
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
- **Foreground detection**: the accessibility service sends
  `ACTION app.foreground <package>` to the daemon directly over the socket,
  so per-app profiles keep switching while the app is closed. When the app is
  open, the Flutter layer also refreshes to reflect the new state.

## Protocol

One request per line, one answer per line over `@dash-manager-dashd`:

```text
GET settings | cpu | memory | status | app.profiles | daemon
GET gpu | charging | touch | display | display.studio | resolution | zram
GET system.colors | diagnostics | fpsgo | thermal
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

## Local verification

```sh
cargo fmt --check
cargo clippy --all-targets -- -D warnings
cargo test
shellcheck -x module/*.sh tools/*.sh
(cd app && flutter analyze && flutter test)
```

Building the APK and the arm64 daemon requires Android SDK/NDK; use
`.github/workflows/build.yml` (or `gh workflow run build.yml`). Pushing a
`v*` tag publishes the APK, module ZIP and checksum as a GitHub release.
