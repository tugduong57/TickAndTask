package com.tugduong57.tick_and_task

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import org.json.JSONObject

/**
 * Invisible BAL-safe dispatcher for Collection/ListView row taps inside the
 * "Lịch" and "Hôm nay" home screen widgets.
 *
 * Android 14+ restricts starting Activities from a BroadcastReceiver trampoline.
 * Using this `Theme.NoDisplay` Activity as the `ListView` PendingIntent template
 * lets row clicks open [DayTasksActivity] / [QuickAddActivity] directly while
 * keeping inline `tick` taps instant and completely invisible.
 */
class WidgetRowActionActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        try {
            val raw = intent?.getStringExtra(EXTRA_URI) ?: intent?.dataString
            val uri = raw?.let { Uri.parse(it) } ?: return
            when (uri.host) {
                "tick", "setstatus", "reschedule" -> {
                    WidgetActionReceiver.dispatch(this, uri)
                }
                "daypopup" -> {
                    val date = uri.getQueryParameter("date").orEmpty()
                    val taskId = uri.getQueryParameter("task")
                    val src = uri.getQueryParameter("src") ?: "cal"
                    startActivity(DayTasksActivity.intent(this, date, taskId, src))
                }
                "quicknote" -> {
                    val date = uri.getQueryParameter("date").orEmpty()
                    if (date.isEmpty()) return
                    val prefs = HomeWidgetPlugin.getData(this)
                    val dayObj = CalendarWidgetProvider.findDayObject(
                        parseJson(prefs.getString(CalendarWidgetProvider.DATA_KEY, null)),
                        date,
                    )
                    val label = dayObj?.optString("title").orEmpty().ifBlank { date }
                    val body = if (dayObj != null && !dayObj.isNull("note")) dayObj.optString("note", "") else ""
                    val color = if (dayObj != null && !dayObj.isNull("noteColor")) dayObj.optLong("noteColor").toInt() else null
                    val known = dayObj?.optBoolean("hasData", false) == true
                    val qaUri = Uri.parse("tickandtask://quick").buildUpon()
                        .appendQueryParameter("date", date)
                        .appendQueryParameter("mode", "note")
                        .appendQueryParameter("label", label)
                        .appendQueryParameter("body", body)
                        .appendQueryParameter("known", if (known) "1" else "0")
                        .apply {
                            if (color != null) {
                                appendQueryParameter("color", (color.toLong() and 0xFFFFFFFFL).toString())
                            }
                        }
                        .build()
                    val open = Intent(this, QuickAddActivity::class.java).apply {
                        data = qaUri
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
                    }
                    startActivity(open)
                }
                "openapp" -> {
                    val open = Intent(this, MainActivity::class.java).apply {
                        action = HomeWidgetLaunchIntent.HOME_WIDGET_LAUNCH_ACTION
                        data = Uri.parse(uri.getQueryParameter("target") ?: "tickandtask://today")
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                    }
                    startActivity(open)
                }
            }
        } finally {
            finish()
            suppressTransition()
        }
    }

    @Suppress("DEPRECATION")
    private fun suppressTransition() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            overrideActivityTransition(OVERRIDE_TRANSITION_OPEN, 0, 0)
            overrideActivityTransition(OVERRIDE_TRANSITION_CLOSE, 0, 0)
        } else {
            overridePendingTransition(0, 0)
        }
    }

    private fun parseJson(raw: String?): JSONObject = try {
        JSONObject(raw ?: "{}")
    } catch (_: Exception) {
        JSONObject()
    }

    companion object {
        const val EXTRA_URI = "widget_uri"
    }
}
