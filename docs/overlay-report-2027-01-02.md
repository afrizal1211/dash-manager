# Overlay 3-Style + FPS Monitoring — Engineering Report (2027-01-02)

Extends the existing FPS meter, daemon telemetry, and floating overlay. No new FPS
backend, no second overlay service, no new Flutter dependencies. The daemon stays
the only kernel writer.

## 1. What shipped

Three overlay styles, selectable live from Settings → Floating overlay:

- **Default** — grouped pill lines, cyan labels, white values, FPS in the
  configured colour.
- **RTSS** — aligned label/value rows with per-category label colours and an
  `MT6991` hardware header.
- **Chart** — FPS header with estimated frame time and average, a bounded
  history line (newest right, gaps break the line), CPU/GPU circular gauges,
  and the Default telemetry lines underneath.

Plus: preset + custom positioning with drag and edge snap, compact/expanded
toggle, temporary hide, tap-to-toggle / double-tap-to-open, and a status line
that distinguishes preference, permission, service running, and window attached.

## 2. Source-of-truth fix (the status-sync bug)

The old `OverlayService.isEnabled()` read only the SharedPreference, so the UI
could show `ON` while no pill existed, or the sticky restart could resurrect a
pill the user had disabled. Now:

- `@Volatile runningService` / `windowAttached` are set in `onCreate`/after
  `addView` and cleared in `onDestroy` and every stop path.
- `status` returns `canDraw`, `enabled` (preference), `running`,
  `windowAttached`, `hidden`, and the current config as separate facts.
- The null-intent sticky restart only shows a pill if the preference is still
  enabled; otherwise the service stops itself.
- `start` returns `false` (and clears the preference) when permission is
  missing or `startForegroundService` throws.

On the Flutter side the toggle no longer trusts the saved preference: after a
start it polls the live status until `running && windowAttached` matches the
request (bounded), so the toggle never freezes a stale snapshot.

## 3. Config and migration

Single store: SharedPreferences `dash_manager`, keys `o_*`, version
`overlay_config_version=2`. An install without the version key derives the
effective config from the legacy `overlay_metrics` set
(`fps→fpsEnabled`, `cpu→cpu_util`, `gpu→gpu_util`, `temp→hottest`,
`battery→bat_percent`). Nothing is reset; the first save from the new UI writes
v2. `saveMetrics` keeps the legacy coarse channel working for older builds.

Invalid channel values fall back safely server-side: unknown style/position →
defaults, malformed colours → defaults (`#RRGGBB` regex, upper-cased),
`intervalMs` snapped to 500/1000/2000, `chartSeconds` to 15/30/60, unknown
metric keys dropped.

## 4. Honest data only

- Frame time is always `1000/FPS` and labelled `~X.Xms est`.
- Renderer/API is read from `fps.renderer`/`fps.api`; the current daemon
  supplies neither, so the segment is hidden rather than showing `--`.
- Metrics with no reading are never fabricated; the whole row hides when every
  metric in its group is unavailable.
- Chart history stores `Int?` so a missing sample breaks the line instead of
  drawing a straight interpolation.

## 5. Daemon additions (read-only, nullable)

- `diagnostics.rs`: `Kind` enum, `classify_kind`, `Temps`, `temps()`,
  `kind_temps()` — one scan, max valid zone per kind. Device-verified prefixes
  `cpu-*`, `gpu*`, `soc-*`, `apu-*` (NPU reports the `-274000` sentinel and is
  filtered).
- `telemetry.rs`: `MemInfo`/`parse_meminfo`, `battery_power_mw`, and snapshot
  fields `cpuTempC/gpuTempC/npuTempC/socTempC`, `ramUsedKB`,
  `swapTotalKB/swapFreeKB/swapUsedKB/swapUsedPercent`,
  `batteryCurrentUA/batteryVoltageUV/batteryPowerMW`. Missing nodes stay `null`.
- FPS is unchanged: canonical FPSGO layer report.

## 6. Files

