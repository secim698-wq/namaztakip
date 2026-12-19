package com.kaza.takip

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val CHANNEL = "com.kaza.takip/quick_actions"
        const val PREFS_NAME = "kaza_widget_prefs"
        const val KEY_TITLE = "title"
        const val KEY_COMPLETED_DAYS = "completed_days"
        const val KEY_TOTAL_DAYS = "total_days"
        const val KEY_REMAINING_DAYS = "remaining_days"
        const val KEY_TODAY_PRAYERS = "today_prayers"
        const val KEY_DAILY_GOAL_PRAYERS = "daily_goal_prayers"
        const val KEY_NEXT_DAY = "next_day"
        const val KEY_STREAK_DAYS = "streak_days"
        const val KEY_PERCENT = "percent"
        const val KEY_ACCENT_HEX = "accent_hex"
        const val KEY_PENDING_DAYS = "pending_complete_days"
        const val KEY_SECURE_WINDOW = "secure_window_enabled"
        const val KEY_PRIVACY_LOCKED = "privacy_locked"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        if (prefs.getBoolean(KEY_SECURE_WINDOW, true)) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    private fun applySecureFlag(enabled: Boolean) {
        runOnUiThread {
            if (enabled) {
                window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                when (call.method) {
                    "updateWidget" -> {
                        val secureEnabled = call.argument<Boolean>("secureWindowEnabled") ?: true
                        val editor = prefs.edit()
                        editor.putString(KEY_TITLE, call.argument<String>("title") ?: "Kaza Takip")
                        editor.putInt(KEY_COMPLETED_DAYS, call.argument<Int>("completedDays") ?: 0)
                        editor.putInt(KEY_TOTAL_DAYS, call.argument<Int>("totalDays") ?: 667)
                        editor.putInt(KEY_REMAINING_DAYS, call.argument<Int>("remainingDays") ?: 667)
                        editor.putInt(KEY_TODAY_PRAYERS, call.argument<Int>("todayPrayers") ?: 0)
                        editor.putInt(KEY_DAILY_GOAL_PRAYERS, call.argument<Int>("dailyGoalPrayers") ?: 15)
                        editor.putInt(KEY_NEXT_DAY, call.argument<Int>("nextDay") ?: 1)
                        editor.putInt(KEY_STREAK_DAYS, call.argument<Int>("streakDays") ?: 0)
                        editor.putInt(KEY_PERCENT, call.argument<Int>("percent") ?: 0)
                        editor.putLong(KEY_ACCENT_HEX, (call.argument<Number>("accentHex") ?: 0xFF881337L).toLong())
                        editor.putBoolean(KEY_SECURE_WINDOW, secureEnabled)
                        editor.putBoolean(
                            KEY_PRIVACY_LOCKED,
                            call.argument<Boolean>("privacyLocked") ?: false
                        )
                        editor.apply()

                        applySecureFlag(secureEnabled)

                        val manager = AppWidgetManager.getInstance(this)
                        val component = ComponentName(this, KazaWidgetProvider::class.java)
                        val ids = manager.getAppWidgetIds(component)
                        if (ids.isNotEmpty()) {
                            val intent = Intent(this, KazaWidgetProvider::class.java).apply {
                                action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
                                putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
                            }
                            sendBroadcast(intent)
                        }
                        result.success(true)
                    }
                    "setSecureWindow" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: true
                        prefs.edit().putBoolean(KEY_SECURE_WINDOW, enabled).apply()
                        applySecureFlag(enabled)
                        result.success(true)
                    }
                    "consumePendingCompletions" -> {
                        val raw = prefs.getString(KEY_PENDING_DAYS, "") ?: ""
                        prefs.edit().remove(KEY_PENDING_DAYS).apply()
                        val parsed = raw
                            .split(",")
                            .mapNotNull { it.trim().toIntOrNull() }
                            .filter { it > 0 }
                        result.success(parsed)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
