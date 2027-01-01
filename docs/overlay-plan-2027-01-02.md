# Overlay 3-Style — Technical Plan (2027-01-02)

Extends existing FPS/telemetry/overlay. No new FPS backend, no new overlay service, no new Flutter dependencies.

## Source of truth (bug §8)

Current bug: `OverlayService.isEnabled()` reads only SharedPreference; `status` reports it as running state, and `START_STICKY` restart can resurrect the pill after the user disabled it (null intent shows pill). Fix:

- Kotlin companion holds `@Volatile runningService` / `windowAttached`, set in `onCreate`/after `addView`, cleared in `onDestroy` and stop paths.
- `status` returns `canDraw`, `enabled` (preference), `running`, `windowAttached`, `config` separately.
- Null-intent (sticky) restart: show pill only if preference still enabled; otherwise `stopSelf()`.
- `start` returns false and clears preference when permission missing or `startForegroundService` throws; polling loop stops the service if preference was cleared externally.

## Config (single store: SharedPreferences `dash_manager`, written via `dash_manager/overlay` channel)

New `OverlayConfig` (Kotlin `OverlayConfig.kt`, Dart mirror in `overlay_preference.dart`):

- `style`: `default | rtss | chart` (default `default`)
- `fpsEnabled`, `showFrameTime` (estimated `1000/FPS`, always labelled est.), `showApi` (hidden live when daemon supplies no renderer — current daemon supplies none, so hidden, never fabricated), `showAvgFps`
- `fpsColor`, `frameColor` (validated `#RRGGBB`)
- `intervalMs` 500/1000/2000, `chartSeconds` 15/30/60
- `position`: presets + `custom`; `posXpx`, `posYpx`; `expanded` (compact toggle)
- Granular metric keys: `cpu_temp,cpu_util,cpu_freq,cpu_cluster,gpu_temp,gpu_util,gpu_freq,npu_temp,soc_temp,hottest,bat_temp,bat_percent,bat_power,bat_current,ram_used,ram_avail,ram_percent,swap_used`
- Backward compat: if `overlay_config_version` absent, derive effective config from legacy `overlay_metrics` (`fps→fpsEnabled, cpu→cpu_util, gpu→gpu_util, temp→hottest, battery→bat_percent`). Nothing is reset; first save from new UI writes v2.

## Daemon (minimal, read-only additions)

`telemetry::snapshot()` gains nullable fields only: `cpuTempC,gpuTempC,npuTempC,socTempC` (thermal-zone kind matching in `diagnostics.rs`, max valid zone per kind; device-verified prefixes `cpu-`, `gpu`, `soc-`, `apu-`/`npu`), `batteryCurrentUA,batteryVoltageUV,batteryPowerMW` (existing `charging` readers), `ramUsedKB,swapTotalKB,swapFreeKB,swapUsedKB,swapUsedPercent` (`/proc/meminfo`). Missing nodes stay `null`. FPS stays canonical `GET fps` (FPSGO layers; busiest/max layer, ceiling, `fpsgoEnabled`).

## Kotlin rendering (single service, rebuilt only on config signature change)

- Default: grouped lines (FPS / CPU / GPU / NPU / SOC+HOT / BAT / RAM / SWP), cyan labels, white values, FPS in configured color.
- RTSS: label column (category colors) + value column, rows GPU,NPU,CPU,SOC,BAT,RAM,SWP,FPS; unavailable rows/segments hidden per tick.
- Chart: FPS header + est. frame time + avg, custom `ChartView` (bounded `ArrayDeque<Int?>`, newest right, gaps break the line), telemetry lines below, CPU/GPU `GaugeView` arcs when enabled.
- Per tick only texts/invalidate update; hierarchy rebuilt on config/orientation change. Drag with edge snap persists custom position; tap toggles compact, double-tap opens app. Temporary hide via channel + notification/service `GONE` root (temporary, not persisted).

## Flutter

Settings tab keeps `OverlayCard` (tests/strings `Show overlay`, `ON`/`OFF` preserved) and gains segmented FPS/Metrics/Style tabs, live config save, position/interval/history/color controls, status line distinguishing preference/permission/running/window, and a `PREVIEW`-labelled illustrative preview for all three styles (`OverlayPreview`).

## Tests & acceptance

Dart: config defaults + legacy normalization, style/metric/FPS settings apply+persist (mock channel), preview renders 3 styles, missing metrics hidden, invalid config sanitized. Rust: kind-temp picking, battery power, meminfo/swap parsing. Kotlin: pure formatting/config unit tests via JUnit if available offline. Device: install APK, enable each style over a landscape app (Wuthering Waves if present), drag/position, disable and confirm window gone, reopen app and confirm persisted config + truthful status. No reboot without permission, no history-changing git op (already fetched: origin only ahead with docs commit `8eda86a`).
