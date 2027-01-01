package com.afrizal1211.dash_manager

import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import org.json.JSONObject
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/** One serialized foreground heartbeat. Recording stays in the daemon. */
object GamingBridge {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val pending = AtomicBoolean(false)
    @Volatile private var foregroundPackage = ""
    @Volatile private var overlayError: String? = null
    @Volatile private var sentPackage: String? = null
    @Volatile private var sentAt = 0L
    private var metadataPackage: String? = null
    private var metadata: JSONObject? = null
    private var overlayStartedAt = 0L

    fun foreground(context: Context, packageName: String) {
        val app = context.applicationContext
        foregroundPackage = packageName
        if (packageName == sentPackage && SystemClock.elapsedRealtime() - sentAt < 1500) return
        if (!pending.compareAndSet(false, true)) return
        worker.execute {
            val current = foregroundPackage
            sentPackage = current
            sentAt = SystemClock.elapsedRealtime()
            try {
                val payload = describe(app, current)
                val answer = DaemonChannel.exchange("ACTION gaming.foreground $payload")
                val desired = if (answer.startsWith("OK ")) {
                    JSONObject(answer.substring(3)).getBoolean("overlay")
                } else {
                    throw IllegalStateException(answer.removePrefix("ERR "))
                }
                main.post {
                    if (current == foregroundPackage) updateOverlay(app, current, desired)
                }
            } catch (error: Exception) {
                main.post {
                    if (current == foregroundPackage) {
                        updateOverlay(app, current, false)
                        overlayError = error.message ?: "Gaming daemon unavailable"
                    }
                }
            } finally {
                pending.set(false)
                if (current != foregroundPackage) foreground(app, foregroundPackage)
            }
        }
    }

    private fun describe(context: Context, packageName: String): JSONObject {
        if (metadataPackage == packageName) return metadata!!
        val manager = context.packageManager
        val info = runCatching { manager.getApplicationInfo(packageName, 0) }.getOrNull()
        val result = JSONObject()
            .put("package", packageName)
            .put("label", gamingLabel(info?.loadLabel(manager)?.toString() ?: packageName))
            .put("game", info != null && isGame(info))
        metadataPackage = packageName
        metadata = result
        return result
    }

    @Suppress("DEPRECATION")
    fun isGame(info: ApplicationInfo): Boolean =
        info.category == ApplicationInfo.CATEGORY_GAME ||
            info.flags and ApplicationInfo.FLAG_IS_GAME != 0

    fun status(context: Context): Map<String, Any?> = mapOf(
        "connected" to ForegroundDetectorService.connected,
        "overlayAllowed" to OverlayService.canDraw(context),
        "overlayError" to overlayError,
    )

    /** A manual start takes ownership; a manual stop lasts until this app leaves. */
    fun manualOverlay(context: Context, enabled: Boolean) {
        context.getSharedPreferences("dash_manager", Context.MODE_PRIVATE).edit()
            .remove("gaming_overlay_owner")
            .putString("gaming_overlay_blocked", if (enabled) "" else foregroundPackage)
            .apply()
        overlayStartedAt = 0
        overlayError = null
    }

    private fun updateOverlay(context: Context, packageName: String, desired: Boolean) {
        val prefs = context.getSharedPreferences("dash_manager", Context.MODE_PRIVATE)
        val owner = prefs.getString("gaming_overlay_owner", null)?.takeIf(String::isNotEmpty)
        val blocked = prefs.getString("gaming_overlay_blocked", null)?.takeIf(String::isNotEmpty)
        val enabled = OverlayService.isEnabled(context)
        val decision = gamingOverlayDecision(owner, blocked, packageName, desired, enabled)
        if (decision.owner != owner || decision.blocked != blocked) {
            prefs.edit().apply {
                if (decision.owner == null) remove("gaming_overlay_owner")
                else putString("gaming_overlay_owner", decision.owner)
                if (decision.blocked == null) remove("gaming_overlay_blocked")
                else putString("gaming_overlay_blocked", decision.blocked)
            }.apply()
        }
        when (decision.action) {
            GamingOverlayAction.START -> {
                if (!OverlayService.canDraw(context)) {
                    failOverlay(context, packageName, "Overlay permission is required for automatic overlay")
                    return
                }
                OverlayService.remember(context, true)
                if (!OverlayService.apply(context, true)) {
                    failOverlay(context, packageName, "Android refused the automatic overlay service start. Open Dash Manager and start the overlay manually.")
                } else {
                    overlayStartedAt = SystemClock.elapsedRealtime()
                    overlayError = null
                }
            }
            GamingOverlayAction.STOP -> {
                OverlayService.remember(context, false)
                context.stopService(Intent(context, OverlayService::class.java))
                overlayStartedAt = 0
                overlayError = null
            }
            GamingOverlayAction.NONE -> {
                if (!desired) overlayError = null
                if (decision.owner != null && enabled &&
                    SystemClock.elapsedRealtime() - overlayStartedAt > 5000 &&
                    (!OverlayService.isRunning() || !OverlayService.isWindowAttached())) {
                    failOverlay(context, packageName, "Automatic overlay did not attach. Check overlay permission and start it manually.")
                }
            }
        }
    }

    private fun failOverlay(context: Context, packageName: String, message: String) {
        manualOverlay(context, false)
        context.getSharedPreferences("dash_manager", Context.MODE_PRIVATE).edit()
            .putString("gaming_overlay_blocked", packageName).apply()
        OverlayService.remember(context, false)
        context.stopService(Intent(context, OverlayService::class.java))
        overlayError = message
    }
}

/** Bound metadata without splitting a supplementary Unicode character. */
internal fun gamingLabel(value: String): String =
    if (value.codePointCount(0, value.length) > 128) {
        value.substring(0, value.offsetByCodePoints(0, 128))
    } else value

internal enum class GamingOverlayAction { NONE, START, STOP }
internal data class GamingOverlayDecision(
    val owner: String?,
    val blocked: String?,
    val action: GamingOverlayAction,
)

/** Pure ownership rule: automatic leave never stops a manually owned overlay. */
internal fun gamingOverlayDecision(
    owner: String?,
    blocked: String?,
    packageName: String,
    desired: Boolean,
    enabled: Boolean,
): GamingOverlayDecision {
    val currentBlock = blocked?.takeIf { it == packageName }
    if (!desired || packageName.isEmpty()) {
        return GamingOverlayDecision(null, currentBlock,
            if (owner != null) GamingOverlayAction.STOP else GamingOverlayAction.NONE)
    }
    if (owner != null && !enabled) {
        return GamingOverlayDecision(null, packageName, GamingOverlayAction.NONE)
    }
    if (currentBlock != null) return GamingOverlayDecision(null, currentBlock, GamingOverlayAction.NONE)
    if (owner != null) return GamingOverlayDecision(packageName, null, GamingOverlayAction.NONE)
    if (enabled) return GamingOverlayDecision(null, null, GamingOverlayAction.NONE)
    return GamingOverlayDecision(packageName, null, GamingOverlayAction.START)
}
