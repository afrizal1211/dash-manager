# Games, recording, and analytics

This user-requested feature takes priority over the remaining milestones.
The supplied FPS Meter screenshots guide the information hierarchy; Dash
Manager keeps its own components, themes, and five primary destinations.
Monitor links to Games and History. Details provide session analytics.

## Shared implementation contract

The existing authenticated daemon owns recording and private storage. Android
publishes focused-package metadata through the existing Accessibility service
and a two-second heartbeat while connected. Screen off/disconnection publishes
an empty package. Recording expires after eight seconds without a heartbeat.
No recording or overlay automation is enabled by default.

Daemon protocol (all responses use the existing `OK <JSON>` / `ERR <message>`):

- `GET gaming`: `{config, active, armed, error, sessions}`. Sessions are summaries
  without samples, newest first. `active` is null or a session summary.
- `GET gaming.session <id>`: a complete session including `samples`.
- `SET gaming.config <JSON>`: replace validated configuration atomically.
  Configuration: `{autoOverlay: false, autoRecordAll: false, games: {}}`.
  Each games entry maps a package to `{label, overlay: false, record: false}`.
  An entry explicitly identifies an app as a game. Maximum 512 entries.
- `ACTION gaming.foreground <JSON>`: `{package, label, game}`. Empty package
  means no foreground game. Response: `{overlay: <bool>}` requests automatic
  overlay visibility for this foreground package. Native code preserves
  overlays started manually. Recognized Android games qualify for
  `autoRecordAll`; explicit game entries qualify too.
- `ACTION gaming.arm <package>`: record the next foreground launch within
  30 seconds regardless of automatic preferences.
- `ACTION gaming.stop`: finish active recording and cancel arming. Suppress
  automatic re-recording of that package until it leaves foreground.
- `ACTION gaming.delete <id>`: delete one completed session.
- `ACTION gaming.clear [package]`: delete completed history for a game or all
  history. Active recording is preserved and the UI explains this.

Session fields: `id`, `package`, `label`, `startedMs` (Unix milliseconds),
`durationMs`, `reason` (`recording`, `left_game`, `stopped`, `disabled`,
`foreground_lost`, `interrupted`, or `sample_limit`), `source`
(`fpsgo_scheduler`), `sampleCount`, `fpsCount`, `avgFps`, `minFps`, `maxFps`.
Missing statistics are null. Session details also contain `samples`, each with
`tMs`, nullable `fps`, `cpuPercent`, `gpuPercent`, `ramPercent`, `cpuTempC`,
`gpuTempC`, `batteryTempC`, and `batteryPowerW` (driver-signed).

Sample every two seconds only during recording. FPSGO samples require a valid
numeric rate and a thread whose `/proc/<tid>/cmdline` matches the exact game
package or its colon-suffixed subprocess. Multiple disagreeing matching layers
are ambiguous and unavailable. Do not choose the maximum of unrelated layers.
No Choreographer or fabricated presentation FPS is substituted.

Keep up to 30 completed sessions and 3600 samples per session. Split at the
sample limit if automatic recording remains eligible. Checkpoint the active
session at most every 30 seconds, then persist atomically at session end.
Recover checkpoints as interrupted sessions on daemon restart. Corrupt files
and storage errors are explicit. Recording never writes tuning controls.

Android MethodChannel `dash_manager/gaming`:

- `apps`: launchable apps as `{package, label, game, system}`; reuse existing
  identity/icon lookup for visible rows.
- `launch`: `{package, record: <bool>}`. When record is true, arm through the
  daemon before launching. Return `true` after launching; report failures
  explicitly and cancel arming if launch fails.
- `status`: `{connected, overlayAllowed, overlayError}`.
- `refresh`: reevaluate foreground automation after config changes.
- `export`: `{name, json}`. Use the system Create Document picker; return a
  boolean for saved/cancelled and explicit errors on failure.

UI uses existing cards, semantic palette, adaptive metric grids, dialogs, and
app identities. Games includes search, All/User/Targets/Recording filters,
automatic overlay and all-games recording switches, per-game overlay/record
selection, and launch/launch-and-record actions. Show permission and daemon
errors. History includes search, grouped totals, delete/clear confirmations,
and export. Details include per-session selection, comparison, sampled FPS
statistics, coverage, temperatures, power, utilization, and charts.

All FPS analytics are scheduler sample statistics. Reciprocal `1000 / FPS`
values are labeled estimated frame intervals, never measured frame times.
The fifth percentile uses sampled FPS values, not a per-frame low statistic.
Missing readings remain gaps. GPU temperature must never reuse CPU temperature.

## Verification

Run bounded Rust tests/Clippy, Flutter tests/analyzer, Android unit tests, and
ARM64 builds sequentially. Verify two foreground games and Home, automation
off by default, stop suppression, no tuning/profile changes, persistence,
interruption, missing FPS attribution, retention, delete/clear/export behavior,
and narrow/theme layouts. Capture actual device Games, History, and Analytics.
Record limitations and remaining checks without claiming all milestones done.
