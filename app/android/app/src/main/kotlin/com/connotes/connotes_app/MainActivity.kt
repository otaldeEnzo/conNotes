package com.connotes.connotes_app

import android.content.Context
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.view.Display
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var multicastLock: WifiManager.MulticastLock? = null
    private var nativeInkChannel: NativeInkChannel? = null

    companion object {
        private const val WAKELOCK_CHANNEL = "connotes/wakelock"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        requestHighRefreshRate()
        try {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            multicastLock = wifi?.createMulticastLock("connotes_sync_multicast")?.apply {
                setReferenceCounted(true)
            }
        } catch (_: Exception) {}
    }

    override fun onStart() {
        super.onStart()
        try {
            if (multicastLock?.isHeld == false) {
                multicastLock?.acquire()
            }
        } catch (_: Exception) {}
    }

    override fun onResume() {
        super.onResume()
        requestHighRefreshRate()
    }

    override fun onStop() {
        try {
            if (multicastLock?.isHeld == true) {
                multicastLock?.release()
            }
        } catch (_: Exception) {}
        super.onStop()
    }

    private fun requestHighRefreshRate() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            val activeDisplay: Display? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                display
            } else {
                @Suppress("DEPRECATION")
                windowManager.defaultDisplay
            }
            val currentMode = activeDisplay?.mode ?: return
            val bestMode = activeDisplay.supportedModes
                .filter {
                    it.physicalWidth == currentMode.physicalWidth &&
                        it.physicalHeight == currentMode.physicalHeight
                }
                .maxByOrNull { it.refreshRate }
            if (bestMode != null && window.attributes.preferredDisplayModeId != bestMode.modeId) {
                val params = window.attributes
                params.preferredDisplayModeId = bestMode.modeId
                window.attributes = params
            }
        } catch (_: Exception) {}
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        nativeInkChannel = NativeInkChannel(flutterEngine.dartExecutor.binaryMessenger)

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
        nativeInkChannel?.dispose()
        nativeInkChannel = null
        try {
            if (multicastLock?.isHeld == true) {
                multicastLock?.release()
            }
        } catch (_: Exception) {}
        super.onDestroy()
    }
}
