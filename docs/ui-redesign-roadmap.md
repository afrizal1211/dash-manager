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
from game presentation FPS. Evaluate and integrate SurfaceFlinger through
Shizuku only where device access and compositor data support it. Do not silently
substitute providers or fabricate graphics API detection.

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

Repository/reference audit and baseline checks are complete. M1 through M7
implementation remains pending. See ui-redesign-m1-2027-01-02.md for the original
audit, capability inventory, existing defects, and baseline results.
