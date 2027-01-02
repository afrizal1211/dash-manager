package com.afrizal1211.dash_manager

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Pure overlay config/formatting logic. The Android service and window
 *manager themselves need a device, so lifecycle/positioning are covered by
 * the device acceptance run; everything decidable without Android is here.
 */
class OverlayConfigTest {
    @Test
    fun metricOrderRetainsStyleDefaultsAndNormalizesChannelData() {
        val old = OverlayConfig.fromMap(emptyMap<String, Any>())
        assertTrue(old.metricOrder.isEmpty())
        assertEquals(OverlayConfig.ALL_METRIC_KEYS, old.orderedMetricKeys())
        assertEquals(listOf("gpu_temp", "gpu_util", "gpu_freq", "npu_temp", "cpu_temp"),
            old.copy(style = "rtss").orderedMetricKeys().take(5))
        val custom = OverlayConfig.fromMap(mapOf(
            "metricOrder" to listOf("bat_percent", "cpu_freq", "gpu_util", "cpu_temp", "cpu_temp", 7, "invalid"),
            "metrics" to listOf("bat_percent", "cpu_temp", "gpu_util", "cpu_freq"),
        ))
        assertEquals(listOf("bat_percent", "cpu_freq", "gpu_util", "cpu_temp"), custom.metricOrder)
        assertEquals(custom, OverlayConfig.fromMap(custom.toMap()))
        assertEquals(OverlayConfig.ALL_METRIC_KEYS.size, custom.orderedMetricKeys().size)
        for (style in OverlayConfig.STYLES) {
            assertEquals(listOf(listOf("bat_percent"), listOf("cpu_freq"), listOf("gpu_util"), listOf("cpu_temp")),
                custom.copy(style = style).metricRows())
        }
        val reversed = custom.copy(metricOrder = custom.metricOrder.reversed())
        assertFalse(custom.hierarchySignature() == reversed.hierarchySignature())
        assertFalse(custom == reversed)
        assertEquals(custom.metricOrder, custom.copy(metrics = emptySet()).metricOrder)
        assertTrue(custom.copy(metrics = emptySet()).metricRows().isEmpty())
        assertEquals(emptyList<String>(), OverlayConfig.fromMap(mapOf("metricOrder" to "invalid")).metricOrder)
        val grouped = custom.copy(metricOrder = listOf("hottest", "soc_temp"), metrics = setOf("hottest", "soc_temp"))
        assertEquals(listOf(listOf("hottest", "soc_temp")), grouped.metricRows())
    }

    @Test
    fun historyRetainsGapsButResetsForDifferentPackagesAndSources() {
        val history = OverlayHistory()
        history.add("com.game", "root", 120.4, 3, true)
        history.add(null, null, null, 3, false)
        history.add("com.game", "root", 119.5, 3, true)
        assertEquals(listOf(120.4, null, 119.5), history.samples)
        assertEquals("root", history.source)
        history.add("com.game", "root", 120.0, 3, true)
        assertEquals(listOf(null, 119.5, 120.0), history.samples)
        history.add("com.other", "root", 60.0, 3, true)
        assertEquals(listOf(60.0), history.samples)
        history.add("com.other", "scheduler", 59.0, 3, true)
        assertEquals(listOf(59.0), history.samples)
        history.add(null, "scheduler", null, 3, true)
        assertEquals(listOf<Double?>(null), history.samples)
    }

    @Test
    fun placementUsesMeasuredSizeAfterGrowthAndRotation() {
        assertEquals(780 to 1600, OverlayBounds.clamp(1000, 1800, 300, 600, 1080, 2200))
        assertEquals(280 to 1600, OverlayBounds.clamp(780, 1600, 800, 600, 1080, 2200))
        assertEquals(280 to 480, OverlayBounds.clamp(280, 1600, 800, 600, 2200, 1080))
        assertEquals(0 to 0, OverlayBounds.clamp(-40, -80, 300, 600, 1080, 2200))
        assertEquals(0 to 0, OverlayBounds.clamp(200, 200, 1200, 2500, 1080, 2200))
    }

