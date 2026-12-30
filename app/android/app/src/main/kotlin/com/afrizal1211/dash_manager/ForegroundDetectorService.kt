package com.afrizal1211.dash_manager

import android.accessibilityservice.AccessibilityService
import android.view.accessibility.AccessibilityEvent

/**
 * Reports the foreground package to the Flutter layer. It never reads window
 * text or any user content: only the package name of the window that changed.
 */
class ForegroundDetectorService : AccessibilityService() {
    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        val type = event?.eventType ?: return
        if (type != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return
        val packageName = event.packageName?.toString() ?: return
        if (packageName.isEmpty()) return
        Companion.publish(packageName)
    }

    override fun onInterrupt() = Unit

    companion object {
        @Volatile
        var listener: ((String) -> Unit)? = null

        @Volatile
        var lastPackage: String? = null

        fun publish(packageName: String) {
            lastPackage = packageName
            listener?.invoke(packageName)
        }
    }
}
