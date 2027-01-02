package com.afrizal1211.dash_manager

import android.accessibilityservice.AccessibilityServiceInfo
import android.content.ComponentName
import android.content.Intent
import android.provider.Settings
import android.view.accessibility.AccessibilityManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val appsWorker = Executors.newSingleThreadExecutor()
    private val gaming by lazy { GamingChannel(this, appsWorker) }
    private var foregroundSink: EventChannel.EventSink? = null
    private val appFrames = AppFrameSampler()
  private val prefs by lazy { getSharedPreferences("dash_manager", MODE_PRIVATE) }
    private val foregroundListener: (String) -> Unit = { packageName ->
        runOnUiThread { foregroundSink?.success(packageName) }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "dash_manager/app_frames")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> { appFrames.request(true); result.success(null) }
                    "stop" -> { appFrames.request(false); result.success(null) }
                    "read" -> result.success(appFrames.snapshot())
                    else -> result.notImplemented()
                }
            }

        MethodChannel(messenger, "dash_manager/daemon")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "exchange" -> {
                        val line = call.argument<String>("line")
                        if (line == null) {
                            result.error("bad-argument", "exchange needs a line", null)
                        } else {
                            // The socket blocks; keep it off the UI thread.
                            Thread {
                                val answer = DaemonChannel.exchange(line)
                                runOnUiThread { result.success(answer) }
                            }.start()
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(messenger, "dash_manager/colors")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "read" -> result.success(SystemColorsChannel.read(this))
                    "write" -> {
                        val setting = call.argument<String>("setting")
                        val value = call.argument<String>("value")
                        if (setting == null) {
                            result.error("bad-argument", "write needs a setting", null)
                        } else {
                            val written = try {
                                SystemColorsChannel.write(this, setting, value)
                            } catch (error: SecurityException) {
                                result.error(
                                    "denied",
                                    "WRITE_SECURE_SETTINGS is not granted to this app",
                                    null,
                                )
                                return@setMethodCallHandler
                            }
                            result.success(written)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(messenger, "dash_manager/apps")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "list", "identity" -> {
                        val packageName = call.argument<String>("package")
                        if (call.method == "identity" && packageName.isNullOrBlank()) {
                            result.error("bad-argument", "identity needs a package", null)
                        } else {
                            appsWorker.execute {
                                try {
                                    val value = if (call.method == "list") {
                                        AppsChannel.list(this)
                                    } else {
                                        AppsChannel.identity(this, packageName!!)
                                    }
                                    runOnUiThread { result.success(value) }
                                } catch (error: Exception) {
                                    runOnUiThread {
                                        result.error("apps-unavailable", error.message, null)
                                    }
                                }
                            }
                        }
                    }
                    "detectionStatus" -> {
                        val manager = getSystemService(AccessibilityManager::class.java)
                        val target = ComponentName(this, ForegroundDetectorService::class.java)
                        val enabled = manager.getEnabledAccessibilityServiceList(
                            AccessibilityServiceInfo.FEEDBACK_ALL_MASK,
                        ).any {
                            val service = it.resolveInfo.serviceInfo
                            ComponentName(service.packageName, service.name) == target
                        }
                        result.success(mapOf(
                            "enabled" to enabled,
                            "connected" to (enabled && ForegroundDetectorService.connected),
                        ))
                    }
                    "accessibilitySettings" -> {
                        try {
                            startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                            result.success(null)
                        } catch (error: Exception) {
                            result.error("settings-unavailable", error.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(messenger, "dash_manager/prefs")
            .setMethodCallHandler { call, result ->
                val key = call.argument<String>("key")
                when (call.method) {
                    "get" -> result.success(if (key == null) null else prefs.getString(key, null))
                    "set" -> {
                        val value = call.argument<String>("value")
                        if (key == null) {
                            result.error("bad-argument", "set needs a key", null)
                        } else {
                            prefs.edit().putString(key, value).apply()
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(messenger, "dash_manager/appearance")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "palette" -> result.success(AppAppearanceChannel.palette(this))
                    else -> result.notImplemented()
                }
            }

        MethodChannel(messenger, "dash_manager/overlay")
            .setMethodCallHandler { call, result ->
                OverlayChannel.handle(this, call, result)
            }

        MethodChannel(messenger, "dash_manager/gaming")
            .setMethodCallHandler { call, result -> gaming.handle(call, result) }

        EventChannel(messenger, "dash_manager/foreground")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    foregroundSink = events
                    ForegroundDetectorService.listener = foregroundListener
                    ForegroundDetectorService.lastPackage?.let(events::success)
                }

                override fun onCancel(arguments: Any?) {
                    ForegroundDetectorService.listener = null
                    foregroundSink = null
                }
            })
    }

    @Deprecated("Android activity result compatibility")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (!gaming.activityResult(requestCode, resultCode, data)) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        appFrames.request(false)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onResume() {
        super.onResume()
        appFrames.resume(true)
    }

    override fun onPause() {
        appFrames.resume(false)
        super.onPause()
    }

    override fun onDestroy() {
        appFrames.request(false)
        gaming.destroy()
        appsWorker.shutdown()
        ForegroundDetectorService.listener = null
        foregroundSink = null
        super.onDestroy()
    }
}
