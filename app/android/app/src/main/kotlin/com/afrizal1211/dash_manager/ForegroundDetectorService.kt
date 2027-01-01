package com.afrizal1211.dash_manager

import android.accessibilityservice.AccessibilityService
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.util.Log
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityWindowInfo
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.lang.ref.WeakReference

/**
 * Reports the foreground package to the daemon and, while the app is open,
 * to the Flutter layer. It never reads window text or any user content: only
 * the package name of the focused application window.
 *
 * The daemon is told directly over its socket, so per-app profiles keep
 * switching while Dash Manager is closed. The daemon authenticates this
 * process by UID, exactly like the Flutter transport.
 */
class ForegroundDetectorService : AccessibilityService() {
    private val gamingHandler = Handler(Looper.getMainLooper())
    private var gamingConnected = false
    private val gamingHeartbeat = object : Runnable {
        override fun run() {
            if (!gamingConnected) return
            reportGamingForeground()
            gamingHandler.postDelayed(this, 2000)
        }
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        connected = true
        gamingConnected = true
        instance = WeakReference(this)
        gamingHandler.removeCallbacks(gamingHeartbeat)
        gamingHandler.post(gamingHeartbeat)
    }

    override fun onDestroy() {
        connected = false
        gamingConnected = false
        instance = null
        gamingHandler.removeCallbacksAndMessages(null)
        GamingBridge.foreground(this, "")
        super.onDestroy()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        val type = event?.eventType ?: return
        if (type != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED &&
            type != AccessibilityEvent.TYPE_WINDOWS_CHANGED) return
        // Game assistants and toasts emit events under their own package
        // while the game keeps focus. Read only the focused app's package;
        // never inspect node text or traverse its children.
        val window = windows.firstOrNull {
            it.isFocused && it.type == AccessibilityWindowInfo.TYPE_APPLICATION
        } ?: return
        val root = window.root ?: return
        val packageName = try {
            root.packageName?.toString()
        } finally {
            root.recycle()
        } ?: return
        if (packageName.isEmpty()) return
        Companion.publish(packageName)
        reportGamingForeground()
    }

    private fun reportGamingForeground() {
        if (!gamingConnected) {
            GamingBridge.foreground(this, "")
            return
        }
        val interactive = getSystemService(PowerManager::class.java)?.isInteractive == true
        val window = if (interactive) windows.firstOrNull {
            it.isFocused && it.type == AccessibilityWindowInfo.TYPE_APPLICATION
        } else null
        val root = window?.root
        val packageName = try {
            root?.packageName?.toString().orEmpty()
        } finally {
            root?.recycle()
        }
        GamingBridge.foreground(this, packageName)
    }

    override fun onInterrupt() {
        GamingBridge.foreground(this, "")
    }

    companion object {
        private var instance: WeakReference<ForegroundDetectorService>? = null

        fun refreshGaming() {
            val service = instance?.get() ?: return
            service.gamingHandler.post { service.reportGamingForeground() }
        }

        @Volatile
        var connected = false

        @Volatile
        var listener: ((String) -> Unit)? = null

        @Volatile
        var lastPackage: String? = null

        // One worker: socket calls block and must stay off the main thread,
        // and a slow answer must not queue up a second identical request.
        private val worker: ExecutorService = Executors.newSingleThreadExecutor()

        @Volatile
        private var lastSent: String? = null

        fun publish(packageName: String) {
            if (Log.isLoggable("DashForeground", Log.DEBUG)) {
                Log.d("DashForeground", "Foreground event: $packageName")
            }
            lastPackage = packageName
            if (packageName == lastSent) return
            lastSent = packageName
            worker.execute {
                val answer = DaemonChannel.exchange("ACTION app.foreground $packageName")
                if (answer.startsWith("ERR ")) {
                    Log.w("DashForeground", "Profile activation failed: $answer")
                    // Let the next event retry instead of suppressing it.
                    if (lastSent == packageName) lastSent = null
                }
                // Publish after the daemon replies so Flutter reads the new state.
                listener?.invoke(packageName)
            }
        }
    }
}
