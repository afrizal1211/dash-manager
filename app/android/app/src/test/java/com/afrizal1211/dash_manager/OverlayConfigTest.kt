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
