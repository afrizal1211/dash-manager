package com.afrizal1211.dash_manager

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import io.flutter.plugin.common.MethodChannel

/**
 * The overlay's Android side: permission state, the persisted switch, the
 * saved configuration and the foreground service that draws the overlay.
 *
 * `status` never collapses the four different facts into one boolean: the
 * user preference, the overlay permission, whether the service is actually
 * running, and whether its window is attached are reported separately, read
 * from the live service state rather than from the last saved switch.
 * `start` refuses (returning false) when the permission is missing or the
 * service start itself is refused by the system.
 */
object OverlayChannel {
    fun handle(context: Context, call: io.flutter.plugin.common.MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> {
                val config = OverlayService.loadConfig(context)
                result.success(
                    mapOf(
                        "canDraw" to OverlayService.canDraw(context),
                        "enabled" to OverlayService.isEnabled(context),
                        "running" to OverlayService.isRunning(),
                        "windowAttached" to OverlayService.isWindowAttached(),
                        "hidden" to OverlayService.tempHidden,
                        "metrics" to config.metrics.toList(),
                        "config" to config.toMap(),
                        "allMetrics" to OverlayConfig.ALL_METRIC_KEYS,
                    ),
                )
            }
            "start" -> {
                GamingBridge.manualOverlay(context, true)
                if (!OverlayService.canDraw(context)) {
                    OverlayService.remember(context, false)
                    result.success(false)
                    return
                }
                OverlayService.remember(context, true)
                val dispatched = OverlayService.apply(context, true)
                if (!dispatched) {
                    OverlayService.remember(context, false)
                }
                result.success(dispatched)
            }
            "stop" -> {
                GamingBridge.manualOverlay(context, false)
                OverlayService.remember(context, false)
                result.success(OverlayService.apply(context, false))
            }
            "metrics" -> {
                // Legacy coarse picker: mapped onto the granular config so
                // older callers keep working without losing their choice.
                val metrics = call.argument<List<String>>("metrics")?.toSet()
                if (metrics == null) {
                    result.error("bad-argument", "metrics needs a list", null)
                } else {
                    OverlayService.rememberMetrics(context, metrics)
                    result.success(OverlayService.loadConfig(context).metrics.toList())
                }
            }
            "config" -> {
                val raw = call.argument<Map<*, *>>("config")
                if (raw == null) {
                    result.error("bad-argument", "config needs a map", null)
                } else {
                    val config = OverlayConfig.fromMap(raw)
                    OverlayService.saveConfig(context, config)
                    result.success(config.toMap())
                }
            }
            "visible" -> {
                val visible = call.argument<Boolean>("visible") ?: true
                result.success(
                    OverlayService.setTemporarilyHidden(context, !visible).let { !OverlayService.tempHidden },
                )
            }
            "permission" -> {
                // The system dialog is the user's decision, so the app only
                // opens it; the switch is read again when the app resumes.
                context.startActivity(
                    Intent(
                        Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                        Uri.parse("package:" + context.packageName),
                    ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                )
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }
}
