package com.kaza.takip

import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * MainActivity extends FlutterFragmentActivity (required by local_auth biometric prompt).
 * Implements MethodChannel `com.kaza.takip/secure_window` for dynamic FLAG_SECURE control.
 *
 * [VARSAYIM] Verify existing MainActivity.kt before merging so no existing channels are lost.
 */
class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val CHANNEL = "com.kaza.takip/secure_window"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Secure by default: prevent screenshots, screen recording, and Recents previews.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setSecure" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: true
                        runOnUiThread {
                            if (enabled) {
                                window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            } else {
                                window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            }
                            result.success(enabled)
                        }
                    }
                    "isSecure" -> {
                        val flags = window.attributes.flags
                        val secured = (flags and WindowManager.LayoutParams.FLAG_SECURE) != 0
                        result.success(secured)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
