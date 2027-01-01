<p align="center">
  <img src=".github/assets/dash-manager-banner.png" alt="Dash Manager — Kernel Manager for POCO X8 Pro Max and Redmi Turbo 5 Max" width="960">
</p>

<h1 align="center">Dash Manager</h1>

<p align="center">
  <strong>Native hardware control for Xiaomi Dash, written from scratch.</strong>
</p>

<p align="center">
  <a href="https://github.com/afrizal1211/dash-manager/releases/latest"><strong>Download latest release</strong></a>
  &nbsp;·&nbsp;
  <a href="#installation">Installation</a>
  &nbsp;·&nbsp;
  <a href="#controls">Controls</a>
  &nbsp;·&nbsp;
  <a href="#architecture">Architecture</a>
  &nbsp;·&nbsp;
  <a href="#protocol">Protocol</a>
</p>

<p align="center">
  <a href="https://github.com/afrizal1211/dash-manager/actions/workflows/ci.yml"><img src="https://github.com/afrizal1211/dash-manager/actions/workflows/ci.yml/badge.svg" alt="CI status"></a>
  <a href="https://github.com/afrizal1211/dash-manager/actions/workflows/build.yml"><img src="https://github.com/afrizal1211/dash-manager/actions/workflows/build.yml/badge.svg" alt="App and module build status"></a>
</p>

<p align="center">
  <code>dash</code> &nbsp;·&nbsp; <code>arm64</code> &nbsp;·&nbsp; Rust daemon &amp; Flutter UI
</p>

---

## Built for Dash

Dash Manager is a native hardware-control app for Xiaomi Dash (`dash`,
MediaTek MT6991, Immortalis-G925). It is written from scratch — not a port.

<table>
  <tr>
    <td width="50%" valign="top">
      <strong>Performance controls</strong><br>
      GPU profiles and frequency ranges, CPU governor and range controls, and the MediaTek FPSGO switch.
    </td>
    <td width="50%" valign="top">
      <strong>Display and memory</strong><br>
      Panel backlight control and kernel swappiness, with ZRAM size and algorithm exposed as read-only.
    </td>
  </tr>
  <tr>
    <td valign="top">
      <strong>Per-app profiles</strong><br>
      GPU, CPU policy7, brightness and swappiness settings can follow the foreground package.
    </td>
    <td valign="top">
      <strong>Rootless app, privileged daemon</strong><br>
      The Flutter app never runs as root. A separate Rust daemon owns kernel and vendor nodes.
    </td>
  </tr>
</table>

The APK never runs as root and does not request privileged Android
permissions. A separate privileged Rust daemon (`dashd`) owns every kernel and
vendor node, reached over an abstract Unix socket guarded by `SO_PEERCRED`
against the installed app's UID.

## Installation

**Requirements:** a supported `dash` device with KernelSU Next or Magisk.

1. Download `Dash-Manager-<version>-KernelSU-Next-Magisk.zip` from the
   [latest release](https://github.com/afrizal1211/dash-manager/releases/latest).
2. Flash the ZIP in KernelSU Next or Magisk.
3. Reboot.
4. Open Dash Manager and enable its Accessibility service in Android Settings
   so foreground app changes reach the daemon (required for automatic per-app
   profiles).
5. Create a per-app profile in the **Per-App** tab.

<details>
<summary><strong>What installation and removal change</strong></summary>

The module installs `bin/dashd` and `DashManager.apk`, writes the app UID to
`/data/adb/dash-manager/app.uid`, and starts the daemon on boot.

Uninstalling the module removes `/data/adb/dash-manager`. The APK stays
installed and shows a connection error once the daemon is gone.

</details>

## Controls

### Performance

- **GPU**: profile 0 (driver default) / 1 (balanced) / 2 (max) / 3 (power
  save), or explicit floor/ceiling on the GED ladder.
- **CPU**: policy7 governor and frequency range, validated against the live
  OPP table.
- **FPSGO**: MediaTek frame scheduler switch.

### Display and memory

- **Display**: backlight level 1..255 mapped onto the panel raw scale (0..16383).
- **Memory**: kernel swappiness 0..200; ZRAM size/algorithm are read-only.

### Per-app profiles

- **Per-app**: GPU, CPU policy7, brightness and swappiness per foreground
  package. Profiles are stored in `/data/adb/dash-manager/app-profiles.json`
  (atomic save). When an app leaves, every control it owned is restored to
  the value the device held before. Global writes to controls owned by an
  active profile are refused.

## Architecture

| Path | Role |
|------|------|
| [`daemon/`](daemon/) | Privileged Rust daemon: node inventory, verified writes, ownership and restore, per-app profiles, abstract socket |
| [`app/`](app/) | Flutter UI (Overview, Performance, System, Per-App) + Android socket/foreground channels |
| [`module/`](module/) | KernelSU Next / Magisk root module (`module.prop`, `customize.sh`, `service.sh`, `action.sh`, `uninstall.sh`) |
| [`tools/`](tools/) | Module ZIP assembly and contract checks |
| [`.github/workflows/`](.github/workflows/) | CI checks and APK/module release builds |

## Protocol

One request per line, one answer per line over `@dash-manager-dashd`:

```text
GET settings | cpu | memory | status | app.profiles | daemon
SET brightness <1..255> | swappiness <0..200> | gpu.profile <0..3>
SET gpu.range <minHz> <maxHz> | cpu.range <policy> <minKHz> <maxKHz>
SET cpu.governor <policy> <governor> | fpsgo <0|1>
SET app.profile {"package":"...","profile":{...}}
ACTION app.foreground <package> | app.leave | app.clear <package>
ACTION release.all | selftest
```

Answers are `OK <json>` or `ERR <message>`.

## Development

### Local verification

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
