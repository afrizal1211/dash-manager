package com.afrizal1211.dash_manager

import android.content.Context
import android.content.SharedPreferences

/**
 * The overlay's saved configuration: style, FPS options, granular metrics,
 * colours, interval, chart history and position.
 *
 * One store (the `dash_manager` SharedPreferences) is read by the service on
 * every tick, so a change made in Settings takes effect on the running pill
 * without restarting it. Configuration saved by older versions stays valid:
 * when no v2 config exists yet, the effective config is derived from the
 * legacy `overlay_metrics` set (`fps`, `cpu`, `gpu`, `temp`, `battery`)
 * instead of being silently reset.
 */
data class OverlayConfig(
    val style: String = "default",
    val fpsEnabled: Boolean = true,
    val showFrameTime: Boolean = true,
    val showApi: Boolean = true,
    val showAvgFps: Boolean = false,
    val fpsColor: String = DEFAULT_FPS_COLOR,
    val frameColor: String = DEFAULT_FRAME_COLOR,
    val textScalePercent: Int = 100,
    val backgroundOpacityPercent: Int = 80,
    val intervalMs: Long = 1000L,
    val chartSeconds: Int = 30,
    val position: String = "top_center",
    val posXpx: Int = 0,
    val posYpx: Int = 0,
    val expanded: Boolean = true,
    val metrics: Set<String> = DEFAULT_METRICS,
    val metricOrder: List<String> = emptyList(),
) {
    /** An empty saved order preserves each style's original layout. */
    fun orderedMetricKeys(): List<String> {
        val defaults = if (style == "rtss") {
            ALL_METRIC_KEYS.filter { it.startsWith("gpu_") || it == "npu_temp" } +
                ALL_METRIC_KEYS.filterNot { it.startsWith("gpu_") || it == "npu_temp" }
        } else ALL_METRIC_KEYS
        return (metricOrder.filter { it in ALL_METRIC_KEYS } + defaults).distinct()
    }

    /** Repeated hardware groups remain separate when the user splits them. */
    fun metricRows(): List<List<String>> {
        val rows = mutableListOf<MutableList<String>>()
        for (key in orderedMetricKeys().filter { it in metrics }) {
            if (rows.isEmpty() || metricGroup(rows.last().first()) != metricGroup(key)) {
                rows.add(mutableListOf())
            }
            rows.last().add(key)
        }
        return rows
    }

    /** Everything that changes the view hierarchy (position/interval do not). */
    fun hierarchySignature(): String = listOf(
        style,
        fpsEnabled,
        showFrameTime,
        showApi,
        showAvgFps,
        fpsColor,
        frameColor,
        textScalePercent,
        backgroundOpacityPercent,
        chartSeconds,
        expanded,
        metrics.sorted().joinToString(","),
        metricOrder.joinToString(","),
    ).joinToString("|")

    fun toMap(): Map<String, Any> = mapOf(
        "style" to style,
        "fpsEnabled" to fpsEnabled,
        "showFrameTime" to showFrameTime,
        "showApi" to showApi,
        "showAvgFps" to showAvgFps,
        "fpsColor" to fpsColor,
        "frameColor" to frameColor,
        "textScalePercent" to textScalePercent,
        "backgroundOpacityPercent" to backgroundOpacityPercent,
        "intervalMs" to intervalMs.toInt(),
        "chartSeconds" to chartSeconds,
        "position" to position,
        "posXpx" to posXpx,
        "posYpx" to posYpx,
        "expanded" to expanded,
        "metrics" to metrics.toList(),
        "metricOrder" to metricOrder,
    )

    companion object {
        const val DEFAULT_FPS_COLOR = "#4ADE80"
        const val DEFAULT_FRAME_COLOR = "#FFA940"

        val STYLES = listOf("default", "rtss", "chart")
        val POSITIONS = listOf(
            "top_center", "top_left", "top_right",
            "bottom_center", "bottom_left", "bottom_right", "custom",
        )
        val INTERVALS_MS = listOf(500L, 1000L, 2000L)
        val CHART_SECONDS = listOf(15, 30, 60)

        /** Every granular metric the overlay can show, in settings order. */
        val ALL_METRIC_KEYS: List<String> = listOf(
            "cpu_temp", "cpu_util", "cpu_freq", "cpu_cluster",
            "gpu_temp", "gpu_util", "gpu_freq",
            "npu_temp",
            "soc_temp", "hottest",
            "bat_temp", "bat_percent", "bat_power", "bat_current",
            "ram_used", "ram_avail", "ram_percent", "swap_used",
        )

        fun metricGroup(key: String): String =
            if (key == "hottest") "soc" else key.substringBefore('_')

        fun sanitizeMetricOrder(value: Any?): List<String> =
            (value as? List<*>)?.filterIsInstance<String>()
                ?.filter { it in ALL_METRIC_KEYS }?.distinct() ?: emptyList()

        /** Fresh-install defaults: the spec example set, minus the extras. */
        val DEFAULT_METRICS: Set<String> = setOf(
            "cpu_temp", "cpu_util", "cpu_freq",
            "gpu_temp", "gpu_util", "gpu_freq",
            "npu_temp",
            "soc_temp", "hottest",
            "bat_temp", "bat_percent", "bat_power",
            "ram_used", "ram_percent",
            "swap_used",
        )

        /** The legacy pill keys and what each one turns into. */
        private val LEGACY_MAP: Map<String, String> = mapOf(
            "cpu" to "cpu_util",
            "gpu" to "gpu_util",
            "temp" to "hottest",
            "battery" to "bat_percent",
        )

        /**
         * Effective config for a user who only ever had the legacy pill:
         * their chosen metrics survive, mapped one-to-one, and their pill
         * keeps its old top-left corner instead of jumping to centre.
         * A `null` legacy set means the pill was never configured, so the
         * fresh defaults apply.
         */
        fun fromLegacy(legacy: Set<String>?): OverlayConfig {
            if (legacy == null) return OverlayConfig()
            val metrics = legacy.mapNotNull { LEGACY_MAP[it] }.toSet()
            return OverlayConfig(
                fpsEnabled = "fps" in legacy,
                showFrameTime = false,
                position = "top_left",
                metrics = metrics,
            )
        }

        /** The legacy set an older build would understand for this config. */
        fun toLegacy(config: OverlayConfig): Set<String> {
            val legacy = mutableSetOf<String>()
            if (config.fpsEnabled) legacy.add("fps")
            if ("cpu_util" in config.metrics) legacy.add("cpu")
            if ("gpu_util" in config.metrics) legacy.add("gpu")
            if ("hottest" in config.metrics) legacy.add("temp")
            if ("bat_percent" in config.metrics) legacy.add("battery")
            return legacy
        }

        private val COLOR_PATTERN = Regex("^#[0-9A-Fa-f]{6}$")

        fun sanitizeColor(value: Any?, fallback: String): String {
            val text = value as? String ?: return fallback
            return if (COLOR_PATTERN.matches(text)) text.uppercase() else fallback
        }

        fun nearestInterval(value: Any?): Long {
            val raw = (value as? Number)?.toLong() ?: return 1000L
            return INTERVALS_MS.minByOrNull { kotlin.math.abs(it - raw) } ?: 1000L
        }

        fun nearestChartSeconds(value: Any?): Int {
            val raw = (value as? Number)?.toInt() ?: return 30
            return CHART_SECONDS.minByOrNull { kotlin.math.abs(it - raw) } ?: 30
        }

        fun percent(value: Any?, fallback: Int, min: Int, max: Int): Int {
            val number = (value as? Number)?.toDouble()?.takeIf { it.isFinite() } ?: return fallback
            return number.coerceIn(min.toDouble(), max.toDouble()).toInt()
        }

        /** A config built from channel data; anything unknown falls back. */
        fun fromMap(raw: Map<*, *>): OverlayConfig {
            val style = (raw["style"] as? String)?.takeIf { it in STYLES } ?: "default"
            val position = (raw["position"] as? String)?.takeIf { it in POSITIONS }
                ?: "top_center"
            val metrics = (raw["metrics"] as? List<*>)
                ?.mapNotNull { it as? String }
                ?.filter { it in ALL_METRIC_KEYS }
                ?.toSet()
                ?: DEFAULT_METRICS
            fun boolAt(key: String, fallback: Boolean): Boolean =
                (raw[key] as? Boolean) ?: fallback
            return OverlayConfig(
                style = style,
                fpsEnabled = boolAt("fpsEnabled", true),
                showFrameTime = boolAt("showFrameTime", true),
                showApi = boolAt("showApi", true),
                showAvgFps = boolAt("showAvgFps", false),
                fpsColor = sanitizeColor(raw["fpsColor"], DEFAULT_FPS_COLOR),
                frameColor = sanitizeColor(raw["frameColor"], DEFAULT_FRAME_COLOR),
                textScalePercent = percent(raw["textScalePercent"], 100, 80, 140),
                backgroundOpacityPercent = percent(raw["backgroundOpacityPercent"], 80, 0, 100),
                intervalMs = nearestInterval(raw["intervalMs"]),
                chartSeconds = nearestChartSeconds(raw["chartSeconds"]),
                position = position,
                posXpx = (raw["posXpx"] as? Number)?.toInt()?.coerceAtLeast(0) ?: 0,
                posYpx = (raw["posYpx"] as? Number)?.toInt()?.coerceAtLeast(0) ?: 0,
                expanded = boolAt("expanded", true),
                metrics = metrics,
                metricOrder = sanitizeMetricOrder(raw["metricOrder"]),
            )
        }
    }
}

