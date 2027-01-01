# Games and analytics verification

The user requested Games and Auto-Recording, Performance History Logs, and
Game Performance Analytics before further milestone work. The shared contract
is documented in [gaming-plan-2027-01-02.md](gaming-plan-2027-01-02.md).

## Baseline

Before these changes, the latest verified baseline had 145 passing Flutter
tests and 121 passing Rust tests. The installed APK was built from `a30bc81`.
The live daemon included the GPU telemetry correction from `a08d94a`.

The connected MT6991 device had no active Per-App profile or owned controls.
Its profile file SHA-256 was
`819fc8938448f5ff5e41f75c99ea1b798dc7450d49291a48585474fa0a47b9e6`.
No gaming data directory existed. The previous APK is backed up locally
before installing the new implementation.

## Verification status

The implementation passes automated checks and the device checks below.
The ARM64 release APK and daemon are installed on the rooted Xiaomi Dash
MT6991 device running Android API 37. The previous APK and daemon were
retained for rollback. This feature does not complete the remaining redesign
milestones or the broader release qualification.

### Automated checks and builds

- Flutter: 155 tests pass, including ten gaming checks. Static analysis reports
  no issues. Formatting and diff checks pass.
- Rust: 136 tests pass (134 library and two binary tests). Clippy passes with
  warnings denied. Coverage includes package attribution, missing FPS, recording
  lifecycle, bounded storage, checkpoint recovery, and configuration validation.
- Android: 13 unit tests pass, including seven gaming overlay policy checks.
- The ARM64 daemon release builds in 17.29 seconds with 16 KiB LOAD alignment.
- The ARM64 release APK builds in 73.9 seconds, with a reported size of 18.8 MB.
- Builds run sequentially with a 4 GiB memory limit, 3 GiB memory pressure
  threshold, 200% CPU quota, nice 15, and idle I/O priority. The idle Gradle
  daemon was stopped after verification.

### Device checks

- Games loads 71 launchable applications with real labels and icons. Normal
  launch works with automation disabled and creates no recording.
- Per-game automatic recording starts for Honor of Kings and Wuthering Waves.
  Returning Home ends recording. Stop prevents automatic restart until the
  application leaves the foreground. Missing FPS samples remain missing.
- Launch & record starts a one-off session while automatic recording is off.
  Switching the screen off ends that session.
- Auto-record all games recognizes Honor of Kings through Android game metadata
  with an empty explicit target list.
- Automatic overlay activation creates the Android overlay window and foreground
  service for a selected game. Returning Home stops the automatic overlay.
  A separately started manual overlay survives the same foreground transition.
- Disconnecting the Accessibility service during an active Honor of Kings
  recording ends that recording. The check confirmed three samples before
  disconnection. The original service list was restored afterward.
- Five completed game sessions, including their complete samples, survive a
  daemon restart. Floating-point summaries are compared within serialization
  precision; identifiers, sample counts, and unavailable readings are preserved.
- A controlled recording checkpoints 16 samples after 31.635 seconds. Restarting
  the daemon recovers those same samples as an interrupted session. Only this
  temporary test session was removed afterward.
- History groups the retained sessions into two games. Clear-all confirmation
  followed by Cancel preserves all five sessions. Deleting temporary QA sessions
  preserves the other game history.
- Analytics displays individual and combined sessions, statistics, coverage,
  temperature curves, estimated intervals, and comparison of two sessions.
- Export through Android's document picker saves valid version-1 JSON with
  source `fpsgo_scheduler`. All four selected Honor of Kings sessions and their
  26 complete samples match the daemon data.
- Final checks confirm unchanged daemon tuning settings and profile file hash,
  the original Accessibility service list, no active or armed recording,
  automatic options off, an empty target configuration, and the overlay off.
  System rotation remains enabled with user rotation 0.

The retained records are short launch and lifecycle checks, not gameplay
benchmarks. Observed scheduler estimates must not be presented as verified
game presentation rates.

### Screenshots

These captures show actual device data and the existing selected dynamic theme.

![Games and automatic recording](verification-2027-01-02/gaming-games.jpg)
![Performance history](verification-2027-01-02/gaming-history.jpg)
![Game analytics](verification-2027-01-02/gaming-analytics.jpg)
![Sampled FPS and temperature charts](verification-2027-01-02/gaming-charts.jpg)

### Measurement and QA limits

Recording uses exact game-process or colon-subprocess matching for FPSGO
scheduler layers. Missing or disagreeing matching rates produce unavailable
FPS. No Choreographer, SurfaceFlinger, or Shizuku presentation provider is added
by this change. Estimated intervals are `1000 / sampled FPS`, not measured
frame-time traces. Percentiles and coverage describe samples, not individual
frames. Unsupported sensors remain unavailable.

The existing live overlay FPS attribution issue remains separate: its legacy
provider can select the maximum across unrelated layers. The stricter recording
provider does not resolve that existing issue. Measured overlay bounds and the
existing blocking CPU sample also remain on the prior issue list.

Long gameplay, battery overhead, landscape cutout coverage, and the complete
permission-denial matrix still need broader device QA. The existing foreground
detector is required for automatic behavior.

## Repeatable lifecycle check

Use `tools/verify-gaming-device.py` for a repeatable recording lifecycle
check. It temporarily changes recording preferences, launches the supplied
installed games, restores preferences in `finally`, and preserves the new
sessions for inspection. It never edits tuning profiles. Start from Home
without an active recording or active tuning profile.

```sh
python3 tools/verify-gaming-device.py --serial DEVICE_SERIAL \
  --package com.levelinfinite.sgameGlobal \
  --package com.kurogame.wutheringwaves.global
```
