package com.afrizal1211.dash_manager

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class GamingOverlayPolicyTest {
    @Test fun labelsKeepWholeUnicodeCharactersWithinTheMetadataLimit() {
        val supplementary = String(Character.toChars(0x1F600))
        val prefix = "a".repeat(127)
        assertEquals(prefix + supplementary, gamingLabel(prefix + supplementary + "z"))
        assertEquals("Dash Manager", gamingLabel("Dash Manager"))
        assertEquals(128, gamingLabel(supplementary.repeat(129)).codePointCount(0, 256))
    }

    @Test fun defaultsDoNotStartAnOverlay() {
        val result = gamingOverlayDecision(null, null, "com.game", false, false)
        assertEquals(GamingOverlayAction.NONE, result.action)
        assertNull(result.owner)
    }

    @Test fun anEligibleGameStartsAndOwnsItsOverlay() {
        val result = gamingOverlayDecision(null, null, "com.game", true, false)
        assertEquals(GamingOverlayAction.START, result.action)
        assertEquals("com.game", result.owner)
    }

    @Test fun leavingAGameStopsOnlyAnAutomaticOverlay() {
        assertEquals(GamingOverlayAction.STOP,
            gamingOverlayDecision("com.game", null, "com.home", false, true).action)
        assertEquals(GamingOverlayAction.NONE,
            gamingOverlayDecision(null, null, "com.home", false, true).action)
    }

    @Test fun manualStopIsRespectedUntilThePackageLeaves() {
        val stopped = gamingOverlayDecision("com.game", null, "com.game", true, false)
        assertEquals(GamingOverlayAction.NONE, stopped.action)
        assertEquals("com.game", stopped.blocked)
        val same = gamingOverlayDecision(null, stopped.blocked, "com.game", true, false)
        assertEquals(GamingOverlayAction.NONE, same.action)
        val left = gamingOverlayDecision(null, stopped.blocked, "com.home", false, false)
        assertNull(left.blocked)
        assertEquals(GamingOverlayAction.START,
            gamingOverlayDecision(null, left.blocked, "com.game", true, false).action)
    }

    @Test fun anExistingManualOverlayIsNeverTakenOver() {
        val result = gamingOverlayDecision(null, null, "com.game", true, true)
        assertNull(result.owner)
        assertEquals(GamingOverlayAction.NONE, result.action)
    }

    @Test fun switchingEligibleGamesKeepsTheSameOverlay() {
        val result = gamingOverlayDecision("com.first", null, "com.second", true, true)
        assertEquals("com.second", result.owner)
        assertEquals(GamingOverlayAction.NONE, result.action)
    }
}
