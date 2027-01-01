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