/** Reads and writes [OverlayConfig] in the app's SharedPreferences. */
object OverlayConfigStore {
    private const val KEY_VERSION = "overlay_config_version"
    private const val VERSION = 2
    private const val KEY_LEGACY_METRICS = "overlay_metrics"

    private fun prefs(context: Context): SharedPreferences =
        context.getSharedPreferences("dash_manager", Context.MODE_PRIVATE)

    /** The effective config, migrating the legacy pill choice when present. */
    fun load(context: Context): OverlayConfig {
        val store = prefs(context)
        if (store.getInt(KEY_VERSION, 0) >= VERSION) {
            return OverlayConfig(
                style = store.getString("o_style", "default")?.takeIf { it in OverlayConfig.STYLES }
                    ?: "default",
                fpsEnabled = store.getBoolean("o_fps_enabled", true),
                showFrameTime = store.getBoolean("o_show_frametime", true),
                showApi = store.getBoolean("o_show_api", true),
                showAvgFps = store.getBoolean("o_show_avg", false),
                fpsColor = OverlayConfig.sanitizeColor(
                    store.getString("o_fps_color", null),
                    OverlayConfig.DEFAULT_FPS_COLOR,
                ),
                frameColor = OverlayConfig.sanitizeColor(
                    store.getString("o_frame_color", null),
                    OverlayConfig.DEFAULT_FRAME_COLOR,
                ),
                intervalMs = OverlayConfig.nearestInterval(store.getInt("o_interval_ms", 1000)),
                textScalePercent = store.getInt("o_text_scale_percent", 100).coerceIn(80, 140),
                backgroundOpacityPercent = store.getInt("o_background_opacity_percent", 80).coerceIn(0, 100),
                chartSeconds = OverlayConfig.nearestChartSeconds(
                    store.getInt("o_chart_seconds", 30),
                ),
                position = store.getString("o_position", "top_center")
                    ?.takeIf { it in OverlayConfig.POSITIONS } ?: "top_center",
                posXpx = store.getInt("o_pos_x", 0).coerceAtLeast(0),
                posYpx = store.getInt("o_pos_y", 0).coerceAtLeast(0),
                expanded = store.getBoolean("o_expanded", true),
                metricOrder = OverlayConfig.sanitizeMetricOrder(
                    store.getString("o_metric_order", null)?.split(','),
                ),
                metrics = store.getStringSet("o_metrics", null)
                    ?.filter { it in OverlayConfig.ALL_METRIC_KEYS }
                    ?.toSet()
                    ?: OverlayConfig.DEFAULT_METRICS,
            )
        }
        val legacy: Set<String>? = if (store.contains(KEY_LEGACY_METRICS)) {
            store.getStringSet(KEY_LEGACY_METRICS, null)?.toSet()
        } else {
            null
        }
        return OverlayConfig.fromLegacy(legacy)
    }

