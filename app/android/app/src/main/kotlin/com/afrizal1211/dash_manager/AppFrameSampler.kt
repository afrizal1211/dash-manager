package com.afrizal1211.dash_manager

import android.os.SystemClock
import android.view.Choreographer

/** Callback cadence in this process. These are not rendered/presented frames. */
internal class AppFrameWindow {
    var rate: Double? = null
        private set
    var intervalMs: Double? = null
        private set
    private var first: Long? = null
    private var previous: Long? = null
    private var intervals = 0

    fun reset() {
        first = null
        previous = null
        intervals = 0
        rate = null
        intervalMs = null
    }

    fun frame(timeNanos: Long): Boolean {
        val last = previous
        if (last == null || timeNanos <= last || timeNanos - last > 5_000_000_000L) {
            reset()
            first = timeNanos
            previous = timeNanos
            return false
        }
        previous = timeNanos
        intervals++
        val elapsed = timeNanos - first!!
        if (elapsed < 1_000_000_000L) return false
        rate = intervals * 1_000_000_000.0 / elapsed
        intervalMs = elapsed / (intervals * 1_000_000.0)
        first = timeNanos
        intervals = 0
        return true
    }
}

/** All methods run on the activity's main thread. No worker or service is used. */
internal class AppFrameSampler {
    private val choreographer by lazy { Choreographer.getInstance() }
    private val window = AppFrameWindow()
    private var requested = false
    private var resumed = false
    private var running = false
    private var readAt: Long? = null
    private val callback = object : Choreographer.FrameCallback {
        override fun doFrame(frameTimeNanos: Long) {
            if (!running) return
            if (window.frame(frameTimeNanos)) readAt = SystemClock.elapsedRealtime()
            if (window.rate == null) readAt = null
            choreographer.postFrameCallback(this)
        }
    }

    fun request(enabled: Boolean) {
        requested = enabled
        update()
    }

    fun resume(enabled: Boolean) {
        resumed = enabled
        update()
    }

    private fun update() {
        val active = requested && resumed
        if (active == running) return
        running = active
        window.reset()
        readAt = null
        if (active) choreographer.postFrameCallback(callback)
        else choreographer.removeFrameCallback(callback)
    }

    fun snapshot(): Map<String, Any?> {
        val age = readAt?.let { SystemClock.elapsedRealtime() - it }
        val fresh = running && age != null && age in 0..3000
        return mapOf(
            "source" to "choreographer_callback",
            "status" to when {
                !running -> "suspended"
                fresh -> "available"
                else -> "warming_up"
            },
            "callbackHz" to if (fresh) window.rate else null,
            "meanIntervalMs" to if (fresh) window.intervalMs else null,
            "ageMs" to age,
        )
    }
}
