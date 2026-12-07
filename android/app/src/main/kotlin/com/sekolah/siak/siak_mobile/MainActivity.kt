package com.sekolah.siak.siak_mobile

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CBT_SECURITY_CHANNEL = "com.sekolah.siak/cbt_security"
    }

    private var cbtSecurityChannel: MethodChannel? = null
    private var examSecurityActive: Boolean = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        cbtSecurityChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CBT_SECURITY_CHANNEL
        )
        cbtSecurityChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "enableSecureExamMode" -> {
                    val pinScreen = call.argument<Boolean>("pinScreen") ?: false
                    examSecurityActive = true
                    runOnUiThread {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        if (pinScreen && Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                            try {
                                if (!isLockTaskCurrentlyActive()) {
                                    startLockTask()
                                }
                            } catch (_: Exception) {
                                // Beberapa perangkat membatasi lock task otomatis; tetap aktifkan FLAG_SECURE
                            }
                        }
                    }
                    result.success(true)
                }

                "disableSecureExamMode" -> {
                    examSecurityActive = false
                    runOnUiThread {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                            try {
                                if (isLockTaskCurrentlyActive()) {
                                    stopLockTask()
                                }
                            } catch (_: Exception) {}
                        }
                    }
                    result.success(true)
                }

                "requestScreenPinning" -> {
                    var pinned = false
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                        runOnUiThread {
                            try {
                                if (!isLockTaskCurrentlyActive()) {
                                    startLockTask()
                                }
                            } catch (_: Exception) {}
                        }
                        pinned = true
                    }
                    result.success(pinned)
                }

                "isInMultiWindowMode" -> {
                    val multi = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                        isInMultiWindowMode
                    } else {
                        false
                    }
                    result.success(multi)
                }

                "isLockTaskActive" -> {
                    result.success(isLockTaskCurrentlyActive())
                }

                "getDeviceInfo" -> {
                    val isTablet = resources.configuration.smallestScreenWidthDp >= 600
                    val info = hashMapOf<String, Any>(
                        "manufacturer" to (Build.MANUFACTURER ?: ""),
                        "brand" to (Build.BRAND ?: ""),
                        "model" to (Build.MODEL ?: ""),
                        "device" to (Build.DEVICE ?: ""),
                        "androidVersion" to (Build.VERSION.RELEASE ?: ""),
                        "sdkInt" to Build.VERSION.SDK_INT,
                        "isTablet" to isTablet
                    )
                    result.success(info)
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun isLockTaskCurrentlyActive(): Boolean {
        val am = getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager ?: return false
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            am.lockTaskModeState != ActivityManager.LOCK_TASK_MODE_NONE
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            @Suppress("DEPRECATION")
            am.isInLockTaskMode
        } else {
            false
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (examSecurityActive) {
            cbtSecurityChannel?.invokeMethod(
                if (hasFocus) "onFocusGained" else "onFocusLost",
                null
            )
        }
    }

    override fun onMultiWindowModeChanged(isInMultiWindowMode: Boolean) {
        super.onMultiWindowModeChanged(isInMultiWindowMode)
        if (examSecurityActive) {
            cbtSecurityChannel?.invokeMethod(
                "onMultiWindowChanged",
                mapOf("isInMultiWindowMode" to isInMultiWindowMode)
            )
        }
    }
}
