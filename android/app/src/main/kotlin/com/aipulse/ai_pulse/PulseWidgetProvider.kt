package com.aipulse.ai_pulse

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Color
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONArray
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

class PulseWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.pulse_widget)
            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
            val pending = PendingIntent.getActivity(
                context,
                0,
                launch,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_root, pending)

            val raw = widgetData.getString("ai_pulse_profiles", "[]") ?: "[]"
            val profiles = try { JSONArray(raw) } catch (_: Exception) { JSONArray() }
            val rowIds = listOf(R.id.profile_row_1, R.id.profile_row_2, R.id.profile_row_3, R.id.profile_row_4)
            val names = listOf(R.id.profile_name_1, R.id.profile_name_2, R.id.profile_name_3, R.id.profile_name_4)
            val metrics = listOf(R.id.profile_metric_1, R.id.profile_metric_2, R.id.profile_metric_3, R.id.profile_metric_4)
            val progress = listOf(R.id.profile_progress_1, R.id.profile_progress_2, R.id.profile_progress_3, R.id.profile_progress_4)
            val resets = listOf(R.id.profile_reset_1, R.id.profile_reset_2, R.id.profile_reset_3, R.id.profile_reset_4)

            for (index in 0 until 4) {
                if (index >= profiles.length()) {
                    views.setViewVisibility(rowIds[index], View.GONE)
                    continue
                }
                val profile = profiles.getJSONObject(index)
                val ratio = if (profile.isNull("ratio")) null else profile.getDouble("ratio")
                val status = profile.optString("status")
                val color = when {
                    status == "error" || (ratio != null && ratio > .85) -> Color.rgb(255, 107, 122)
                    ratio != null && ratio >= .60 -> Color.rgb(255, 200, 87)
                    else -> Color.rgb(99, 230, 190)
                }
                views.setViewVisibility(rowIds[index], View.VISIBLE)
                views.setTextViewText(names[index], profile.optString("name"))
                views.setTextColor(names[index], color)
                views.setTextViewText(metrics[index], profile.optString("metric"))
                views.setProgressBar(progress[index], 100, ((ratio ?: 0.0) * 100).toInt().coerceIn(0, 100), false)
                val resetAt = profile.optString("resetAt")
                views.setTextViewText(resets[index], formatReset(resetAt))
            }
            views.setViewVisibility(
                R.id.widget_empty,
                if (profiles.length() == 0) View.VISIBLE else View.GONE,
            )
            appWidgetManager.updateAppWidget(id, views)
        }
    }

    private fun formatReset(value: String): String {
        if (value.isBlank()) return "No reset scheduled"
        return try {
            val instant = Instant.parse(value)
            val local = instant.atZone(ZoneId.systemDefault())
            "Reset " + local.format(DateTimeFormatter.ofPattern("MMM d, HH:mm"))
        } catch (_: Exception) {
            "Reset time unavailable"
        }
    }
}
