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
    <a href="#highlights">Highlights</a>
    &nbsp; · &nbsp;
    <a href="docs/guide.md">Guide</a>
  </p>

</div>

---

Built for **POCO X8 Pro Max / Redmi Turbo 5 Max** — Xiaomi Dash
(`dash`, MediaTek MT6991). Requires **KernelSU Next or Magisk**.

## Highlights

- **Hardware tuning** — CPU/GPU governors and frequency ranges, ZRAM, and memory controls.
- **Automatic per-app profiles** — app picker, presets, import/export, and restoration when a game closes.
- **Gaming telemetry** — FPSGO or root SurfaceFlinger FPS, temperatures, utilization, and power readings.
- **Floating overlays** — Default, RTSS, and Chart styles with selectable metrics and draggable placement.
- **Game history** — automatic recording, session charts, comparisons, and JSON export.
- **AMOLED-first UI** — five main tabs, dark/light themes, dynamic color, and compact layouts.

## Preview

![Current Dash Manager UI: Overview, Tuning, Monitor, Per-App, and Settings on MT6991](docs/verification-2027-01-02/app-preview-current.jpg)

[View gaming screenshots and recording details](docs/guide.md#games-recording-and-analytics)

## Installation

1. Download `Dash-Manager-<version>-KernelSU-Next-Magisk.zip` from the [latest release](https://github.com/afrizal1211/dash-manager/releases/latest).
2. Flash the module in **KernelSU Next or Magisk**, then reboot.
3. Open **Dash Manager** and enable its **Accessibility service** for automatic app detection.
4. Create an enabled profile in **Per-App**, then **Save Profile**. It activates when the game opens; **Apply now** is optional.

FPS and sensor availability depend on the device and ROM. The app identifies its
measurement source; unsupported readings remain unavailable. Shizuku is not required.

## Documentation

- [User guide and supported controls](docs/guide.md)
- [Architecture and development](docs/guide.md#development)
- [Roadmap and device verification](docs/ui-redesign-roadmap.md)

Active development: the main branch can include changes not yet in the latest release.
