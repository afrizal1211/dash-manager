# Dash Manager UI redesign — M1 audit and implementation plan

Date: 2027-01-02. Baseline: main, commit 1f9142e.
Scope: repository and reference audit, baseline verification, architecture and implementation proposal. No production UI or backend code changed in M1.

## Architecture and preservation boundary

The app uses Flutter Material 3. DashController is a ChangeNotifier exposed through DashScope/DashView. Android MethodChannels provide daemon requests, installed applications, preferences, system colors, and overlay operations. Kotlin performs socket requests off the UI thread. The Rust daemon authenticates the installed application UID through SO_PEERCRED and remains the only kernel/vendor writer.

Preserve DaemonClient, AndroidDaemonTransport, daemon protocol/ownership/rollback, kernel validation, device guards, real frequency ladders, atomic profile persistence, and existing module installation. Add nullable protocol fields without replacing existing commands. Do not port the reference application's architecture or source.

Five destinations already exist in main.dart. IndexedStack preserves tab state; TickerMode gates visible-tab monitoring. ui.dart provides SurfaceCard, MetricTile, MetricGrid, StatusPill, ErrorBanner, OwnedBadge, and ScreenList. Extend these components before adding overlapping alternatives.

## Screen and feature map

| Screen | Existing functionality | Required change |
|---|---|---|
| Overview | Connection, owned controls, snapshots, tools, CPU clusters | Responsive live metric grid, compact clusters, hardware information hierarchy |
| Tuning | GPU profiles/ranges/governor, generated CPU policies, memory DVFS, thermal guard, FPSGO, power/system controls | Grouped capability-driven sections, draft changes, explicit Apply/Reset, local operation feedback |
| Monitor | CPU/GPU/RAM/battery/load charts and cluster readings | FPS headline and source, complete nullable telemetry, game context, recording/history entry |
| Per-App | Context, profiles, presets, app search, import/export, enable/apply/edit/delete | Search/sort/duplicate, app identity/icons, dedicated sectioned editor, persistent actions, previewed templates |
| Settings | System/Light/Dark, sampling explanation, embedded overlay editor, daemon status | AMOLED/Dark distinction, appearance controls, dedicated overlay route, gaming/history and permission groups |
| Touch | Panel modes and resampled 1000 Hz output | Retain operations and measured-versus-resampled labels; apply shared layout |
| Display Studio | Supported vendor display/audio controls | Retain capability checks; group compact rows |
| Resolution | Canvas/refresh controls and reset | Retain validation and confirmation; apply shared layout |
| ZRAM | Size/algorithm and compaction | Retain backend support and ownership; apply shared layout |
| System Colors | Wallpaper/seed/style/contrast | Keep system palette operations distinct from app theme preferences |
| Diagnostics | Read-only self-test, report copy, logs | Common loading/error/empty states and clear recovery actions |
| Daemon | Backend information, restart/self-test | Truthful access state and consistent operation feedback |
| Power/System sections | Charging, bypass, limits, memory and system tools | Preserve all controls while organizing under Tuning/Settings |

## Reference review

Reviewed the reference README's Application Interface and Overlay Styles, six interface/overlay images, provider definitions, SurfaceFlinger monitor, recording manager, and overlay callback implementation.

- Repository: https://github.com/rdevz-ph/FPS-Meter-Android
- README: https://github.com/rdevz-ph/FPS-Meter-Android/blob/main/README.md
- Provider model: app/src/main/java/com/rdevzph/fpsmeter/model/FpsProvider.kt
- Measurement: overlay/SurfaceFlingerFpsMonitor.kt and overlay/FpsOverlayService.kt
- Recording: recording/FpsRecordingManager.kt
- License inspected: MIT, copyright 2026 Romel Brosas. No code, branding, or assets were copied into this project. Any future reuse requires separate attribution/license review.