    @Test
    fun presentationRequiresRootFreshFramesAndNeverAcceptsSchedulerData() {
        fun rate(source: String? = "surfaceflinger_presentation", status: String? = "available",
                 packageName: String? = "com.game", access: String? = "root_daemon",
                 value: Number? = 120.4, interval: Number? = 8.3, age: Number? = 20, elapsed: Long = 100) =
            OverlayFormat.presentationFps(source, status, packageName, access, value, interval, age, elapsed)
        assertEquals(120.4, rate()!!, 0.0001)
        assertNull(rate(source = "fpsgo_scheduler"))
        assertNull(rate(status = "busy"))
        assertNull(rate(packageName = " "))
        assertNull(rate(access = "shell"))
        assertNull(rate(age = 1901))
        assertNull(rate(age = -1))
        assertNull(rate(elapsed = -1))
        for (bad in listOf<Number?>(null, 0, -1, 1001, Double.NaN, Double.POSITIVE_INFINITY)) {
            assertNull(rate(value = bad))
        }
        for (bad in listOf<Number?>(null, 0, -1, Double.NaN, Double.POSITIVE_INFINITY)) {
            assertNull(rate(interval = bad))
        }
        assertEquals("120.4", OverlayFormat.rateText(120.4))
        assertEquals("60", OverlayFormat.rateText(60.0))
    }
    @Test
    fun foregroundRateRequiresAttributionAndRecentRead() {
        assertEquals(60, OverlayFormat.foregroundFps("fpsgo_scheduler", "available", "com.game", 60, 9000, 10_000))
        assertEquals(0, OverlayFormat.foregroundFps("fpsgo_scheduler", "available", "com.game", 0, 9000, 10_000))
        assertEquals(60, OverlayFormat.foregroundFps("fpsgo_scheduler", "available", "com.game", 60, 2000, 10_000))
        for (rate in listOf<Number?>(null, -1, 1001, 60.5, Double.NaN, Double.POSITIVE_INFINITY)) {
            assertNull(OverlayFormat.foregroundFps("fpsgo_scheduler", "available", "com.game", rate, 9000, 10_000))
        }
        for (time in listOf<Number?>(null, 0, 1999, 10_001, 9000.5, Double.NaN)) {
            assertNull(OverlayFormat.foregroundFps("fpsgo_scheduler", "available", "com.game", 60, time, 10_000))
        }
        assertNull(OverlayFormat.foregroundFps(null, "available", "com.game", 60, 9000, 10_000))
        assertNull(OverlayFormat.foregroundFps("choreographer", "available", "com.game", 60, 9000, 10_000))
        assertNull(OverlayFormat.foregroundFps("fpsgo_scheduler", "ambiguous_layers", "com.game", 60, 9000, 10_000))
        assertNull(OverlayFormat.foregroundFps("fpsgo_scheduler", "available", null, 60, 9000, 10_000))
    }


    @Test
    fun legacyChoicesArePreservedNotReset() {
        val migrated = OverlayConfig.fromLegacy(setOf("fps", "cpu", "temp", "battery"))
        assertTrue(migrated.fpsEnabled)
        assertEquals(
            setOf("cpu_util", "hottest", "bat_percent"),
            migrated.metrics,
        )
        assertEquals("top_left", migrated.position)

        val noFps = OverlayConfig.fromLegacy(setOf("gpu"))
        assertFalse(noFps.fpsEnabled)
        assertEquals(setOf("gpu_util"), noFps.metrics)
    }

    @Test
    fun freshInstallGetsSafeDefaults() {
        val fresh = OverlayConfig.fromLegacy(null)
        assertEquals("default", fresh.style)
        assertTrue(fresh.fpsEnabled)
        assertEquals(OverlayConfig.DEFAULT_METRICS, fresh.metrics)
        assertEquals("top_center", fresh.position)
    }

