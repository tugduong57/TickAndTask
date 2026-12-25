package com.tugduong57.tick_and_task

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.os.Build
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import java.util.Locale

/**
 * "Hôm nay" home screen widget with the same anti-bounce architecture as
 * [CalendarWidgetProvider]: fixed header/footer heights, scrollable `ListView`
 * for all tasks today, minimal-diff `partiallyUpdateAppWidget()`, and native
 * detail popup (`DayTasksActivity`) without opening the app.
 */
class TodayWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val data = readEffectiveJson(context, widgetData)
        pushToWidgets(context, appWidgetManager, appWidgetIds, widgetData, data, forceFull = false)
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        val editor = HomeWidgetPlugin.getData(context).edit()
        for (id in appWidgetIds) {
            editor.remove(layoutKey(id))
            editor.remove(snapKey(id))
        }
        editor.apply()
    }

    private fun listTemplatePendingIntent(context: Context): PendingIntent {
        val intent = Intent(context, WidgetRowActionActivity::class.java)
        return PendingIntent.getActivity(
            context,
            LIST_TEMPLATE_REQ_CODE,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE,
        )
    }

    private fun buildFull(
        context: Context,
        widgetId: Int,
        data: JSONObject,
    ): Pair<RemoteViews, JSONObject> {
        val views = RemoteViews(context.packageName, R.layout.today_widget)
        val title = data.optString("title", "Hôm nay")
        val summary = data.optString("summary", "")
        val date = data.optString("date", todayKey())

        views.setTextViewText(R.id.widget_title, title)
        views.setTextViewText(R.id.widget_summary, summary)
        val detailPi = DayTasksActivity.pendingIntent(context, date, src = "today")
        views.setOnClickPendingIntent(R.id.widget_header, detailPi)
        views.setOnClickPendingIntent(R.id.widget_btn_detail, detailPi)
        views.setOnClickPendingIntent(
            R.id.widget_refresh,
            WidgetActionReceiver.pendingIntent(context, Uri.parse("tickandtask://calrefresh?sync=1")),
        )
        val addPi = QuickAddActivity.pendingIntent(
            context,
            date = date,
            label = "Hôm nay",
            note = false,
            body = "",
            color = null,
            known = true,
        )
        views.setOnClickPendingIntent(R.id.widget_add, addPi)
        views.setOnClickPendingIntent(R.id.widget_btn_add, addPi)

        views.setPendingIntentTemplate(R.id.widget_list, listTemplatePendingIntent(context))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            views.setRemoteAdapter(R.id.widget_list, TodayWidgetItems.buildCollectionItems(context, data))
        } else {
            val svcIntent = Intent(context, TodayListService::class.java).apply {
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
                setData(Uri.parse(toUri(Intent.URI_INTENT_SCHEME)))
            }
            @Suppress("DEPRECATION")
            views.setRemoteAdapter(R.id.widget_list, svcIntent)
        }

        val snap = JSONObject()
            .put("title", title)
            .put("summary", summary)
            .put("date", date)
            .put("listSig", listSignature(data))
        return views to snap
    }

    private fun buildPartialDiff(
        context: Context,
        data: JSONObject,
        prevSnap: JSONObject,
    ): Pair<RemoteViews, JSONObject>? {
        val partial = RemoteViews(context.packageName, R.layout.today_widget)
        var touched = false

        val title = data.optString("title", "Hôm nay")
        val summary = data.optString("summary", "")
        val date = data.optString("date", todayKey())
        val listSig = listSignature(data)

        if (prevSnap.optString("title") != title) {
            partial.setTextViewText(R.id.widget_title, title)
            touched = true
        }
        if (prevSnap.optString("summary") != summary) {
            partial.setTextViewText(R.id.widget_summary, summary)
            touched = true
        }
        if (prevSnap.optString("date") != date) {
            val detailPi = DayTasksActivity.pendingIntent(context, date, src = "today")
            partial.setOnClickPendingIntent(R.id.widget_header, detailPi)
            partial.setOnClickPendingIntent(R.id.widget_btn_detail, detailPi)
            val addPi = QuickAddActivity.pendingIntent(
                context,
                date = date,
                label = "Hôm nay",
                note = false,
                body = "",
                color = null,
                known = true,
            )
            partial.setOnClickPendingIntent(R.id.widget_add, addPi)
            partial.setOnClickPendingIntent(R.id.widget_btn_add, addPi)
            touched = true
        }
        if (prevSnap.optString("listSig") != listSig) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                partial.setRemoteAdapter(R.id.widget_list, TodayWidgetItems.buildCollectionItems(context, data))
            }
            touched = true
        }

        val snap = JSONObject()
            .put("title", title)
            .put("summary", summary)
            .put("date", date)
            .put("listSig", listSig)
        return if (touched) (partial to snap) else null
    }

    private fun listSignature(data: JSONObject): String {
        val sb = StringBuilder()
        sb.append(data.optString("date")).append('|').append(data.optString("empty"))
        val tasks = data.optJSONArray("tasks")
        if (tasks != null) {
            for (i in 0 until tasks.length()) {
                val t = tasks.optJSONObject(i) ?: continue
                sb.append(';').append(t.optString("id"))
                    .append(',').append(t.optInt("kind", CalendarWidgetProvider.KIND_OPEN))
                    .append(',').append(t.optString("title"))
                    .append(',').append(t.optString("meta"))
                    .append(',').append(t.optBoolean("overdue", false))
                    .append(',').append(t.optString("note", "").isNotBlank())
            }
        }
        return sb.toString().hashCode().toString() + ":" + (tasks?.length() ?: 0)
    }

    companion object {
        const val DATA_KEY = "today_json"
        private const val LAYOUT_VERSION = "v2"
        private const val LIST_TEMPLATE_REQ_CODE = 5353
        private const val LEGACY_ROWS = 5

        private fun layoutKey(id: Int) = "today_layout_$id"
        private fun snapKey(id: Int) = "today_snap_$id"

        fun todayKey(): String {
            val today = Calendar.getInstance()
            return String.format(
                Locale.US,
                "%04d-%02d-%02d",
                today.get(Calendar.YEAR),
                today.get(Calendar.MONTH) + 1,
                today.get(Calendar.DAY_OF_MONTH),
            )
        }

        fun readEffectiveJson(
            context: Context,
            prefs: SharedPreferences = HomeWidgetPlugin.getData(context),
        ): JSONObject {
            val raw = prefs.getString(DATA_KEY, null)
            if (!raw.isNullOrBlank()) {
                try {
                    val obj = JSONObject(raw)
                    if (obj.has("tasks")) return obj
                } catch (_: Exception) {
                }
            }
            // Smooth fallback to legacy flat keys until Dart writes `today_json`.
            val date = todayKey()
            val count = prefs.getInt("count", 0).coerceAtMost(LEGACY_ROWS)
            val tasks = JSONArray()
            for (i in 0 until count) {
                val id = prefs.getString("id_$i", null).orEmpty()
                if (id.isEmpty()) continue
                val overdue = prefs.getBoolean("overdue_$i", false)
                val ticked = prefs.getBoolean("ticked_$i", false)
                tasks.put(
                    JSONObject()
                        .put("id", id)
                        .put("date", date)
                        .put("title", prefs.getString("title_$i", "").orEmpty())
                        .put("meta", prefs.getString("meta_$i", "").orEmpty())
                        .put("overdue", overdue)
                        .put("status", if (ticked) "success" else "open")
                        .put(
                            "kind",
                            when {
                                ticked -> CalendarWidgetProvider.KIND_SUCCESS
                                overdue -> CalendarWidgetProvider.KIND_OVERDUE
                                else -> CalendarWidgetProvider.KIND_OPEN
                            },
                        ),
                )
            }
            return JSONObject()
                .put("date", date)
                .put("title", prefs.getString("title", "Hôm nay") ?: "Hôm nay")
                .put("summary", prefs.getString("summary", "") ?: "")
                .put("empty", prefs.getString("empty", "Không còn việc nào hôm nay") ?: "Không còn việc nào hôm nay")
                .put("tasks", tasks)
        }

        private fun pushToWidgets(
            context: Context,
            manager: AppWidgetManager,
            ids: IntArray,
            prefs: SharedPreferences,
            data: JSONObject,
            forceFull: Boolean,
        ) {
            if (ids.isEmpty()) return
            val provider = TodayWidgetProvider()
            var editor: SharedPreferences.Editor? = null
            for (id in ids) {
                val prevVer = prefs.getString(layoutKey(id), null)
                val prevSnap = prefs.getString(snapKey(id), null)?.let {
                    try {
                        JSONObject(it)
                    } catch (_: Exception) {
                        null
                    }
                }?.takeIf { it.has("listSig") }

                if (forceFull || prevVer != LAYOUT_VERSION || prevSnap == null) {
                    val (views, snap) = provider.buildFull(context, id, data)
                    manager.updateAppWidget(id, views)
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
                        @Suppress("DEPRECATION")
                        manager.notifyAppWidgetViewDataChanged(id, R.id.widget_list)
                    }
                    if (editor == null) editor = prefs.edit()
                    editor.putString(layoutKey(id), LAYOUT_VERSION)
                    editor.putString(snapKey(id), snap.toString())
                } else {
                    val oldSig = prevSnap.optString("listSig")
                    val diff = provider.buildPartialDiff(context, data, prevSnap)
                    if (diff != null) {
                        val (partial, snap) = diff
                        manager.partiallyUpdateAppWidget(id, partial)
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S &&
                            oldSig != snap.optString("listSig")
                        ) {
                            @Suppress("DEPRECATION")
                            manager.notifyAppWidgetViewDataChanged(id, R.id.widget_list)
                        }
                        if (editor == null) editor = prefs.edit()
                        editor.putString(snapKey(id), snap.toString())
                    }
                }
            }
            editor?.commit()
        }

        @Synchronized
        fun applyOptimisticTick(context: Context, taskId: String): Boolean =
            applyOptimisticStatus(context, taskId, targetStatus = null)

        @Synchronized
        fun applyOptimisticStatus(context: Context, taskId: String, targetStatus: String?): Boolean {
            val prefs = HomeWidgetPlugin.getData(context)
            val data = readEffectiveJson(context, prefs)
            val tasks = data.optJSONArray("tasks") ?: return false
            var changed = false
            for (i in 0 until tasks.length()) {
                val t = tasks.optJSONObject(i) ?: continue
                if (t.optString("id") == taskId) {
                    val oldKind = t.optInt("kind", CalendarWidgetProvider.KIND_OPEN)
                    val (newKind, newStatus) = if (targetStatus == null) {
                        if (oldKind == CalendarWidgetProvider.KIND_OPEN || oldKind == CalendarWidgetProvider.KIND_OVERDUE) {
                            CalendarWidgetProvider.KIND_SUCCESS to "success"
                        } else {
                            CalendarWidgetProvider.KIND_OPEN to "open"
                        }
                    } else {
                        when (targetStatus) {
                            "success" -> CalendarWidgetProvider.KIND_SUCCESS to "success"
                            "failed" -> CalendarWidgetProvider.KIND_FAILED to "failed"
                            "pass" -> CalendarWidgetProvider.KIND_PASS to "pass"
                            else -> CalendarWidgetProvider.KIND_OPEN to "open"
                        }
                    }
                    t.put("kind", newKind)
                    t.put("status", newStatus)
                    changed = true
                }
            }
            if (!changed) return false
            prefs.edit().putString(DATA_KEY, data.toString()).commit()
            redrawAll(context, prefs, data)
            return true
        }

        @Synchronized
        fun applyOptimisticReschedule(context: Context, taskId: String, mode: String): Boolean {
            if (mode !in setOf("tomorrow", "week", "clear")) return false
            val prefs = HomeWidgetPlugin.getData(context)
            val data = readEffectiveJson(context, prefs)
            val tasks = data.optJSONArray("tasks") ?: return false
            val kept = JSONArray()
            var removed = false
            for (i in 0 until tasks.length()) {
                val t = tasks.optJSONObject(i) ?: continue
                if (t.optString("id") == taskId) removed = true else kept.put(t)
            }
            if (!removed) return false
            data.put("tasks", kept)
            prefs.edit().putString(DATA_KEY, data.toString()).commit()
            redrawAll(context, prefs, data)
            return true
        }

        @Synchronized
        fun applyOptimisticAddTask(context: Context, date: String, title: String): Boolean {
            if (date != todayKey()) return false
            val prefs = HomeWidgetPlugin.getData(context)
            val data = readEffectiveJson(context, prefs)
            val tasks = data.optJSONArray("tasks") ?: JSONArray().also { data.put("tasks", it) }
            tasks.put(
                JSONObject()
                    .put("id", "tmp_${System.currentTimeMillis()}")
                    .put("date", date)
                    .put("title", title)
                    .put("meta", "")
                    .put("overdue", false)
                    .put("status", "open")
                    .put("kind", CalendarWidgetProvider.KIND_OPEN),
            )
            prefs.edit().putString(DATA_KEY, data.toString()).commit()
            redrawAll(context, prefs, data)
            return true
        }

        private fun redrawAll(context: Context, prefs: SharedPreferences, data: JSONObject) {
            val manager = AppWidgetManager.getInstance(context.applicationContext)
            val ids = manager.getAppWidgetIds(ComponentName(context, TodayWidgetProvider::class.java))
            pushToWidgets(context, manager, ids, prefs, data, forceFull = false)
        }
    }
}