Useful patterns: compact source/permission controls, distinct games and history workflows, grouped sensor rows, bounded chart presentation, and recording controls available during gameplay. Dash retains its own restrained palette and navigation. Historical Dash device screenshots corroborate oversized context cards, raw package identities, and heavy floating navigation decoration; they are not current post-redesign QA evidence.

## Capability and measurement assessment

Already available: read-only CPU/GPU utilization/clocks, CPU/GPU/NPU/SoC/hottest temperatures, battery level/temperature/current/voltage/power, RAM/swap, load average, clusters and ZRAM. Missing readings are nullable. Accessibility already reports foreground applications to the daemon independently of Flutter.

FPSGO is the existing canonical FPS provider. Current headline selection takes the maximum FPS across all layers, which does not establish that it belongs to the foreground game. No graphics API detection, Choreographer, SurfaceFlinger, or Shizuku integration exists. Frame time is an estimate of 1000/FPS; sampled averages cannot claim per-frame latency or frame pacing. Empty FPSGO reports currently hide the distinction between unsupported access and an empty layer list.

Default, RTSS and Chart overlays already exist, with gauges, nullable chart gaps, metric selection, colors, intervals, history duration, anchors, drag, compact mode, and temporary hide. They need adaptive sizing, ordered metrics, appearance controls, shared theme tokens, source labels, and stronger lifecycle handling.

Absent: session recorder/store/history/detail/comparison, explicit game registry, automatic overlay activation, floating assistive bubble, metric ordering, provider status model, app icons, profile display metadata, density/reduced-motion preferences, distinct AMOLED/Dark themes, and dynamic app color.

Proposal: retain FPSGO first. Add source, availability/error, timestamp/sample age, and selected package/layer metadata. If foreground association cannot be proven, label the reading as the busiest FPSGO layer. Never substitute Choreographer callbacks for game rendering. Investigate optional SurfaceFlinger only behind an isolated provider interface after MT6991/ROM feasibility checks. Shizuku connection must reflect a real implementation, not a decorative status row.

## Risks and prerequisite fixes

| Risk | Evidence / project memory | Required gate |
|---|---|---|
| Invented governors/frequency endpoints when capabilities are empty | per_app_screen.dart; issue 0002 | Disable unsupported overrides; never offer synthetic values |
| Imported fields disappear on profile edit | Editor rebuild omits displayExpert/resolution/zram; issue 0005 | Round-trip unedited fields |
| Overlay can clip in landscape | Fixed 48/64dp bounds instead of measured size; issue 0003 | Measured window dimensions, cutout/inset bounds, rotation/expansion checks |
| Wrong game attribution | Maximum across all FPSGO layers; issue 0004 | Explicit source and verified matching or honest fallback label |
| Repeated telemetry overhead | Each CPU snapshot blocks for two reads 100 ms apart; issue 0006 | Coordinate consumers; measure cached/delta sampling before recording |
| Writes on every slider movement | FrequencyRangeField; issue 0008 | Draft values plus commit on release/Apply, actual OPP steps only |
| Overlay lifecycle edges | Visibility dispatch result ignored; disabled visibility action may leave service alive; addView failure unguarded | Permission revoke/start-stop/failure tests before release |
| Theme inconsistency | Flutter palette resolves by brightness; Kotlin colors are independent | One resolved appearance contract across app and overlay |
| Layout/accessibility | Fixed two-column grid/aspect ratio and small dock labels | Narrow/wide/text-scale tests and 48dp touch targets |

Profile save can apply immediately when its app is active. The editor must explain that behavior. App metadata and game selection should remain separate from the kernel profile schema; migrations must preserve package identity and existing imports. Game recognition must not equate every foreground package with a game.

## Shared UI specification proposal

Use the requested graphite palette with separate background, surface, elevated, border, primary, secondary, success, warning, error, and text roles. AMOLED uses a pure-black background; Dark uses #080A0D. Preserve old stored theme values through migration. Dynamic color uses supported Android palette data with a fixed-palette fallback. Accent, density, and reduced-motion preferences resolve centrally.

