package com.tugduong57.tick_and_task

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.widget.Toast

/**
 * Receives home screen widget, [WidgetRowActionActivity], [DayTasksActivity],
 * and [QuickAddActivity] background actions.
 *
 * Applies optimistic partial updates synchronously to both widgets before
 * scheduling [WidgetActionWorker]. Marks `_hydrated=1` when target month/day
 * data was already loaded from cache so Dart skips redundant redraws.
 */
class WidgetActionReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        val uri = intent.data ?: return
        handle(context, uri)
    }

    companion object {
        const val ACTION = "com.tugduong57.tick_and_task.WIDGET_ACTION"

        fun handle(context: Context, uri: Uri) {
            val workerUri = if (CalendarWidgetProvider.handlesLocally(uri)) {
                val result = CalendarWidgetProvider.applyLocalAction(context, uri)
                if (result.applied) {
                    uri.buildUpon()
                        .appendQueryParameter("_local", "1")
                        .apply { if (result.hydrated) appendQueryParameter("_hydrated", "1") }
                        .build()
                } else {
                    uri
                }
            } else {
                when (uri.host) {
                    "calrefresh" -> {
                        if (uri.getQueryParameter("sync") == "1") {
                            Toast.makeText(context, "Đang làm mới dữ liệu...", Toast.LENGTH_SHORT).show()
                        }
                    }
                    "tick" -> {
                        CalendarWidgetProvider.applyOptimisticWrite(context, uri)
                        uri.getQueryParameter("id")?.takeIf { it.isNotEmpty() }?.let {
                            TodayWidgetProvider.applyOptimisticTick(context, it)
                        }
                    }
                    "setstatus" -> {
                        CalendarWidgetProvider.applyOptimisticWrite(context, uri)
                        val id = uri.getQueryParameter("id").orEmpty()
                        val status = uri.getQueryParameter("status")
                        if (id.isNotEmpty() && !status.isNullOrEmpty()) {
                            TodayWidgetProvider.applyOptimisticStatus(context, id, status)
                        }
                    }
                    "reschedule" -> {
                        CalendarWidgetProvider.applyOptimisticWrite(context, uri)
                        val id = uri.getQueryParameter("id").orEmpty()
                        val mode = uri.getQueryParameter("mode").orEmpty()
                        if (id.isNotEmpty() && mode.isNotEmpty()) {
                            TodayWidgetProvider.applyOptimisticReschedule(context, id, mode)
                        }
                    }
                    "addtask" -> {
                        CalendarWidgetProvider.applyOptimisticWrite(context, uri)
                        val date = uri.getQueryParameter("date").orEmpty()
                        val title = uri.getQueryParameter("title")?.trim().orEmpty()
                        if (date.isNotEmpty() && title.isNotEmpty()) {
                            TodayWidgetProvider.applyOptimisticAddTask(context, date, title)
                        }
                    }
                    else -> {
                        CalendarWidgetProvider.applyOptimisticWrite(context, uri)
                    }
                }
                uri
            }
            WidgetActionWorker.enqueue(context, workerUri.toString())
        }

        fun pendingIntent(context: Context, uri: Uri): PendingIntent {
            val intent = Intent(context, WidgetActionReceiver::class.java).apply {
                action = ACTION
                data = uri
            }
            return PendingIntent.getBroadcast(
                context,
                uri.toString().hashCode(),
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        fun dispatch(context: Context, uri: Uri) {
            handle(context.applicationContext, uri)
        }
    }
}
