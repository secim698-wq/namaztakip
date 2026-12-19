package com.kaza.takip

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

class KazaWidgetProvider : AppWidgetProvider() {
    companion object {
        const val ACTION_QUICK_COMPLETE = "com.kaza.takip.ACTION_QUICK_COMPLETE"
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (appWidgetId in appWidgetIds) {
            updateAppWidget(context, appWidgetManager, appWidgetId)
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_QUICK_COMPLETE) {
            val prefs = context.getSharedPreferences(MainActivity.PREFS_NAME, Context.MODE_PRIVATE)
            if (prefs.getBoolean(MainActivity.KEY_PRIVACY_LOCKED, false)) {
                return
            }
            val nextDay = prefs.getInt(MainActivity.KEY_NEXT_DAY, 1)
            val completed = prefs.getInt(MainActivity.KEY_COMPLETED_DAYS, 0)
            val total = prefs.getInt(MainActivity.KEY_TOTAL_DAYS, 667).coerceAtLeast(1)
            val remaining = (prefs.getInt(MainActivity.KEY_REMAINING_DAYS, total) - 1).coerceAtLeast(0)
            val existingPending = prefs.getString(MainActivity.KEY_PENDING_DAYS, "") ?: ""
            val updatedPending = if (existingPending.isBlank()) {
                nextDay.toString()
            } else {
                "$existingPending,$nextDay"
            }
            val nextCompleted = (completed + 1).coerceAtMost(total)
            val nextPercent = ((nextCompleted * 100.0) / total).toInt().coerceIn(0, 100)

            prefs.edit()
                .putString(MainActivity.KEY_PENDING_DAYS, updatedPending)
                .putInt(MainActivity.KEY_COMPLETED_DAYS, nextCompleted)
                .putInt(MainActivity.KEY_REMAINING_DAYS, remaining)
                .putInt(MainActivity.KEY_NEXT_DAY, (nextDay + 1).coerceAtMost(total))
                .putInt(MainActivity.KEY_PERCENT, nextPercent)
                .apply()

            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, KazaWidgetProvider::class.java))
            onUpdate(context, manager, ids)
        }
    }

    private fun updateAppWidget(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int
    ) {
        val prefs = context.getSharedPreferences(MainActivity.PREFS_NAME, Context.MODE_PRIVATE)
        val title = prefs.getString(MainActivity.KEY_TITLE, "Kaza Takip") ?: "Kaza Takip"
        val completed = prefs.getInt(MainActivity.KEY_COMPLETED_DAYS, 0)
        val total = prefs.getInt(MainActivity.KEY_TOTAL_DAYS, 667)
        val nextDay = prefs.getInt(MainActivity.KEY_NEXT_DAY, 1)
        val percent = prefs.getInt(MainActivity.KEY_PERCENT, 0)
        val streak = prefs.getInt(MainActivity.KEY_STREAK_DAYS, 0)

        val privacyLocked = prefs.getBoolean(MainActivity.KEY_PRIVACY_LOCKED, false)
        val views = RemoteViews(context.packageName, R.layout.kaza_widget)

        val launchIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val launchPending = PendingIntent.getActivity(
            context,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        views.setOnClickPendingIntent(R.id.widget_root, launchPending)

        if (privacyLocked) {
            views.setTextViewText(R.id.widget_title, "Günlük Notlar")
            views.setTextViewText(R.id.widget_subtitle, "İçeriği görmek için kilidi açın")
            views.setProgressBar(R.id.widget_progress, 100, 0, false)
            views.setTextViewText(R.id.widget_complete_btn, "Uygulamayı Aç")
            views.setOnClickPendingIntent(R.id.widget_complete_btn, launchPending)
        } else {
            views.setTextViewText(R.id.widget_title, title)
            views.setTextViewText(R.id.widget_subtitle, "$completed / $total gün · %$percent · Seri $streak")
            views.setProgressBar(R.id.widget_progress, 100, percent, false)
            views.setTextViewText(R.id.widget_complete_btn, "Gün $nextDay Seti Tamamla")

            val quickIntent = Intent(context, KazaWidgetProvider::class.java).apply {
                action = ACTION_QUICK_COMPLETE
            }
            val quickPending = PendingIntent.getBroadcast(
                context,
                1,
                quickIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_complete_btn, quickPending)
        }

        appWidgetManager.updateAppWidget(appWidgetId, views)
    }
}
