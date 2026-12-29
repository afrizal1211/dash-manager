package com.afrizal1211.dash_manager

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dash_manager/daemon")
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
    }
}
