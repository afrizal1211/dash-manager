# Dash Manager — implementation milestones

The user-defined sequence below supersedes the milestone numbering in the
2027-01-02 audit. That audit remains a prerequisite and evidence record; it
does not mark the UI foundation or any implementation milestone complete.

## M1 — UI Foundation

Implement the design system, adaptive five-destination navigation, shared
components, theme handling, and consistent visual states. Preserve existing
theme preferences through migration. Define shared component contracts before
parallel screen implementation.

Gate: theme persistence, narrow/wide layouts, text scaling, navigation insets,
preserved tab state, and shared loading/error/empty/pending states pass checks.

## M2 — Overview & Tuning

Build the hardware dashboard and compact CPU/GPU controls on the shared
foundation. Generate controls from real capabilities and frequency ladders.
Stage edits and apply intentionally instead of writing on every slider move.

Gate: readings match daemon responses; unsupported controls are unavailable;
frequency choices remain valid; ownership, reset, and operation failures remain
visible. Preserve every existing hardware control.

## M3 — Per-App Redesign

Implement the application picker, dedicated profile editor, profile management,
capability-based preset previews, and import/export. Preserve untouched imported
profile fields and existing atomic daemon storage and rollback.

Gate: application selection, search, save/cancel, duplicate, profile persistence,
preset preview/application, and import/export round trips pass.

## M4 — FPS Monitoring Engine

Introduce explicit provider/source/availability metadata and coordinated
telemetry sampling. Preserve FPSGO as the existing device-specific source.
Implement Choreographer as application callback measurement, explicitly distinct
from game presentation FPS. Integrate SurfaceFlinger through the existing root
daemon where compositor data support it. Shizuku is outside the requested scope.
Do not silently substitute providers or fabricate graphics API detection.

Gate: provider availability and failures are explicit; source and sample age are
visible; foreground association is verified or labeled unavailable; estimates
remain labeled; parsing and provider state transitions pass tests. Record
device-dependent limitations rather than claiming unsupported coverage.

## M5 — Gaming Overlay

Extend Default, RTSS, and Chart styles with adaptive measured bounds, appearance
settings, ordered metrics, dedicated configuration, and a floating control
bubble. Reuse the existing service and theme contracts. Recording controls
become functional with the M6 recorder, never placeholder actions.

Gate: permission/start/stop/revocation paths, drag/rotation/cutout bounds,
configuration persistence, theme consistency, and missing-data behavior pass.

## M6 — Gaming Analytics

Implement explicit game management, optional automatic activation/recording,
bounded session collection, batched persistence, history, details, comparison,
and performance summaries. Preserve source/estimate metadata and missing samples.

Gate: recording lifecycle, foreground transitions, aggregation, interruption,
retention, clear-history, and storage failure tests pass without excessive writes.

## M7 — Integration & QA

Complete MT6991 device verification, battery/CPU/memory overhead measurements,
regression testing, appearance/access settings integration, and visual review of
all primary and secondary routes. Capture every redesigned screen.

Gate: full builds and regression tests pass; portrait/landscape, permissions,
keyboard/insets, themes, kernel controls, and recording work on device. Document
measured overhead, unresolved limitations, and evidence in the final report.

## Current status

The latest M5 checkpoint adds persistent metric ordering with drag handles,
move actions, and a reset that preserves metric visibility. It follows the
overlay text size, background opacity, and live Style preview checkpoint.
All three native styles retain their measurement source and
measured bounds. The preceding M4 integration covers root presentation FPS,
recordings, source-filtered history, analytics, and JSON export. Games owns the
persisted overlay/recording source; Monitor retains its independent selector.
Shizuku is outside the requested scope.

