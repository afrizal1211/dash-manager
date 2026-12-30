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

1. Flash `Dash-Manager-0.1.0-KernelSU-Next-Magisk.zip` in KernelSU Next or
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
- **FPSGO**: MediaTek frame scheduler switch.
- **Reassert**: every owned override is saved to
  `/data/adb/dash-manager/owned.json` and re-applied on daemon start and when
  the screen comes back, so a reboot or a vendor reset does not silently drop
  a limit.
- **Per-app**: GPU, CPU policy7, brightness, swappiness, ZRAM, memory DVFS and
  refresh rate per foreground package. Profiles are stored in `/data/adb/dash-manager/app-profiles.json`
  (atomic save). When an app leaves, every control it owned is restored to
  the value the device held before. Global writes to controls owned by an
  active profile are refused.

## Protocol

One request per line, one answer per line over `@dash-manager-dashd`:

```text
GET settings | cpu | memory | status | app.profiles | daemon
GET gpu | charging | touch | display | display.studio | resolution | zram
GET system.colors | diagnostics
SET brightness <1..255> | swappiness <0..200> | gpu.profile <0..3>
SET gpu.range <minHz> <maxHz> | cpu.range <policy> <minKHz> <maxKHz>
SET cpu.governor <policy> <governor> | fpsgo <0|1>
SET charging.profile <0|25|33|65|85|90> | bypass <0|1> <threshold>
SET touch.profile <120|240> | display.color <mode> | display.temp <mode>
SET memory.dvfs <minHz> <maxHz> | refresh <hz> | zram <MiB> <algorithm>
SET system.colors wallpaper | <seedHex> <styleIndex>
SET system.contrast <-1..1>
SET app.profile {"package":"...","profile":{...}}
ACTION app.foreground <package> | app.leave | app.clear <package>
ACTION release.all | selftest | zram.compact | resolution.reset
ACTION refresh.reset | diagnostics.clear
```

Answers are `OK <json>` or `ERR <message>`.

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