    @Test
    fun legacyRoundTripKeepsTheCoarseChoice() {
        val config = OverlayConfig.fromLegacy(setOf("fps", "cpu", "gpu"))
        assertEquals(setOf("fps", "cpu", "gpu"), OverlayConfig.toLegacy(config))
    }

    @Test
    fun invalidChannelValuesFallBackSafely() {
        val config = OverlayConfig.fromMap(
            mapOf<String, Any>(
                "style" to "bogus",
                "position" to "nowhere",
                "fpsColor" to "green",
                "frameColor" to "#ffa940",
                "intervalMs" to 777,
                "chartSeconds" to 45,
                "metrics" to listOf("cpu_util", "made_up"),
            ),
        )
        assertEquals("default", config.style)
        assertEquals("top_center", config.position)
        assertEquals(OverlayConfig.DEFAULT_FPS_COLOR, config.fpsColor)
        assertEquals("#FFA940", config.frameColor)
        assertEquals(1000L, config.intervalMs)
        assertEquals(30, config.chartSeconds)
        assertEquals(setOf("cpu_util"), config.metrics)
    }

    @Test
    fun hierarchySignatureIgnoresPositionAndInterval() {
        val base = OverlayConfig()
        val moved = base.copy(position = "custom", posXpx = 10, posYpx = 20, intervalMs = 500L)
        assertEquals(base.hierarchySignature(), moved.hierarchySignature())
        val restyled = base.copy(style = "chart")
        assertFalse(base.hierarchySignature() == restyled.hierarchySignature())
    }

    @Test
    fun appearanceDefaultsRoundTripAndRejectInvalidPercentages() {
        val old = OverlayConfig.fromMap(emptyMap<String, Any>())
        assertEquals(100, old.textScalePercent)
        assertEquals(80, old.backgroundOpacityPercent)
        val custom = old.copy(textScalePercent = 140, backgroundOpacityPercent = 25)
        assertEquals(custom, OverlayConfig.fromMap(custom.toMap()))
        assertFalse(old.hierarchySignature() == custom.hierarchySignature())
        assertFalse(old.hierarchySignature() == old.copy(backgroundOpacityPercent = 0).hierarchySignature())
        val bounded = OverlayConfig.fromMap(mapOf(
            "textScalePercent" to -50, "backgroundOpacityPercent" to 150,
        ))
        assertEquals(80, bounded.textScalePercent)
        assertEquals(100, bounded.backgroundOpacityPercent)
        assertEquals(140, OverlayConfig.fromMap(mapOf("textScalePercent" to 500)).textScalePercent)
        assertEquals(0, OverlayConfig.fromMap(mapOf("backgroundOpacityPercent" to -5)).backgroundOpacityPercent)
        val invalid = OverlayConfig.fromMap(mapOf(
            "textScalePercent" to Double.NaN, "backgroundOpacityPercent" to Double.POSITIVE_INFINITY,
        ))
        assertEquals(old.textScalePercent, invalid.textScalePercent)
        assertEquals(old.backgroundOpacityPercent, invalid.backgroundOpacityPercent)
    }

    @Test
    fun formattingLabelsFrameTimeAsEstimated() {
        assertEquals("~16.7ms est", OverlayFormat.estimatedFrameMs(60))
        assertNull(OverlayFormat.estimatedFrameMs(0))
        assertEquals("-2.4W", OverlayFormat.wattsFromMw(-2400))
        assertEquals("-600mA", OverlayFormat.maFromUa(-600_000))
        assertEquals("1800MHz", OverlayFormat.mhzFromKhz(1_800_000))
        assertEquals("1612MHz", OverlayFormat.mhzFromHz(1_612_000_000))
        assertEquals("42°C", OverlayFormat.tempC(42))
        assertEquals("34.9°C", OverlayFormat.tempC(34.9))
    }
}