    fun save(context: Context, config: OverlayConfig) {
        prefs(context).edit()
            .putInt(KEY_VERSION, VERSION)
            .putString("o_style", config.style)
            .putBoolean("o_fps_enabled", config.fpsEnabled)
            .putBoolean("o_show_frametime", config.showFrameTime)
            .putBoolean("o_show_api", config.showApi)
            .putBoolean("o_show_avg", config.showAvgFps)
            .putString("o_fps_color", config.fpsColor)
            .putString("o_frame_color", config.frameColor)
            .putInt("o_text_scale_percent", config.textScalePercent)
            .putInt("o_background_opacity_percent", config.backgroundOpacityPercent)
            .putInt("o_interval_ms", config.intervalMs.toInt())
            .putInt("o_chart_seconds", config.chartSeconds)
            .putString("o_position", config.position)
            .putInt("o_pos_x", config.posXpx)
            .putInt("o_pos_y", config.posYpx)
            .putBoolean("o_expanded", config.expanded)
            .putStringSet("o_metrics", config.metrics)
            .putString("o_metric_order", config.metricOrder.joinToString(","))
            // Keep the legacy key in step so an older build still honours
            // the coarse version of the same choice.
            .putStringSet(KEY_LEGACY_METRICS, OverlayConfig.toLegacy(config))
            .apply()
    }
}