Current validation passes 195 Flutter tests, 21 Android JVM tests, Flutter
analysis, and an ARM64 release build. Live MT6991 checks cover appearance
persistence, resizing, dragging, rotation, collapse, expansion, and restoration.
The unchanged Rust backend passed 153 tests and Clippy at the preceding
[integration checkpoint](#m4-root-overlay-and-recording-integration--2027-01-02).
See the [metric ordering checkpoint](#m5-overlay-metric-ordering--2027-01-02) for current
evidence. Remaining M5 controls and M7 extended overhead/QA still require work;
reliable graphics API attribution remains unverified.

## Initial foundation checkpoint

Repository/reference audit and baseline checks are complete. M1 now includes
five persisted theme choices, Android dynamic accents with a fixed-palette
fallback, density and reduced-motion preferences, shared graphite surfaces,
adaptive metric cards, and five-destination Material navigation with a rail
on wide screens. Existing theme values remain compatible.

The local Flutter suite passes 58 tests, including startup preference races,
AMOLED/Dark separation, dynamic accent resolution, large-text metric layouts,
and navigation resizing with the selected tab preserved. Initial MT6991 device
checks cover installation, five tabs, theme selection, and portrait/landscape
navigation. Full cutout, keyboard, and large-text device checks remain pending;
these changes do not mark all
M1 acceptance gates or later milestones complete.

Builds use a 2 GB Gradle heap, two workers, and sequential project execution.
Local verification additionally uses low scheduling priority and a systemd
scope capped at 200% CPU and 5 GB memory. These limits reduce resource pressure;
they do not establish measured device runtime overhead.

See ui-redesign-m1-2027-01-02.md for the original audit, capability inventory,
existing defects, and baseline results.

## M1 verification on the connected device

The ARM64 release APK built successfully (18.3 MB). Gradle Android unit tests
passed, Flutter analysis reported no issues, and formatting required no changes.
The release APK was installed over the existing application without clearing
its data. The connected Xiaomi Dash reports MT6991, Android API 37, and
1280×2772 pixels with the user's existing density override of 452.

ADB root was available. Verification opened all five destinations, confirmed
the existing daemon connection and live telemetry, and exercised AMOLED and
Dynamic color selection. The previous Dark preference was restored afterward.
Rotation was temporarily locked for portrait captures, then returned to free.
No kernel tuning action was applied. No matching app crash appeared in the
last 100 lines of the crash buffer. This is a smoke check, not proof of all
permission/lifecycle paths or runtime overhead.

The device check also exposed an existing Monitor load-average presentation
defect: task counts were shown with the load value and a misleading threads
unit (issue 0012). The first M2 correction removes that unit and labels the
dimensionless one-minute load. Its targeted Monitor regression passes. This
follow-up is included in the subsequent ARM64 APK installed during M2 checks.
The screenshot montage in verification-2027-01-02/primary-screens.jpg shows
the current foundation, not completed redesign acceptance.

## M2 progress

CPU and GPU frequency controls now stage edits until Apply. Reset discards
the pending edit and leaves the daemon untouched. Profile editors retain
their existing local draft behavior. All 59 Flutter tests pass, including
an integration assertion that dragging the GPU range sends no kernel write
before Apply. Flutter analysis reports no issues. Remaining M2 work includes
dashboard restructuring, capability handling, and the rest of the tuning UI.

The M2 ARM64 APK also builds successfully (18.3 MB) and installs on the
connected MT6991 device. Dragging the GPU minimum from 338 MHz to 624 MHz
enables Apply and Reset; tapping Reset restores 338 MHz and disables both
actions. This device check does not press Apply or change a kernel bound.
Rotation is returned to free afterward.

### Overview telemetry verification — 2027-01-02

Overview now displays eight live hardware metrics and moves detected CPU clusters above device tools. Missing readings remain unavailable. Telemetry requests share pending work, clear failed snapshots, and stop reading on hidden or background routes.

Validation: 62 Flutter tests pass; Flutter analysis passes; ARM64 release builds in 20.6 seconds under a 5 GiB memory limit and 200% CPU quota. The APK installs successfully on the connected MT6991 device. UI hierarchy confirms live CPU/GPU/RAM/battery/thermal/load readings and detected CPU clusters. Broader visual, landscape, and battery-overhead verification remains part of M7.

### Per-App preservation regression — 2027-01-02

The existing profile editor now retains display calibration, resolution, ZRAM, and stored CPU policies that are absent from detected hardware. Previously, saving an existing profile silently removed these settings. The regression test reproduces the loss before the fix and verifies the serialized save payload after the fix. All 62 Flutter tests and static analysis pass. The dedicated editor redesign remains pending.

### Dedicated Per-App editor — 2027-01-02

Profile editing now opens a dedicated adaptive page with a 760 logical pixel content limit, expandable General/GPU/detected CPU/Advanced sections, a clear-app action, and persistent SafeArea save/preset/cancel controls. Existing profile and preset persistence remains unchanged. The shared section subtitle wraps on narrow screens.

Validation: all 63 Flutter tests and static analysis pass. A 320 logical pixel regression verifies expansion, clearing selection, visible save actions, and cancellation without profile writes. ARM64 release builds in 21.5 seconds with the existing resource limits and installs on MT6991. Device inspection confirms the portrait editor, collapsed GPU section, and visible landscape actions; rotation was restored to free. No profile was saved during device inspection.

![Dedicated profile editor](verification-2027-01-02/profile-editor.jpg)

Remaining M3 work includes capability-safe choices, richer application identity, profile search/sort/duplicate, and preset previews.

### Governor and scheduler capabilities — 2027-01-02

Per-App GPU/CPU governor and UFS scheduler controls now use only choices published by the daemon. Missing choices disable new overrides and show an unavailable explanation. Existing unsupported values remain visible for correction or removal; both profile and preset saves reject those overrides. Validation errors stay beside the persistent actions. Stored CPU policies absent from detected hardware remain preserved.

Validation: all 67 Flutter tests pass, including unavailable-choice controls, rejection before writes, and successful saving after removing each unsupported override. Static analysis and formatting pass. The ARM64 release builds in 19.4 seconds under a 5 GiB memory limit, 4 GiB memory pressure threshold, and 200% CPU quota. Installation on MT6991 succeeds. The live CPU policy0 menu matches all five kernel-published governors: sugov_ext, conservative, powersave, performance, and schedutil. The editor was canceled without saving; rotation remains free.

This completes issue 0002 for governor/scheduler choices. Frequency fallback handling, other capability-dependent controls, richer application identity, profile search/sort/duplicate, and preset previews remain pending. Full M3 and M7 acceptance are not complete.

### Automatic Per-App activation clarity — 2027-01-02

The profile editor now uses **Save Profile**. The optional manual action is named **Apply now**. The context card and enable switch explain that enabled profiles activate when their app opens, provided Accessibility and the daemon are available. Detected packages are displayed separately from the daemon's active profile.

The native Accessibility service remains responsible for automatic activation. Flutter now refreshes state after the native event rather than sending a second foreground command. Native events are published after the daemon replies. This removes duplicate profile application while Dash Manager is open.

Validation: all 68 Flutter tests pass and static analysis is clean. Regression checks cover saving without an explicit foreground command, optional manual application, and a native event refreshing detected context without issuing another action. On the connected MT6991 device, Dash Manager Accessibility is disabled; end-to-end automatic game activation therefore remains unverified. No Accessibility setting or hardware profile was changed during this check.

The ARM64 release builds in 44.3 seconds under the existing 5 GiB memory and 200% CPU limits, installs successfully, and shows the automatic-activation explanation and Save Profile action on MT6991. The editor was canceled without saving.

### Per-App Accessibility status — 2027-01-02

The Per-App context now reads Android Accessibility access and distinguishes disabled access, an enabled service awaiting connection, a connected service, and unavailable status. Its expandable access row opens Android Accessibility settings and provides a manual status check. Returning to Dash Manager refreshes the status automatically. These controls do not change permissions or apply a profile.

Validation: all 70 Flutter tests and static analysis pass. Regression coverage checks disabled, waiting, and connected states, refresh after resume, and a platform failure when opening settings. Existing profile tests scroll controls into view before tapping. The ARM64 release builds in 39.7 seconds under the existing 5 GiB memory limit and 200% CPU quota and installs successfully on MT6991.

Accessibility is now enabled on the connected device. Device inspection confirms the waiting state during service reconnection, the connected state after checking status, the Android settings shortcut, and the connected state after returning to the app. The enabled-service setting was unchanged during verification. No profile was manually applied or saved. End-to-end automatic game profile activation and full M3/M7 acceptance remain unverified.

### M3 profile management — 2027-01-02

Profiles now support case-insensitive package search, package A–Z ordering, and enabled-first ordering with a package-name tie-breaker. Search and sorting survive tab changes and daemon refreshes. Empty search results are distinguished from an empty profile store. Actions wrap onto another row when width is limited.

Duplicate opens the existing editor with copied settings and an empty target package. The draft identifies its source and supports installed-app selection. Cancel performs no profile write. New and duplicate drafts reject an existing target package before sending a write, so the original profile must be changed through Edit. Existing editor capability validation remains in force.

Validation: all 72 Flutter tests pass and static analysis is clean. New regressions verify sorting, search normalization, empty results, filter persistence, 320 logical pixel layout, duplicate cancellation, target validation, picker selection, and serialized preservation of CPU policies, display calibration, resolution, ZRAM, enabled state, and other configured fields. The final targeted search test passes without hit-test warnings. ARM64 release builds in 22.2 seconds with the existing 5 GiB memory limit and 200% CPU quota and installs on MT6991.

Live device checks confirm search reduces two stored profiles to one, clearing restores both, sorting preserves the filter, and Duplicate opens an empty-target draft whose cancellation preserves the filter. No profile was saved or manually applied during device verification. No matching app crash appeared in the inspected crash-buffer tail.

![Profile search and management on MT6991](verification-2027-01-02/profile-management.jpg)

At this checkpoint, rich application identity, capability-based preset previews,
frequency fallback handling, and import/export round-trip verification remained
pending. The frequency and import/export updates below supersede those two items.

### M3 frequency validation and import/export — 2027-01-02

CPU/GPU range controls now use only positive operating points published by the
kernel. Missing or invalid frequency tables show an unavailable state, with no
fallback sliders or Apply action. A stored override can still be disabled.
Unsupported or inverted stored ranges must be corrected or disabled before
saving a profile or preset. Other stored profile fields remain preserved.
The shared range component applies the same missing-table behavior in Tuning.

Import now normalizes JSON and base64 in the controller and sends one encoded
protocol line. This fixes multiline JSON exports being split by the socket
protocol and base64 input being encoded twice. JSON, bare base64, prefixed
base64, and wrapped base64 round trips preserve profile and preset fields.
Malformed documents fail locally; the daemon retains responsibility for full
profile validation and atomic storage. Import explains that matching names are
replaced.

Verification: 82 Flutter tests pass without warnings; static analysis is clean.
The existing Rust import test passes, including rejection before storage, JSON
and base64 persistence, and invalid input. The ARM64 release build succeeds in
20.0 seconds under a 5 GB memory limit and 200% CPU quota.

The APK was installed on the connected MT6991 device. Inspection confirms
24 GPU steps, 22 CPU policy0 steps, the stored 339–1800 MHz CPU range, and usable
import/export dialogs. Editor and import checks were canceled; the stored
profile file hash remained unchanged. No app crash appeared in the inspected
crash buffer. Device evidence: [frequency editor](verification-2027-01-02/profile-frequency.jpg)
and [import dialog](verification-2027-01-02/profile-import.jpg).

M3 remains in progress: richer application identity, capability-based preset
previews, other capability-dependent controls, and device verification of an
actual import and automatic game activation remain pending. The import round
trips above use Flutter transport mocks and the separate Rust storage test;
they do not establish end-to-end device import behavior. M4–M7 gates remain
unchanged.

### M3 application identity and picker states — 2027-01-02

Profile cards, foreground context, the editor, and installed-app search now
resolve application labels and icons through the existing Android apps channel.
Package names remain visible on profile cards and in search results. Missing
packages or platform access failures retain a package-name/generic-icon fallback.
Identity requests are retained across widget rebuilds and discard stale results
when the package changes. Icons are rendered at 96 pixels and requested per
visible package; installed-app enumeration and icon work run on one background
worker instead of the Android UI thread.

The picker disables repeated opening while loading and distinguishes empty
application lists, unmatched searches, and platform errors. A failed load can
be retried. Selecting an app updates the local editor draft; Cancel leaves
stored profiles untouched.

Verification: all 88 Flutter tests pass. The final picker retry change also
passes its targeted regression. Coverage includes label/icon resolution,
retained requests, package changes, stale replies, missing/denied/platform
fallbacks, loading, retry, empty results, name search, selection, and cancel
without profile or foreground writes. Static analysis and formatting pass.
The ARM64 release builds in 43.9 seconds under the existing 5 GB memory limit
and 200% CPU quota and installs on MT6991.

Device inspection confirms names and icons for both saved games, foreground
Dash Manager identity, editor identity, and searching Wuthering Waves by name.
Selecting the result fills the draft package; canceling preserves the stored
profile file hash. No matching app crash appears in the inspected crash-buffer
tail. Evidence: [profile identities](verification-2027-01-02/profile-identities.jpg)
and [application picker](verification-2027-01-02/app-picker.jpg).

This supersedes the richer-application-identity item above. M3 remains in
progress: capability-based preset previews, other capability-dependent controls,
and actual device import and automatic game activation verification remain
pending. This check does not establish battery overhead or complete M7.

### M3 frequency preset previews and Memory DVFS preservation — 2027-01-02

The editor now offers Balanced, Performance, Battery Friendly, and Custom
frequency starting points. Preview lists the current and proposed CPU/GPU
ranges before the user chooses Use in draft. Performance uses the full published
range. Balanced caps at the highest published step at or below 75% of maximum;
Battery Friendly uses 50%. When no step is below the cap, the lowest published
step is used. Minimums use the lowest published step. These are explicit
configuration heuristics, not measured performance or battery guarantees.

Missing frequency tables are skipped and their existing overrides retained.
If every table is missing, staging is disabled. CPU policy identifiers come
from the daemon. Governors, unknown stored policies, enabled state, and other
settings remain unchanged. A generated GPU range replaces a GPU profile
override, and preview identifies that removal. Custom keeps the current draft.
Use in draft sends no write; saving follows the existing profile storage and
foreground activation rules. Cancel leaves the stored profile untouched.

Saved global presets now open a separate preview with the control summary and
expandable complete saved document. Apply globally is an explicit second action.
A changed preset must be previewed again before applying; the daemon retains
operation validation and rollback responsibilities.

This work also fixes a pre-existing Memory DVFS editor defect: stored hertz
were treated as MHz and multiplied by one million during save. A regression
reproduced the corrupted payload before the fix. Draft values now remain in
hertz and use the shared frequency-step control. Missing tables disable new
overrides; unsupported saved ranges must be corrected or disabled before saving.

Verification: 95 Flutter tests pass without warnings, including all three
templates, arbitrary CPU policy identifiers, cancellation without writes,
preservation of existing profile fields, missing tables, exact Memory DVFS
round trips, and changed global-preset previews. Four final targeted preset
tests, static analysis, formatting, and diff checks pass. The ARM64 release
build succeeds in 25.6 seconds under a 5 GB memory limit and 200% CPU quota.

The APK installs on MT6991. Balanced preview shows GPU 338–1196 MHz, CPU policy0
339–1800 MHz, policy4 622–2400 MHz, and policy7 798–2700 MHz from the published
tables. Use in draft updates the editor to GPU 338–1196 MHz. Cancel then leaves
the stored profile file hash unchanged. No matching app crash appears in the
inspected crash-buffer tail. Global preset application and profile saving in
this increment are tested through mocked transport, not device hardware writes.

![Balanced frequency preview on MT6991](verification-2027-01-02/preset-preview.jpg)

M3 remains in progress. Other capability-dependent controls and actual device
import and automatic game activation still require verification. M4–M7 remain
subject to their existing gates.

### M3 device-published touch and refresh overrides — 2027-01-02

Automatic activation fix (issue 0027): Xiaomi Game Booster emits window-state
events under `com.miui.securitycenter` while the game remains focused. Forwarding
the event package released the game's CPU overrides. Detection now resolves
the focused application window and reads only its package, without reading text
or traversing child nodes. Interactive-window access and window-change events
also detect returning to Home; an Activity-class filter alone missed that case.
The release APK was installed on the rooted MT6991 device. Honor of Kings and
Wuthering Waves both activated their saved profiles automatically and kept them
active through the delayed assistant events. Returning Home cleared the active
profile and restored the previous ownership table. Saved profiles remained
unchanged. `tools/verify-per-app-device.py --serial <serial> --package <package>`
repeats this check without sending a manual activation command. This verifies
these launch/Home paths, not all multi-window or gaming scenarios.
The release build passed in 11.2 seconds with a 5 GiB memory limit and 200% CPU
quota. All six native Android unit tests passed via `:app:testDebugUnitTest`;
the project does not expose a `:app:testReleaseUnitTest` task.

Device import smoke verification: the installed MT6991 APK accepted the base64
document `eyJwcm9maWxlcyI6e30sInByZXNldHMiOnt9fQ==` through the Import profiles
dialog. This decodes to empty profiles and presets objects. The dialog closed,
both existing game profiles remained visible, and the profile file SHA-256
remained `819fc8938448f5ff5e41f75c99ea1b798dc7450d49291a48585474fa0a47b9e6`.
This confirms the UI-to-daemon import path without replacing user entries.
Adding or replacing actual entries on device remains unverified; mocked
round-trip tests cover those operations. Automatic game activation is pending.
This check used the previously installed APK; no new build was required.

Follow-up verification fixes import-dialog overflow on a 320 × 640 logical-pixel
screen with a 280-pixel keyboard inset. The regression reproduced a 196-pixel
bottom overflow. Native dialog scrolling now keeps Cancel available. All 101
Flutter tests and static analysis pass. This follow-up is widget-tested; actual
device import and automatic game activation remain pending.

Per-App touch rates now come from the daemon and require supported touch
hardware. Refresh rates use the panel's published modes without invented
fallbacks. Both lists discard nonpositive and duplicate entries. New overrides
are disabled when choices are unavailable. Existing unsupported values remain
visible for correction or removal, and both Save Profile and Save as preset
reject them before sending a write. Valid saved rates remain unchanged.
New touch overrides start at the lowest published rate; refresh overrides start
at the highest. These defaults affect only an explicitly enabled draft override.

A regression reproduced acceptance of an unsupported 144 Hz profile before the
fix. All 100 Flutter tests now pass without warnings, including arbitrary
published rates, exact saved-rate round trips, invalid-rate rejection, missing
tables, unsupported touch hardware, and removal of unsupported overrides.
Static analysis, formatting, and diff checks pass. The ARM64 release build
succeeds in 23.2 seconds under a 5 GB memory limit and 200% CPU quota.

The APK installs on MT6991. Device verification shows touch choices of 120 Hz,
240 Hz, and 1000 Hz Output, plus panel refresh modes of 30, 60, 90, and 120 Hz.
Enabling both draft overrides selects 120 Hz touch and 120 Hz refresh. Cancel
discards the draft; the stored profile file hash remains unchanged. No profile
save or hardware tuning write was performed during this device check.

![Device-published profile rates on MT6991](verification-2027-01-02/profile-device-rates.jpg)

### M3 CPU hotplug capability validation — 2027-01-02

Per-App CPU hotplug now requires the complete seven-boolean `GET cpu` bitmap
that the existing daemon maps to cpu1–cpu7. Missing, truncated, or malformed
reports disable new overrides. New drafts start with the currently online
cores instead of assuming every core is online. Stored selections remain
visible for correction or removal. Both profile and preset saves reject empty,
duplicate, unpublished, or policy-disabling selections before any write. The
existing per-policy safety constraints and kernel communication are unchanged.

Eight new widget regressions fail before the fix and pass afterward. All 109
Flutter tests pass; static analysis and diff checks pass. The ARM64 release
build succeeds in 20.9 seconds under a 5 GiB memory limit, 4 GiB memory pressure
threshold, and 200% CPU quota, then installs on the connected MT6991 device.
The editor shows all seven reported online cores and protects cpu7. Enabling
the draft override and canceling leaves all online states and the saved profile
SHA-256 unchanged. This device check does not perform a CPU hotplug write.

![Per-App CPU hotplug draft on MT6991](verification-2027-01-02/profile-cpu-hotplug.jpg)

M3 remains in progress: other advanced capability-dependent controls and device
import/export of nonempty entries still need verification. Automatic activation
and Home restoration were verified for both saved games in the issue 0027
checkpoint above. Broader device and battery-overhead checks remain part of M7.

### M3 charging capability validation — 2027-01-02

Per-App fast-charge limits, charge limits, and bypass charging now require their
respective daemon support flags. Missing or false flags disable new overrides;
existing overrides remain removable. Unsupported saved tiers, percentages, or
bypass thresholds block both Save Profile and Save as preset before any write.
Valid custom charge limits, such as 55%, remain visible and retain their exact
value. The daemon accepts Off or integer charge limits from 50% through 100%.

Nine new widget regressions fail before the fix and pass afterward. All 118
Flutter tests pass; static analysis and diff checks pass. The ARM64 release
build succeeds in 21.1 seconds under a 5 GiB memory limit, 4 GiB memory pressure
threshold, and 200% CPU quota, then installs on the connected MT6991 device.

The device reports support for fast-charge and charge limits, but no bypass
support. The editor matches those capabilities. Enabling the two supported
draft overrides selects 90% fast-charge and an 80% charge limit. Bypass stays
disabled with an explanation. Cancel leaves the profile file SHA-256 unchanged
at `819fc8938448f5ff5e41f75c99ea1b798dc7450d49291a48585474fa0a47b9e6`;
the daemon still reports the original charging profile and charge limit. No
profile save or charging-control write was performed during this device check.

![Per-App charging capabilities on MT6991](verification-2027-01-02/profile-charging-capabilities.jpg)

M3 remains in progress: other advanced capability-dependent controls and device
import/export of nonempty entries still need verification.

### M3 display override controls — 2027-01-02

Per-App display colour and white balance now use recognized modes published by
the daemon instead of offering every hardcoded mode. Missing display service
support or missing mode tables disable new overrides. Saved unsupported modes
remain visible for correction or removal. Both profile and preset saves reject
unsupported display overrides before sending a write. New drafts prefer
Original PRO and Neutral when published, otherwise the first available mode.
ROM modes and valid saved choices retain their exact values.

Sunlight readability, Silky rendering, Video enhancement, and Dolby Vision now
provide separate On/Off choices beneath their override switches. Previously,
the switches only included or removed an override and could not change its
boolean value. All four controls require the daemon's display service
capability. Existing unsupported overrides can still be removed. The current
daemon reports service availability, not separate support flags for each
enhancement; vendor operation failures continue through existing error handling.

Seventeen new regressions fail against the previous editor. All 19 display
checks pass after the fix, including four 320 × 640 logical-pixel checks,
published-mode restrictions, missing support, exact mode/boolean round trips,
and profile/preset rejection before writes. All 137 Flutter tests pass without
warnings; static analysis, formatting, and diff checks pass.

The ARM64 release build succeeds in 22.5 seconds under a 5 GiB memory limit,
4 GiB memory pressure threshold, and 200% CPU quota, then installs on MT6991.
Device verification confirms the published colour and white-balance choices,
Original PRO and Neutral draft defaults, and separate On/Off choices for all
four enhancements. Selecting Sunlight On affects only the draft. Cancel leaves
daemon ownership and applied controls unchanged, and the profile file retains
SHA-256 `819fc8938448f5ff5e41f75c99ea1b798dc7450d49291a48585474fa0a47b9e6`.
No display operation was applied during this check.

![Per-App display overrides on MT6991](verification-2027-01-02/profile-display-overrides.jpg)

M3 remains in progress: remaining advanced controls and device import/export
of nonempty entries still need verification.

### Priority addition: Games, recording, and analytics — 2027-01-02

The requested Games, automatic recording, Performance History Logs, and Game
Performance Analytics are implemented before resuming the remaining milestones.
Monitor opens a dedicated Gaming route with Games and History tabs. Games uses
installed application metadata, independent recording and overlay preferences,
search and filters, normal launch, and one-off recording. History groups games,
loads complete sessions, charts sampled telemetry, compares sessions, exports
JSON through Android's document picker, and confirms deletion.

The authenticated daemon owns recording, two-second sampling, bounded storage,
30-second checkpoints, and interrupted-session recovery. Recordings use FPSGO
layers matched to the exact game process or its colon-suffixed subprocesses.
Unavailable or conflicting samples remain unavailable. Frame intervals are
explicit estimates, and these statistics do not claim presentation FPS.

All 155 Flutter, 136 Rust, and 13 Android unit tests pass. Flutter analysis,
Clippy with warnings denied, formatting, ARM64 daemon, and release APK builds
pass. Heavy builds use sequential execution, 4 GiB memory and 200% CPU limits.
Live MT6991 checks cover automatic and manual recording, foreground exit, Stop
suppression, screen-off completion, automatic overlays, manual overlay ownership,
Accessibility disconnection, restart persistence, and checkpoint recovery.
The exported four-session JSON matches all 26 selected samples. Final tuning
settings and profile file hash match the baseline; automation and overlay are
off, and the original Accessibility configuration is restored.

The [verification report](gaming-verification-2027-01-02.md) contains device
screenshots, the repeatable lifecycle check, and remaining QA limits. Broader
battery and gameplay testing remains open. The pre-existing live overlay FPS
attribution issue is not fixed by the stricter recording provider. M3's remaining
advanced controls and nonempty device import/export verification remain pending.

### GPU clock telemetry correction — 2027-01-02

Overview and Live Monitor shared a stale GPU clock source:
`/sys/class/devfreq/48000000.mali/cur_freq`. During a game launch, that
node reported 910 MHz while GED selected a physical operating point of
1352 MHz. It also reported 26 MHz while GED selected 338 MHz.

The shared daemon `gpuHz` field now reads the starred physical operating
point in `/sys/kernel/ged/hal/opp_logs` and converts MHz to Hz. Overview,
Live Monitor, and overlay consumers keep the existing field and units.
Missing, unsupported, ambiguous, or malformed tables produce unavailable
telemetry rather than falling back to stale devfreq values.

The source was checked against Xiaomi's Dash kernel implementation of
[`opp_logs_show`](https://github.com/MiCode/MTK_kernel_device_modules/blob/dash-w-oss/drivers/gpu/mediatek/ged/src/ged_hal.c).
The table marks the current physical OPP; GED's `current_freqency` can
instead report a virtual DCS-scaled frequency. The reported physical OPP
is the last selected operating point, not a measurement of a powered-off clock.
Reading the table does not reset its residency counters.

Two parser tests cover real table formatting, unit conversion, missing
support, malformed rows, duplicate markers, and overflow. All 121 Rust
tests and Clippy with warnings denied pass. The ARM64 release build passes
with 16 KiB LOAD alignment under a 4 GiB memory limit, 3 GiB memory pressure
threshold, and 200% CPU quota.

The new daemon is active on the rooted MT6991 device, with the previous
binary retained for rollback. Thirty samples across Overview, game launch,
and Home report 338 and 936 MHz; all 29 intervals with unchanged GED endpoints
match the daemon reading. Generic devfreq disagrees in all 30 samples.
The profile file SHA-256 remains
`819fc8938448f5ff5e41f75c99ea1b798dc7450d49291a48585474fa0a47b9e6`,
and returning Home leaves no active profile or owned controls.

![Overview GPU clock on MT6991](verification-2027-01-02/gpu-overview.jpg)
![Live Monitor GPU clock on MT6991](verification-2027-01-02/gpu-monitor.jpg)

### M3 FPSGO override availability — 2027-01-02

The Per-App editor previously exposed FPSGO regardless of whether its switch
was readable, and new drafts always selected On. The editor now requires a
published live state of 0 or 1. New drafts start from that live state. Missing
or invalid states disable new overrides and On/Off choices; an existing
unavailable override can still be removed. Profile and preset saves reject
unavailable FPSGO overrides before sending a write. The description identifies
FPSGO as a frame scheduling control, separate from FPS measurement.

Eight focused checks cover missing, null, and invalid states, removing both
saved boolean values, rejection before profile/preset writes, and live-state
defaults with exact boolean saves at 320 × 640 logical pixels. All 145 Flutter
tests pass without warnings. Static analysis, formatting, and diff checks pass.
The ARM64 release APK builds in 21.2 seconds under a 5 GiB memory limit,
4 GiB memory pressure threshold, and 200% CPU quota.

The APK is installed on MT6991. The device publishes FPSGO enabled, and a new
draft selects On when its override is enabled. Selecting Off changes only
the draft; the kernel switch remains enabled. Cancel preserves every reported
daemon setting and the profile file SHA-256
`819fc8938448f5ff5e41f75c99ea1b798dc7450d49291a48585474fa0a47b9e6`.
Unavailable-switch behavior is covered by widget tests without altering kernel
node availability on the device.

![Per-App FPSGO draft on MT6991](verification-2027-01-02/profile-fpsgo.jpg)

M3 remains in progress: remaining advanced controls and device import/export
of nonempty entries still need verification.

### M3 brightness, swappiness, and nonempty import/export — 2027-01-02

Brightness and Swappiness overrides now require valid integer live state from
the daemon: brightness 1–255 and swappiness 0–200, matching the existing write
contract. New drafts use the current values. Missing, null, fractional, or
out-of-range reports disable new overrides. Existing unsupported overrides can
still be removed. Both profile and preset saves reject unavailable or invalid
values before sending a write. Invalid saved values remain visible with an
explanation; the slider no longer silently clamps its thumb to a different
value. The daemon, kernel interfaces, and existing profile format are unchanged.

Twenty new regressions cover unavailable reports, invalid saved values, removal,
save rejection, exact boundary values, and 320 × 640 logical-pixel layouts. The
missing-brightness regression failed against the previous editor. All 175
Flutter tests pass. Static analysis, formatting, and diff checks pass. The
ARM64 release APK builds in 88.9 seconds with a 4 GiB memory limit, 3 GiB memory
pressure threshold, 200% CPU quota, nice 15, and idle I/O priority. Builds and
tests run sequentially. The idle Gradle daemon was stopped afterward.

The APK installs on MT6991. Enabling the two draft overrides displays the actual
daemon values: brightness 20/255 and swappiness 100. Moving the brightness
slider changes only the draft to 82/255; daemon settings remain unchanged.
Cancel preserves all settings, gaming preferences, rotation, and the profile
file SHA-256
`819fc8938448f5ff5e41f75c99ea1b798dc7450d49291a48585474fa0a47b9e6`.
Unavailable-node behavior is widget-tested without modifying kernel nodes.

The previously pending nonempty device import/export check is now verified.
The Per-App Import dialog imports one disabled QA profile and one unused QA
preset. The complete JSON displayed by Export matches the daemon document,
including both original game profiles. Imported fields retain their values;
the daemon normalizes absent optional fields to null or an empty CPU map.
Only the two uniquely named QA entries are removed after verification. The
original complete configuration, file hash, and tuning settings are restored
exactly. No profile or preset is applied during this check.

![Per-App live brightness and swappiness draft](verification-2027-01-02/profile-memory-values.jpg)

This closes the nonempty device import/export verification item. Full milestone
sign-off still requires the remaining acceptance review; broader runtime,
permission, and battery checks remain in M7.

### M3 acceptance review — 2027-01-02

The installed MT6991 release passes the remaining profile-management device
checks. Searching installed applications for `sgame` resolves Honor of Kings;
selection fills `com.levelinfinite.sgameGlobal`. Saving a new draft for that
existing package displays the duplicate warning and preserves both profiles.
Cancel returns to the profile list without a write.

Duplicate copies Wuthering Waves into a new draft. The QA target
`com.dashmanager.qa.m3duplicate` is disabled before saving. Save as preset creates
`qa-m3-duplicate-20270102`; Save Profile creates the separate profile. Both saved
documents exactly match the source profile except for `enabled: false`. Both
survive an application force-stop and relaunch. The saved preset opens its
control preview, and Cancel changes neither hardware settings nor stored fields.
Only these two QA entries are removed afterward. The complete original profile
document, all reported hardware settings, gaming configuration, and profile file
SHA-256 are restored exactly:
`819fc8938448f5ff5e41f75c99ea1b798dc7450d49291a48585474fa0a47b9e6`.

On this HyperOS device, force-stop also clears the enabled Accessibility service.
The application reports that access is off. The previously enabled Dash Manager
service is restored, and the interface reports Detection service connected after
resume. This platform behavior must be considered in later lifecycle checks.

M3 gate coverage now includes application selection, profile search/sort,
save/cancel, duplicate protection, stored-field preservation, persistence,
frequency-template preview/staging, and nonempty import/export on the device.
Global preset application remains covered by transport and daemon tests; this
checkpoint does not apply a global preset to the device. Existing regression
evidence is the 175-test Flutter suite from the preceding implementation; no
application code changes or rebuild are required for these live checks.
Continue with M4 provider correctness. Cross-screen visual, permission, overhead,
and long-running device acceptance remain in M7.

### M4 foreground FPS attribution — 2027-01-02

The live meter and all three overlay styles now consume an explicitly attributed
FPSGO scheduler measurement. Previously, the highest diagnostic layer could be
presented as foreground FPS, including an unrelated SystemUI layer. The daemon
reuses the existing foreground heartbeat, which expires after eight seconds,
and matches each rendering thread's `/proc/<tid>/cmdline` to the exact package
or its colon-suffixed subprocess. Missing identity and conflicting matching
rates remain unavailable. Zero FPS remains a valid scheduler reading.

`GET fps` preserves existing diagnostic fields and adds `measurement` with
`source`, `status`, `package`, `fps`, `readAtUnixMs`, and
`frameTimestampAvailable`. The source is `fpsgo_scheduler`. The timestamp records
the daemon read, not individual frame presentation. Disabled or unreadable
FPSGO, an expired detector heartbeat, no matching thread, and ambiguous matching
layers have distinct states. Neither clients nor daemon fall back to the fastest
unrelated layer.

The meter displays source, package, read age, and unavailable reasons. Empty or
failed responses clear old diagnostics. FPS requests coalesce; disposed
controllers ignore late replies; hidden tabs and background application states
skip meter polling. Clients reject unavailable, invalid, future-dated, and
older-than-eight-second readings. Overlay history resets when the detected
package changes, and unavailable readings do not display an old average.

Device verification on rooted MT6991 covers:

- Honor of Kings rates of 26, 77, 117, and 120 FPS matched unchanged kernel
  readings immediately before and after each daemon request. A transition with
  conflicting game layers returned `ambiguous_layers` and no FPS.
- Removing Dash Manager's Accessibility access temporarily and waiting ten
  seconds returned `foreground_unavailable`, null package, and null FPS despite
  SystemUI still reporting 120 FPS. The original access configuration was restored.
- Default, RTSS, and Chart displayed the attributed game rate and an explicit
  FPSGO label in landscape. The meter separately showed Dash Manager at 42 FPS
  while its diagnostic SystemUI layer reported 120 FPS.
- Original hardware settings, complete profile document and file SHA-256, all
  five historical sessions, gaming preferences, overlay preferences, rotation,
  and Accessibility configuration match the saved baseline afterward. Overlay
  is off, recording is inactive, and no kernel controls remain owned.

![Foreground rate differs from unrelated SystemUI diagnostics](verification-2027-01-02/fps-source-attribution.jpg)

Regression checks pass: 138 Rust tests, 178 Flutter tests, and 14 Android JVM
tests; Flutter analysis and Clippy with warnings denied are clean. The new
320 × 640 meter check exposed a frequency-label overflow in Tuning. Wrapping
the exact minimum/maximum labels fixes that overflow without changing frequency
steps or apply behavior. The ARM64 daemon and release APK build and are installed
on the device. Builds run sequentially with a 4 GiB memory cap, 3 GiB memory
pressure threshold, 200% CPU quota, nice 15, and idle I/O priority. The idle
Gradle daemon is stopped afterward.

This closes the fastest-layer attribution defect and the stale meter-response
defect. M4 remains in progress: coordinated telemetry sampling, Choreographer
application callback measurement, SurfaceFlinger/Shizuku feasibility, and
graphics API availability still require work. This checkpoint does not claim
game presentation timing or complete M5 bounds and permission acceptance.

### M4 shared hardware sampling — 2027-01-02

Hardware monitoring, the overlay, and session recording now reuse one demand-driven
daemon snapshot for one second. The existing `GET metrics` fields remain
compatible. Additive `readAtUnixMs` and `cpuIntervalMs` describe the shared read
and CPU measurement interval. The sampler has no background worker and performs
no reads without a consumer.

CPU utilization uses successive `/proc/stat` counters instead of sleeping
100 ms inside each snapshot. The first read, unreadable counters, reset or
inconsistent counters, and intervals longer than five seconds return null CPU
utilization and null interval metadata. A new valid interval restores CPU
utilization. The cache serializes concurrent consumers so they share a read.
`GET metrics` bypasses the control ownership lock; monitoring no longer holds
that lock during hardware collection. Other kernel operations are unchanged.

The control-lock regression fails against the preceding implementation with a
timeout and passes after this change. All 142 Rust tests pass, including cache
boundaries, counter resets, missing reads, idle gaps, and clock ordering. Clippy
with warnings denied, formatting, and diff checks pass. The ARM64 release daemon
builds with at least 16 KiB ELF LOAD alignment under the existing 4 GiB memory
and 200% CPU limits. Only the daemon changes; the installed APK is reused.

The new daemon is installed and running on rooted MT6991, with its predecessor
saved for rollback. Eight sequential ADB requests have median end-to-end latency
of 191.26 ms before and 37.20 ms afterward. All eight new responses share one
read timestamp. Three concurrent metric requests also share that timestamp,
alongside a successful independent status request. After six seconds without a
consumer, CPU utilization is unavailable on the next read. Five subsequent
intervals match bounds calculated from `/proc/stat` readings surrounding each
request. These are short functional measurements, not battery or overhead
acceptance results.

All original hardware settings, profile contents and file hash, five historical
sessions, gaming configuration, and overlay preferences remain unchanged.
Recording is inactive and no kernel controls remain owned. The phone locked
before additional visual review, so this checkpoint claims backend verification
only. Existing Flutter and Android UI binaries are unchanged.

The [sampling evidence](verification-2027-01-02/telemetry-sampling.json) records
request timings, shared timestamps, and CPU counter comparisons. This closes
the blocking and duplicate hardware-sampling issue. M4 still requires
Choreographer application callback measurement and SurfaceFlinger/Shizuku
feasibility checks. Presentation timing, graphics API detection, and M7 battery
acceptance remain unverified.

### M4 application callback diagnostics — 2027-01-02

Monitor now includes an opt-in **Application callbacks** panel. A small native
Choreographer provider measures callback cadence and mean callback interval in
Dash Manager's activity. The panel identifies its source and sample age. These
readings are not game FPS, presented-frame measurements, rendering durations,
or graphics API detection. They never enter FPSGO measurements, gaming overlays,
or recorded sessions. Requesting callbacks can increase display work, so the
panel is collapsed by default.

Callbacks start only while the panel is expanded, Monitor is selected, its
route is current, and the application is resumed. Collapse, tab/route changes,
activity pause, engine cleanup, and destruction stop sampling. Resume begins a
new window; the first callback is a baseline, not a counted interval. Reversed
timestamps and gaps above five seconds reset that baseline. Missing native
support, invalid values, stale samples, and late responses remain explicit or
unavailable. Flutter polls aggregated results once per second rather than
sending a platform message for every callback.

Validation:

- Flutter analyzer passes. The full 181-test Flutter suite passed, followed by
  four focused callback tests after adding the missing-provider/layout case.
- All 16 Android JVM tests pass through `:app:testDebugUnitTest`. Two new tests
  cover interval counting, consecutive windows, reset, clock reversal, and long
  gaps. The project does not expose `:app:testReleaseUnitTest`.
- Widget tests cover opt-in activation, tab/route/lifecycle cancellation, stale
  and invalid data, source separation, late responses, provider failures, and
  320 logical pixel layouts in light and dark themes.
- The ARM64 release APK builds and installs on the rooted MT6991. Heavy checks
  ran sequentially with a 4 GB memory limit, 3 GB memory pressure threshold,
  CPU quota of 200%, and two build workers. Gradle was stopped afterward.
- The device panel reports 120.4 callbacks/s and an 8.31 ms mean interval in the
  [captured view](verification-2027-01-02/app-callbacks.jpg). Another reading
  after changing tabs reports 119.4 callbacks/s and 8.37 ms. Returning from Home
  restores fresh readings; collapsing hides the readings. These observations
  do not establish game FPS or battery overhead.
- Hardware settings, per-app profile contents and file hash, gaming
  configuration, historical sessions, and native preferences match the saved
  baseline. Recording remains inactive, no kernel controls are owned, and
  Accessibility access remains enabled.

One UIAutomator dump could not reach idle while callbacks were active and
returned the old XML file. Direct screenshots were inspected instead; that
cached dump is not evidence of panel state.

The implementation follows Android's documented
[one-shot frame callback and removal lifecycle](https://developer.android.com/reference/android/view/Choreographer).
M4 remains in progress: SurfaceFlinger/Shizuku access and measurement feasibility,
presentation timing, and supported graphics API detection still need work. M7
battery and long-running overhead acceptance remain open.

### M4 SurfaceFlinger feasibility and root diagnostics — 2027-01-02

The MT6991 compositor exposes per-layer actual presentation timestamps through
both ADB shell and the existing root daemon. A separate opt-in
`GET fps.presentation` endpoint now makes these readings available for engine
verification. The installed app, gaming overlays, and history continue to use
their existing providers; no provider selection or silent fallback was added.

The implementation uses exact foreground package boundaries in SurfaceView
layer names. This device returns `RequestedLayerState{... parentId=...}` debug
strings instead of plain layer names. Removing the debug wrapper while keeping
the leading window identifier is necessary: removing that identifier returned
only the display period, with no frame records. Backgrounds and containers are
not substituted for live buffers. Multiple live candidates remain ambiguous
even when they report the same rate. More than three candidates is an explicit
unavailable state rather than an unbounded scan.

Presentation rate uses intervals between distinct actual presentation
timestamps within the last two seconds. Pending fences, zero records, stale
records, clock reversal, malformed rows, and future timestamps never become
invented FPS. The first display-period line is not a frame measurement. The
mean presentation interval is not a rendering duration. Cached responses retain
their measurement and recompute frame age; readings expire even inside the
one-second cache. Foreground identity is checked again after compositor reads.

Compositor commands use fixed executable paths and argument arrays without a
shell. Each `dumpsys` has a 250 ms service timeout and a one-second outer process
timeout. Retained output is limited to 256 KiB per command. No statistics are
cleared and no compositor configuration is changed. Concurrent refreshes return
`busy` instead of queuing behind the diagnostic sampler. Kernel-control requests
do not acquire its cache lock. There is no background presentation worker.

Validation:

- All 150 Rust tests pass. Eight added checks cover exact layer identity,
  timestamp calculations, pending/duplicate/stale/invalid records, multiple
  live layers, empty containers, command errors, and tuning-lock isolation.
- Clippy with `-D warnings`, formatting, and diff checks pass. The ARM64 release
  binary builds with at least 16 KiB LOAD alignment. Checks ran sequentially
  under the existing memory/CPU limits. Flutter and Kotlin did not change.
- The new daemon was installed after saving the prior binary. Its SHA256 was
  checked before and after installation.
- With Honor of Kings foreground, the endpoint initially reported
  `no_frame_timestamps`, then measured 49.48, 116.68, 120.45, and 120.41 FPS as
  the app transitioned. A separate raw compositor read measured 120.43 FPS.
  These are short functional observations, not a game benchmark.
- An immediate cached read retained the same FPS and frame count while frame
  age advanced from 263.68 ms to 298.60 ms. Concurrent cached presentation,
  status, and hardware-metric requests completed successfully.
- Home reports `no_matching_layer`; the first request before a heartbeat
  reports `foreground_unavailable`. Neither substitutes display refresh rate.
- `GET settings`, profile contents/hash, native preferences, gaming config, and
  five stored session summaries match the saved baseline. Recording is inactive
  and kernel ownership is empty after leaving the game. `GET fps` still reports
  the separate `fpsgo_scheduler` source.

The [sanitized device evidence](verification-2027-01-02/surfaceflinger.json)
retains measurements without unrelated application diagnostics.

Shizuku's manager package and service process are absent on this device. ADB
shell success demonstrates command feasibility at shell privilege, not a tested
Shizuku connection or permission lifecycle. Future Shizuku integration must use
the supported UserService path with explicit binder/permission/death handling;
the deprecated `newProcess` path is not a substitute. No dependency was added
or installed merely to report an untested connection.

Graphics API detection remains unavailable. The exact game record in
`dumpsys gpu` contains both `createdGlesContext = 1` and
`createdVulkanDevice = 1`, while `gfxinfo` reports `Pipeline=Skia (Vulkan)`.
These observations do not identify which API presents the game's SurfaceView,
so the app must not infer a Vulkan/OpenGL ES label from them.

Primary references reviewed:

- [AOSP SurfaceFlinger source](https://android.googlesource.com/platform/frameworks/native/+/refs/heads/main/services/surfaceflinger/SurfaceFlinger.cpp):
  exact-name latency lookup, list formatting, and display-period header.
- [AOSP FrameTracker source](https://android.googlesource.com/platform/frameworks/native/+/refs/heads/main/services/surfaceflinger/FrameTracker.cpp):
  desired/actual/ready column order and pending presentation fences.
- [Shizuku API guide](https://github.com/RikkaApps/Shizuku-API): permission
  checks, privileged UserService, and deprecated process API.
- [FPS Meter Android reference](https://github.com/rdevz-ph/FPS-Meter-Android):
  provider separation and telemetry design inspiration. No source or assets
  from that project were copied.

M4 remains in progress. The SurfaceFlinger engine now has an independently
verified root path. App provider selection, overlay/history integration,
Shizuku connection handling, and reliable graphics API attribution remain open.
M7 battery and extended overhead acceptance remain unverified.

### M4 Monitor provider selection — 2027-01-02
The FPS meter now belongs to Monitor alongside hardware telemetry and application
callback diagnostics. Tuning retains its existing FPSGO kernel control. The
meter offers two explicit sources: **Scheduler (FPSGO)** and
**Presentation (root)**. The selector affects this meter only. Overlay styles
and session history retain their FPSGO provider; the UI states that limitation.
The default is FPSGO whenever the meter is recreated, without a new persisted
preference or a silent fallback between providers.

The presentation view consumes the existing isolated `GET fps.presentation`
endpoint through the normal daemon transport. It identifies root access, the
foreground package, presentation cadence, mean presentation interval, last-frame
age, frame count, and sampled window. It explicitly distinguishes the interval
from rendering time and leaves graphics API unavailable. Source, access, status,
package, rate, interval, frame count, window, and frame age must all be valid
before the view displays a rate. Local monotonic elapsed time and the complete
request duration conservatively increase the daemon-reported frame age. Frames
older than two seconds remain unavailable, including while a refresh is pending.

Only one meter request runs at a time. Source changes, hidden tabs, covered
routes, activity pause, and disposal invalidate pending responses. Resuming
starts from an empty measurement rather than presenting the previous source's
value. Errors, incompatible daemon responses, unavailable timestamps, and
ambiguous layers never trigger a scheduler fallback. Polling stops when the
meter is hidden or paused. Opening the source menu also suspends the covered
meter until the menu closes.

Validation:
- All 188 Flutter tests pass. Six new provider tests cover independent source
  requests, switching, late responses, request coalescing, invalid payloads,
  unavailable states, error recovery, transport delay, tab/route/lifecycle
  suspension, disposal, and 320-pixel light/dark layouts. Existing meter and
  hardware tests now navigate and scroll to the Monitor content.
- Flutter analysis and diff checks pass. The ARM64 release APK builds in
  43.2 seconds and installs successfully. Builds and the full suite run
  sequentially with a 4 GiB memory limit, 3 GiB pressure threshold, CPU quota
  of 200%, nice 15, idle I/O, and two workers. Gradle is stopped afterward.
  Rust and Kotlin sources are unchanged at this checkpoint.
- On the rooted MT6991, switching from FPSGO to presentation shows Dash
  Manager's actual low-update cadence: 2.1 FPS, 483.76 ms mean interval, five
  timestamps across 1935 ms, and a 1509 ms last-frame age in the
  [captured view](verification-2027-01-02/fps-provider-selector.jpg). This is
  the manager's activity, not a game or a 120 Hz display-rate substitution.
- Changing tabs and returning preserves the selected source and reads again;
  a captured return shows 1.6 FPS and 639.45 ms. Returning from Home first
  displays `stale_frames` with no rate. Switching back to FPSGO restores a
  scheduler-labeled 16 FPS reading with a 181 ms daemon-read age. These short
  checks do not establish monitoring overhead or long-running behavior.
- Hardware settings, complete profiles and profile file hash, gaming config,
  all five historical sessions, and native preferences match the baseline
  after verification. Recording is inactive, controls are unowned, and the
  original Accessibility service remains enabled. The device is left at Home.

M4 remains in progress: provider integration for overlay/history, Shizuku
connection handling, and reliable graphics API attribution remain open. M5
measured overlay bounds and M7 battery/extended regression acceptance also
remain open.

### M4 root overlay and recording integration — 2027-01-02

This checkpoint supersedes the preceding checkpoint's pending overlay/history
integration and measured-bounds status. The user's later instruction excludes
Shizuku; its connection handling is no longer a milestone requirement. Reliable
game graphics API attribution remains unavailable.

Games now persists an **Overlay & recording source** choice: FPSGO scheduler
estimates or SurfaceFlinger presentation through the existing root daemon. The
Monitor meter keeps its independent selector. Existing configuration defaults
to FPSGO. Source changes are rejected while recording or while a launch is
armed. `GET fps.active` serves the selected provider outside the kernel-control
mutex and releases the gaming engine lock before compositor access.

New sessions pin their measurement source and retain actual mean presentation
intervals when available. Old session files remain readable. History filters
before aggregation, analytics rejects mixed sources, and native JSON export
preserves the source and interval fields. FPSGO's reciprocal interval remains
an estimate; SurfaceFlinger's mean interval describes actual presentations in
each sampled window. Neither measures rendering duration or individual-frame
latency.

All three overlay styles consume the selected provider, preserve fractional
FPS, and identify **FPSGO** or **SF root**. A root reading requires the expected
source, root access, available status, an attributed package, valid numeric
values, and a frame age including transport delay of at most two seconds.
Expired or missing readings show unavailable without provider fallback. Chart
history retains gaps during expiry or transport errors and resets when an
actual measurement changes source or attributed package. Its vertical header
keeps the source and presentation-interval annotation visible.

**SF root is a measurement source, not a graphics API.** Game diagnostics found
both GLES and Vulkan activity; a Skia Vulkan UI pipeline does not establish the
game's presenting API. VK/OGL labels therefore remain hidden rather than
claiming unsupported attribution.

Overlay positioning now clamps measured window dimensions against the parent
area after system-bar and display-cutout insets. Dragging uses that coordinate
space, and layout changes reapply bounds after resizing, expansion, and rotation.
This replaces the old fixed 48/64 dp boundary allowance.

Validation:

- All 190 Flutter tests, 153 Rust tests, and 19 Android JVM tests pass. A focused
  overlay-settings test passes again after the final interval-caption update.
  Flutter analysis, Clippy with all targets and denied warnings, formatting, and
  diff checks pass. Tests cover provider defaults/persistence, active/armed
  locks, invalid presentation readings, source-aware history/export, retained
  chart gaps, and measured-window clamping.
- The ARM64 daemon builds with 16 KiB LOAD alignment. The final 18.8 MB release
  APK builds in 43.5 seconds and installs successfully. Heavy checks and builds
  run sequentially with a 4 GiB memory limit, 3 GiB pressure threshold, 200% CPU
  quota, nice 15, idle I/O, and two workers. Gradle is stopped afterward.
- A rooted MT6991 Honor of Kings launch records 40.424 seconds and 20 valid
  FPS/interval samples. The session average is 112.97 FPS, minimum 20.07 FPS
  during launch, and maximum 120.45 FPS. Steady readings are approximately
  118.5–120.4 FPS with 8.30–8.44 ms mean presentation intervals. These are short
  launch-window observations, not sustained-performance or overhead results.
- Active and armed source changes are rejected on device. Source-filtered
  history shows the single test session separately from the five original
  FPSGO sessions. Native document export retains its source and all interval
  samples. See the [history capture](verification-2027-01-02/root-gaming-history.jpg)
  and [interval capture](verification-2027-01-02/root-gaming-interval.jpg).
- Default, RTSS, and Chart display the root source and complete interval
  annotation. Measured frames stay inside their inset parent after dragging,
  landscape-to-portrait rotation, collapse, and expansion. Returning Home clears
  the old game rate and shows unavailable without an FPSGO fallback.
- Hardware settings, complete profiles and their file hash, five original
  sessions, and native preferences match the baseline. Gaming settings retain
  their original values plus the additive FPSGO default. Only the test session
  and its test export are removed. Recording is inactive, no launch is armed,
  kernel controls are unowned, and the original Accessibility service is both
  enabled and bound. The device is left at Home.

The [sanitized evidence](verification-2027-01-02/root-gaming-integration.json)
records aggregate results, artifact hashes, measured bounds, and restoration
checks. Game screenshots containing account or social information are omitted.
Remaining M5 appearance/interaction requirements and M7 extended battery, CPU,
memory, and regression acceptance still require review and measurement. This
checkpoint does not mark the entire redesign complete.

### M5 overlay appearance — 2027-01-02

Settings → Floating overlay → Style now provides text size from 80–140% and
background opacity from 0–100%. The preview follows each slider while dragging;
preferences save on release. Existing configurations retain 100% text and 80%
background opacity. Native text, chart waiting labels, and CPU/GPU gauges scale
together. Background opacity affects the panel fill while preserving text and
borders. The same controls apply to Default, RTSS, Chart, and collapsed views.

A 320 px Settings test exposed overflowing position choices and the backend
value row. Dropdowns now use the available width, long values wrap, and wide
previews scroll horizontally. Existing theme and telemetry behavior is retained.

Validation:

- All 192 Flutter tests and 20 Android JVM tests pass. Flutter analysis,
  formatting, and diff checks pass. Coverage includes legacy defaults, map
  round trips, invalid percentage inputs, every preview style, persistence on
  slider release, lifecycle reload, and the narrow Settings layout.
- The 18.8 MB ARM64 release APK builds in 118.3 seconds and installs successfully.
  Heavy checks run sequentially with a 4 GiB memory limit, 3 GiB pressure
  threshold, 200% CPU quota, nice 15, idle I/O, and two workers. Gradle is stopped
  afterward. The Rust backend is unchanged in this checkpoint.
- Real Settings interactions save 140% text and 25% background opacity. Both
  values survive a process restart and appear in a fresh Settings instance.
  Native panel pixels change at 0%, 25%, and 100% opacity. At 100% versus 140%
  text, settled window heights increase from 264 to 351 px for Default, 309 to
  411 px for RTSS, and 666 to 843 px for Chart with the selected metrics.
- At 140%, Chart stays inside its inset parent after dragging to the lower-left
  edge, collapsing, expanding, and portrait/landscape rotation. Measurements
  wait for asynchronous layout to settle; transient frames are excluded.
- Hardware settings, profiles and their file hash, gaming configuration, all
  five original sessions, native preferences, and rotation match the baseline.
  Accessibility is enabled and bound. Overlay and recording are off, kernel
  controls are unowned, and the device returns to Monitor.

See the [Style capture](verification-2027-01-02/overlay-appearance-settings.jpg)
and [sanitized evidence](verification-2027-01-02/overlay-appearance.json).
These are appearance checks, not sustained gaming or overhead benchmarks.
Metric reordering, floating bubble behavior, remaining appearance controls and
full overlay theme review remain within M5. M7 extended battery, CPU, memory,
and regression acceptance also remain open.

### M5 overlay metric ordering — 2027-01-02

The Metrics tab now supports dragging a metric's handle or tapping it for
Move up, Move down, Move to top, and Move to bottom. Each move saves once.
Disabled metrics keep their positions, and Reset metric order restores the
original order for the selected style without changing metric visibility.
Accessible move actions are available on each handle. The list and move menu
also pass the 320-pixel-wide widget check.

The additive metricOrder setting is independent of the enabled metric set.
Old configurations retain each style's original layout until the user reorders
metrics. Unknown keys, duplicate keys, and invalid channel types are discarded.
Adjacent metrics from the same hardware group share a row; moving another
metric between them keeps those rows separate. Preview and Android use this
same ordering rule in Default, RTSS, and Chart. FPS and Chart gauges retain
their existing style positions. The existing measurement provider, hardware
sampling, gaming recorder, and kernel controls are unchanged.

Validation passes 195 Flutter tests, 21 Android JVM tests, Flutter analysis,
and the ARM64 release build. The regression checks cover migration defaults,
round trips, invalid data, style defaults, split hardware rows, drag gestures,
move menus, restart/reload, visibility, reset, and all three previews. Heavy
checks ran sequentially with a 4 GiB memory cap, 3 GiB memory pressure limit,
CPU quota of 200%, two workers, and low scheduling priority.

On the rooted MT6991 device, dragging GPU utilization ahead of GPU temperature
persists correctly. Move to top then puts CPU utilization, battery temperature,
and GPU utilization first. The order survives process restart and style changes.
All three native styles display that sequence, and the Chart overlay remains
inside the available window bounds after dragging and portrait/landscape
rotation. Disabling and re-enabling a metric retains its position. Reset clears
only the custom order. No game or new recording was started; the FPS counter
correctly remained unavailable over Settings.

Test-modified rotation settings are restored. Newer overlay preferences are
preserved rather than overwritten with an earlier test snapshot. Accessibility
remains enabled and bound; profiles, gaming history/configuration, and kernel
settings match the baseline. The release APK remains installed.
The [native style captures](verification-2027-01-02/overlay-metric-order-styles.jpg)
show actual device readings; translucent backgrounds retain underlying app text.
The [sanitized verification data](verification-2027-01-02/overlay-metric-order.json)
records bounds, checks, restoration, and the installed APK hash.

The floating control bubble, remaining appearance controls, full overlay theme
review, and M7 extended battery/CPU/memory regression acceptance remain open.
These checks do not establish sustained gameplay performance or graphics API
attribution.
