package com.connotes.connotes_app

import android.content.Context
import android.net.wifi.WifiManager
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var multicastLock: WifiManager.MulticastLock? = null

    companion object {
        private const val WAKELOCK_CHANNEL = "connotes/wakelock"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        try {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            multicastLock = wifi?.createMulticastLock("connotes_sync_multicast")?.apply {
                setReferenceCounted(true)
                acquire()
            }
        } catch (_: Exception) {}
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WAKELOCK_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "enable" -> {
                    try {
                        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("WAKELOCK_ERROR", "Failed to enable FLAG_KEEP_SCREEN_ON: ${e.message}", null)
                    }
                }
                "disable" -> {
                    try {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("WAKELOCK_ERROR", "Failed to clear FLAG_KEEP_SCREEN_ON: ${e.message}", null)
                    }
                }
                "toggle" -> {
                    try {
                        val shouldEnable = when (val args = call.arguments) {
                            is Boolean -> args
                            is Map<*, *> -> (args["enable"] as? Boolean) ?: false
                            else -> false
                        }
                        if (shouldEnable) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("WAKELOCK_ERROR", "Failed to toggle FLAG_KEEP_SCREEN_ON: ${e.message}", null)
                    }
                }
                "isEnabled" -> {
                    try {
                        val flags = window.attributes.flags
                        val isKeepOn = (flags and WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) != 0
                        result.success(isKeepOn)
                    } catch (e: Exception) {
                        result.error("WAKELOCK_ERROR", "Failed to inspect FLAG_KEEP_SCREEN_ON: ${e.message}", null)
                    }
                }
                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    override fun onDestroy() {
        try {
            multicastLock?.release()
        } catch (_: Exception) {}
        super.onDestroy()
    }
}