/** Pure formatting helpers shared by every overlay style. */
internal object OverlayBounds {
    fun clamp(x: Int, y: Int, width: Int, height: Int, areaWidth: Int, areaHeight: Int): Pair<Int, Int> =
        x.coerceIn(0, (areaWidth - width).coerceAtLeast(0)) to
            y.coerceIn(0, (areaHeight - height).coerceAtLeast(0))
}

internal class OverlayHistory {
    var source: String? = null
        private set
    private var packageName: String? = null
    private val values = mutableListOf<Double?>()
    val samples: List<Double?> get() = values

    fun add(packageName: String?, source: String?, rate: Double?, capacity: Int, measurementReceived: Boolean) {
        if (measurementReceived) {
            if (this.packageName != packageName || this.source != source) values.clear()
            this.packageName = packageName
            this.source = source
        }
        values.add(rate)
        while (values.size > capacity.coerceAtLeast(1)) values.removeAt(0)
    }
}

object OverlayFormat {
    fun presentationFps(
        source: String?, status: String?, packageName: String?, access: String?,
        value: Number?, intervalMs: Number?, frameAgeMs: Number?, elapsedMs: Long,
    ): Double? {
        if (source != "surfaceflinger_presentation" || access != "root_daemon" ||
            status != "available" || packageName.isNullOrBlank() || elapsedMs < 0) return null
        val rate = value?.toDouble() ?: return null
        val interval = intervalMs?.toDouble() ?: return null
        val age = frameAgeMs?.toDouble() ?: return null
        if (!rate.isFinite() || rate <= 0 || rate > 1000 ||
            !interval.isFinite() || interval <= 0 || !age.isFinite() || age < 0) return null
        return rate.takeIf { age + elapsedMs <= 2000 }
    }

    fun rateText(rate: Double): String = if (rate == rate.toInt().toDouble()) {
        rate.toInt().toString()
    } else String.format(java.util.Locale.US, "%.1f", rate)

    /** Accept only a recent, explicitly attributed scheduler measurement. */
    fun foregroundFps(
        source: String?,
        status: String?,
        packageName: String?,
        value: Number?,
        readAtUnixMs: Number?,
        nowMs: Long = System.currentTimeMillis(),
    ): Int? {
        if (source != "fpsgo_scheduler" || status != "available" || packageName.isNullOrBlank()) return null
        val rate = value?.toDouble() ?: return null
        val readAt = readAtUnixMs?.toDouble() ?: return null
        if (!rate.isFinite() || rate !in 0.0..1000.0 || rate != rate.toInt().toDouble()) return null
        if (!readAt.isFinite() || readAt <= 0 || readAt != readAt.toLong().toDouble()) return null
        val age = nowMs - readAt.toLong()
        return if (age in 0..8000) rate.toInt() else null
    }

    fun tempC(value: Int): String = "$value°C"

    fun tempC(value: Double): String = String.format(java.util.Locale.US, "%.1f°C", value)

    fun percent(value: Int): String = "$value%"

    fun mhzFromKhz(khz: Int): String = "${khz / 1000}MHz"

    fun mhzFromHz(hz: Int): String = "${hz / 1_000_000}MHz"

    fun gbFromKb(kb: Int): String =
        String.format(java.util.Locale.US, "%.1fGB", kb / 1048576.0)

    /** Signed battery power from milliwatts, e.g. `-2.4W`. */
    fun wattsFromMw(mw: Int): String =
        String.format(java.util.Locale.US, "%+.1fW", mw / 1000.0)

    /** Signed battery current from microamps, e.g. `-600mA`. */
    fun maFromUa(ua: Int): String = "${ua / 1000}mA"

    /**
     * Estimated frame interval from a frame rate. This is arithmetic on the
     * FPS number, not a measured presentation latency, and every rendering
     * labels it as an estimate.
     */
    fun estimatedFrameMs(fps: Int): String? =
        if (fps > 0) String.format(java.util.Locale.US, "~%.1fms est", 1000.0 / fps) else null
}
