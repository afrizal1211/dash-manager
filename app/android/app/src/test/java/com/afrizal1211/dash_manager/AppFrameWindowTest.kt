package com.afrizal1211.dash_manager

import org.junit.Assert.*
import org.junit.Test

class AppFrameWindowTest {
    @Test fun rateCountsIntervalsWithoutCountingTheFirstCallbackAsAFrame() {
        val window = AppFrameWindow()
        assertFalse(window.frame(0))
        assertNull(window.rate)
        for (i in 1L..49L) assertFalse(window.frame(i * 20_000_000))
        assertTrue(window.frame(1_000_000_000))
        assertEquals(50.0, window.rate!!, 0.0001)
        assertEquals(20.0, window.intervalMs!!, 0.0001)
        assertTrue(window.frame(2_000_000_000))
        assertEquals(1.0, window.rate!!, 0.0001)
        assertEquals(1000.0, window.intervalMs!!, 0.0001)
    }

    @Test fun resetClockReversalAndLongGapsRequireANewWindow() {
        val window = AppFrameWindow()
        window.frame(0)
        window.frame(1_000_000_000)
        assertFalse(window.frame(1_000_000_000))
        assertNull(window.rate)
        assertTrue(window.frame(2_000_000_000))
        assertFalse(window.frame(1_500_000_000))
        assertNull(window.rate)
        window.frame(2_500_000_000)
        assertFalse(window.frame(7_500_000_001))
        assertNull(window.intervalMs)
        assertTrue(window.frame(8_500_000_001))
        window.reset()
        assertNull(window.rate)
        assertFalse(window.frame(9_500_000_001))
    }
}
