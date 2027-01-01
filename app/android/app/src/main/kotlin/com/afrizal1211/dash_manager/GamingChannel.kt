package com.afrizal1211.dash_manager

import android.app.Activity
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService

/** Android application metadata, launches, and user-selected JSON exports. */
class GamingChannel(private val activity: Activity, private val worker: ExecutorService) {
    companion object { private const val EXPORT_REQUEST = 9071 }
    private val main = Handler(Looper.getMainLooper())
    private var exportResult: MethodChannel.Result? = null
    private var exportJson: String? = null

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "apps" -> background(result) {
                val manager = activity.packageManager
                manager.getInstalledApplications(0).mapNotNull { info ->
                    if (manager.getLaunchIntentForPackage(info.packageName) == null) null
                    else mapOf(
                        "package" to info.packageName,
                        "label" to gamingLabel(info.loadLabel(manager).toString()),
                        "game" to GamingBridge.isGame(info),
                        "system" to (info.flags and ApplicationInfo.FLAG_SYSTEM != 0),
                    )
                }.sortedBy { (it["label"] as String).lowercase() }
            }
            "status" -> result.success(GamingBridge.status(activity))
            "refresh" -> {
                ForegroundDetectorService.refreshGaming()
                result.success(null)
            }
            "launch" -> {
                val packageName = call.argument<String>("package")
                if (packageName.isNullOrBlank() || packageName.length > 256 ||
                    !packageName.matches(Regex("[A-Za-z0-9_.]+"))) {
                    result.error("bad-argument", "launch needs a package name", null)
                    return
                }
                val record = call.argument<Boolean>("record") ?: false
                worker.execute {
                    try {
                        val intent = activity.packageManager.getLaunchIntentForPackage(packageName)
                            ?: throw IllegalStateException("Application cannot be launched")
                        if (record) {
                            check(ForegroundDetectorService.connected) {
                                "Enable foreground detection before launching a recording"
                            }
                            val answer = DaemonChannel.exchange("ACTION gaming.arm $packageName")
                            check(answer.startsWith("OK ")) { answer.removePrefix("ERR ") }
                        }
                        main.post {
                            try {
                                activity.startActivity(intent)
                                result.success(true)
                            } catch (error: Exception) {
                                worker.execute {
                                    if (record) DaemonChannel.exchange("ACTION gaming.stop")
                                    main.post { result.error("launch-failed", error.message, null) }
                                }
                            }
                        }
                    } catch (error: Exception) {
                        main.post { result.error("launch-failed", error.message, null) }
                    }
                }
            }
            "export" -> {
                val json = call.argument<String>("json")
                val name = call.argument<String>("name") ?: "dash-gaming.json"
                if (json == null || json.length > 16 * 1024 * 1024 ||
                    name.length > 120 || !name.matches(Regex("[A-Za-z0-9_.-]+[.]json"))) {
                    result.error("bad-argument", "export needs JSON and a safe .json filename", null)
                    return
                }
                if (exportResult != null) {
                    result.error("export-busy", "Finish the current export first", null)
                    return
                }
                exportResult = result
                exportJson = json
                try {
                    activity.startActivityForResult(
                        Intent(Intent.ACTION_CREATE_DOCUMENT)
                            .addCategory(Intent.CATEGORY_OPENABLE)
                            .setType("application/json")
                            .putExtra(Intent.EXTRA_TITLE, name),
                        EXPORT_REQUEST,
                    )
                } catch (error: Exception) {
                    exportResult = null
                    exportJson = null
                    result.error("export-unavailable", error.message, null)
                }
            }
            else -> result.notImplemented()
        }
    }

    fun activityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != EXPORT_REQUEST) return false
        val result = exportResult ?: return true
        val json = exportJson!!
        exportResult = null
        exportJson = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(false)
        } else {
            background(result) {
                val stream = activity.contentResolver.openOutputStream(uri, "wt")
                    ?: throw IllegalStateException("Cannot open the selected document")
                stream.use { it.write(json.toByteArray(Charsets.UTF_8)) }
                true
            }
        }
        return true
    }

    fun destroy() {
        exportResult?.error("export-cancelled", "Activity closed before export completed", null)
        exportResult = null
        exportJson = null
    }

    private fun background(result: MethodChannel.Result, action: () -> Any?) {
        worker.execute {
            try {
                val value = action()
                main.post { result.success(value) }
            } catch (error: Exception) {
                main.post { result.error("gaming-unavailable", error.message, null) }
            }
        }
    }
}