Spacing: 4/8/12/16/24dp. Control radius: 12dp; section radius: 16dp. Typography: page 24sp, section 16sp, body 14sp, metadata 12sp; metric numerals use tabular figures. Allow wrapping and system text scaling. Keep at least 48dp interaction targets despite compact visuals.

Extend MetricTile/MetricGrid for value/unit/secondary/source/availability and width/text-scale responsive layout. Extend SurfaceCard for compact sections and divider rows. Share capability-driven FrequencySlider/GovernorSelector behavior, expandable ProfileEditorSection, AppPicker states, nullable FpsChart, and permission/empty/error/loading states. Reuse existing OverlayPreview and custom charts where practical.

Retain five destinations and state preservation. Use inset-safe Material navigation, with a rail on suitable wide layouts. Remove decorative blur/gradients. Editor actions stay outside scrolling content and above keyboard/navigation insets. Overlay native views consume an explicit resolved appearance configuration.

## Proposed implementation sequence and verification

1. **M2 foundation:** resolve capability/data-loss prerequisites; implement tokens/themes/preferences, adaptive navigation, shared compact controls and explicit operation states. Verify theme migration, unsupported capabilities, accessibility scaling and preserved navigation state.
2. **M3 Overview/Tuning:** responsive telemetry cards, measured cluster indicators, grouped capability controls and draft Apply/Reset. Verify real OPP values and one intentional write per action.
3. **M4 Per-App:** dedicated editor, expandable sections, app picker/icons, profile search/sort/duplicate, metadata and capability-derived preset previews. Verify save/cancel/import/export, active-app behavior, round-trip preservation and failure rollback.
4. **M5 Monitor/overlay:** source-aware FPS dashboard, coordinated sampling, full available telemetry, dedicated FPS/Metrics/Style settings, ordered metrics, adaptive measured overlay, appearance and bubble controls. Bubble recording actions become active with the M6 recorder, never placeholders. Verify missing permission, service lifecycle, source labels and landscape bounds.
5. **M6 sessions:** explicit game selection, optional auto activation, isolated bounded recorder, batched persistence, source-stamped samples, summaries, history/detail/comparison/delete. Reuse one recorder through Monitor, notification and bubble. Verify process interruption, gaps, retention, storage errors, and aggregation.
6. **M7 polish:** finish all settings/secondary routes, permissions, animations/reduced motion, empty/error states and overlay theme consistency. Verify all routes, keyboard/insets and coherent themes.
7. **M8 release gate:** unit/widget/JVM/Rust regression tests, release builds, connected-device permission/lifecycle/game tests, portrait/landscape/cutout checks, screen captures, measured CPU/memory/battery overhead and final engineering report. Compilation alone does not satisfy acceptance.

Parallel implementation begins only after shared contracts are established. Root owns ui.dart/main.dart/controller and native contracts; separate owners may then edit Overview/Tuning, Per-App, and Monitor/history without conflicting shared-file changes. QA reviews each milestone.

## Fresh baseline

- cargo fmt --check: pass.
- cargo clippy --offline --all-targets -- -D warnings: pass.
- cargo test --offline --all: 119 passed.
- shellcheck -x module/*.sh tools/*.sh: pass.
- dart format --output=none --set-exit-if-changed lib test: 26 files, zero changes.
- flutter analyze --no-pub: no issues.
- flutter test --no-pub: 49 passed.
- Gradle :app:testDebugUnitTest --offline: pass (existing config/formatting coverage; not lifecycle proof).
- flutter build apk --release --no-pub: pass, 51.8 MB. Initial attempt selected the platform-tools directory as SDK and failed NDK licensing; selecting the existing complete SDK with ANDROID_HOME/ANDROID_SDK_ROOT resolved it without accepting new licenses (issue 0007 closed).

This baseline does not establish redesign visual acceptance, session functionality, provider feasibility, landscape correctness, or runtime overhead. Those remain explicit milestone gates. Existing untracked indexes, build output and handoff captures remain untouched.