| File | Change |
|---|---|
| `app/android/.../OverlayConfig.kt` | New: config model, store, legacy migration, formatters (287 lines) |
| `app/android/.../OverlayChannel.kt` | Rewritten: honest `status`/`config`/`visible`/`start` (96) |
| `app/android/.../OverlayService.kt` | Rewritten: 3 styles, chart, gauges, drag, status flags (1070) |
| `app/android/.../MainActivity.kt` | Channel registration |
| `app/android/app/build.gradle.kts` | `testImplementation junit` |
| `app/android/app/src/test/.../OverlayConfigTest.kt` | New: 6 pure-logic tests (88) |
| `app/lib/src/overlay_preference.dart` | Rewritten: `OverlayConfig`/`OverlayStatus`/`OverlayPreference` (509) |
| `app/lib/src/screens/overlay_card.dart` | Rewritten: segmented FPS/Metrics/Style, preview (900) |
| `app/lib/src/screens/settings_screen.dart` | New: Settings shell hosting the card (151) |
| `app/lib/src/screens/monitor_screen.dart` | New: live monitor surface (406) |
| `app/lib/main.dart`, `ui.dart`, `controller.dart` | Shell, design system, FPS source plumbing |
| `app/test/app_smoke_test.dart` | +368 lines: overlay config, 3-style preview, persistence |
| `daemon/src/diagnostics.rs` | +168/-28: kind-based temperature classification |
| `daemon/src/telemetry.rs` | New (287): meminfo, battery power, richer snapshot |

## 7. Verification

| Gate | Result |
|---|---|
| `dart format --set-exit-if-changed lib test` | 0 changed, exit 0 |
| `flutter analyze --no-pub` | No issues found |
| `flutter test --no-pub` | 49/49 passed |
| `./gradlew :app:testDebugUnitTest` | 6/6 passed |
| `cargo fmt --check` | clean |
| `cargo clippy --all-targets -- -D warnings` | clean |
| `cargo test --offline` / `--all` | 117 + 2 passed |
| `flutter build apk --release --no-pub` | 51.8 MB built |

### Device QA (Xiaomi Dash `2602BRT18C`, serial `95T4EEOZBAHILBBI`, 1280×2772)

Verified against the live window manager, not screenshots alone:

1. **Enable** — service record created, `overlay_enabled=true`, window
   `ty=APPLICATION_OVERLAY`, `mHasSurface=true`, `isVisible=true`, size
   247×264 at `gr=TOP END CENTER` (matches `o_position=top_right`).
2. **Status settles** — the UI converged from "service not running" to
   `Preference on · Permission granted · Service running · Window attached`
   once the window attached; no ghost pill and no false `ON`.
3. **Stats live** — Default shows a bare FPS number (row label supplies "FPS"),
   RTSS and Chart spell out `NNN FPS`; the API segment stays hidden because the
   daemon reports no renderer.
4. **Style switch** — RTSS and Chart both rendered live over the app; Chart drew
   a real history with honest gaps, MT6991 header present in RTSS.
5. **Position** — switching to `Top right` re-anchored the window to
   `TOP END`; the preference persisted.
6. **Disable** — dash overlay window gone (count 0), service record gone,
   `overlay_enabled=false`; UI reports OFF.
7. **Re-enable** — window returned at the same anchor with `o_style=default`
   and `o_position=top_right` intact, legacy `overlay_metrics` still present.

The daemon binary was rebuilt for `aarch64-linux-android` (NDK r28c, 16 KB
page-aligned) and swapped in on device; the running daemon is the new build.

## 8. Limitations

- Renderer/API badges remain hidden until the daemon exposes an FPS source
  name; the plumbing is in place (`fps.renderer`/`fps.api`).
- Frame time and average are estimates derived from the coarse 1 Hz FPS sample,
  labelled as such; they are not per-frame measurements.
- Swap rows only appear when `/proc/meminfo` reports swap.
- Kotlin lifecycle/positioning/style behaviour is covered by the device run, not
  by JVM tests (the window manager needs a device); the pure config/formatting
  logic is unit-tested and the build is the compile gate.
- No commit or push was performed. The working tree still holds the whole
  feature; reconcile with the docs-only `8eda86a` on `origin/main` before any
  release.

## 9. Continuation fixes

Visibility requests refuse to create a disabled service. Service destruction clears temporary hide state. Sampling permits one outstanding daemon request pair and discards responses after stop, disable, or configuration changes.

Android compilation and existing JVM tests passed: ./gradlew :app:testDebugUnitTest --offline. Device verification and delayed-response regression coverage remain pending. No commit or push occurred.

## 10. M4 attribution follow-up

The preceding build and publication statements describe the earlier checkpoints.
The current implementation replaces maximum-layer FPS selection with an explicit
foreground FPSGO measurement. Default, RTSS, and Chart identify the source as
FPSGO, reset history across package changes, and suppress unavailable averages.
The latest tests, rooted MT6991 verification, restored device state, and remaining
M4/M5 acceptance limits are recorded in the
[M4 roadmap checkpoint](ui-redesign-roadmap.md#m4-foreground-fps-attribution--2027-01-02).
