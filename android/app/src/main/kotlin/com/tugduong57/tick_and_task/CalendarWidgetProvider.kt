package com.tugduong57.tick_and_task

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.LruCache
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import java.util.Locale

/**
 * "Lịch" home screen widget with 4 height-tiered vertical layouts (4, 5, 6, 7 rows).
 *
 * Anti-bounce design for HyperOS/Android launchers:
 * - Zero `View.GONE` toggling anywhere in the widget layout (`INVISIBLE` inside
 *   fixed-size slots keeps `requestLayout()` from rippling to `AppWidgetHostView`).
 * - Zero `minHeight` on `cal_grid` so the grid never forces the host view taller.
 * - Strictly fixed-height `cal_bottom_panel` hosting a scrollable `ListView`
 *   (`RemoteCollectionItems` on API 31+, `CalendarListService` fallback below).
 * - Minimal-diff `partiallyUpdateAppWidget()` using a per-widget render snapshot
 *   and digest check so redundant background refreshes skip updating entirely.
 */
class CalendarWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val today = Calendar.getInstance()
        val todayKey = formatDateKey(today)
        var json = parseJson(widgetData.getString(DATA_KEY, null))
        val cells = json.optJSONArray("cells")
        val jsonToday = json.optString("today", "").ifEmpty { findTodayInCells(json) }

        if (cells == null || cells.length() < CELLS || (jsonToday.isNotEmpty() && jsonToday != todayKey)) {
            val mondayFirst = readMondayFirst(context)
            val state = CalendarState(
                monthYear = today.get(Calendar.YEAR),
                month0 = today.get(Calendar.MONTH),
                selected = cloneDate(today),
                atMs = System.currentTimeMillis(),
            )
            saveState(widgetData, state)
            val mergedCache = mergeDayCache(json)
            json = buildFallbackMonthJson(
                monthYear = state.monthYear,
                month0 = state.month0,
                selected = state.selected,
                today = today,
                mondayFirst = mondayFirst,
                dayCache = mergedCache,
            )
            widgetData.edit().putString(DATA_KEY, json.toString()).commit()
            WidgetActionWorker.enqueue(context, "tickandtask://calrefresh")
        } else if (!json.has("days") || !json.has("cache")) {
            WidgetActionWorker.enqueue(context, "tickandtask://calrefresh")
        }

        pushToWidgets(context, appWidgetManager, appWidgetIds, widgetData, json, forceFull = false)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        val widgetData = HomeWidgetPlugin.getData(context)
        val json = parseJson(widgetData.getString(DATA_KEY, null))
        if (!json.has("cells")) return
        val tier = tierForOptions(context, newOptions)
        val prevTier = widgetData.getString(tierKey(appWidgetId), null)
        // Skip redundant full re-inflation when HyperOS fires options changed with same tier.
        if (prevTier == tierTag(tier)) return
        pushToWidgets(context, appWidgetManager, intArrayOf(appWidgetId), widgetData, json, forceFull = true)
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        val editor = HomeWidgetPlugin.getData(context).edit()
        for (id in appWidgetIds) {
            editor.remove(tierKey(id))
            editor.remove(snapKey(id))
        }
        editor.apply()
    }

    private fun background(context: Context, uri: String) =
        WidgetActionReceiver.pendingIntent(context, Uri.parse(uri))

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
        tier: WidgetTier,
    ): Pair<RemoteViews, JSONObject> {
        val views = RemoteViews(context.packageName, tier.layoutRes)
        val snap = JSONObject()
        val ink = context.getColor(R.color.widget_ink)
        val closed = context.getColor(R.color.widget_closed)
        val onToday = context.getColor(R.color.widget_on_today)
        val todayKey = data.optString("today", formatDateKey(Calendar.getInstance()))
        val shownMonth = data.optString("month", todayKey.take(7))
        val isOtherMonth = shownMonth.isNotEmpty() && shownMonth != todayKey.take(7)
        val title = data.optString("title", "Lịch")

        // Header.
        views.setTextViewText(R.id.cal_title, title)
        views.setOnClickPendingIntent(R.id.cal_title, background(context, "tickandtask://caltoday"))
        views.setViewVisibility(R.id.cal_today_btn, if (isOtherMonth) View.VISIBLE else View.INVISIBLE)
        views.setOnClickPendingIntent(R.id.cal_today_btn, background(context, "tickandtask://caltoday"))
        views.setOnClickPendingIntent(R.id.cal_prev, background(context, "tickandtask://calmonth?shift=-1"))
        views.setOnClickPendingIntent(R.id.cal_next, background(context, "tickandtask://calmonth?shift=1"))
        views.setOnClickPendingIntent(R.id.cal_refresh, background(context, "tickandtask://calrefresh?sync=1"))

        snap.put("title", title)
        snap.put("otherMonth", isOtherMonth)

        val weekdays = data.optJSONArray("weekdays") ?: JSONArray()
        val wdArr = JSONArray()
        for (d in 0 until 7) {
            val wLabel = weekdays.optString(d, "")
            views.setTextViewText(WEEKDAY_IDS[d], wLabel)
            wdArr.put(wLabel)
        }
        snap.put("wd", wdArr)

        // 42 cells (6 full rows).
        val cells = data.optJSONArray("cells") ?: JSONArray()
        val cellSnaps = JSONArray()
        for (i in 0 until CELLS) {
            val cell = cells.optJSONObject(i)
            val ids = CELL_IDS[i]
            val fp = bindCell(context, views, ids, cell, tier, ink, closed, onToday)
            cellSnaps.put(fp)
        }
        snap.put("cells", cellSnaps)

        // Fixed bottom panel header + actions + scrollable ListView.
        val day = data.optJSONObject("day") ?: JSONObject()
        val date = day.optString("date", "")
        val dayTitle = day.optString("title", "")
        val hasNote = !day.isNull("noteColor")
        val noteBody = if (day.isNull("note")) "" else day.optString("note", "")
        val noteColor = if (hasNote) argb(day, "noteColor") else null
        val hasData = day.optBoolean("hasData", data.has("days"))

        bindDayChrome(context, views, date, dayTitle, hasNote, noteBody, noteColor, hasData)

        views.setPendingIntentTemplate(R.id.cal_list, listTemplatePendingIntent(context))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            views.setRemoteAdapter(R.id.cal_list, CalendarWidgetItems.buildCollectionItems(context, day))
        } else {
            val svcIntent = Intent(context, CalendarListService::class.java).apply {
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
                setData(Uri.parse(toUri(Intent.URI_INTENT_SCHEME)))
            }
            @Suppress("DEPRECATION")
            views.setRemoteAdapter(R.id.cal_list, svcIntent)
        }

        val listSig = dayListSignature(day)
        snap.put("date", date)
        snap.put("dayTitle", dayTitle)
        snap.put("hasNote", hasNote)
        snap.put("noteSig", "${noteColor ?: ""}|$noteBody|$hasData")
        snap.put("listSig", listSig)
        return views to snap
    }

    /**
     * Builds a minimal partial `RemoteViews` containing ONLY views that differ
     * from [prevSnap]. Returns `null` when nothing visually changed.
     */
    private fun buildPartialDiff(
        context: Context,
        data: JSONObject,
        tier: WidgetTier,
        prevSnap: JSONObject,
    ): Pair<RemoteViews, JSONObject>? {
        val partial = RemoteViews(context.packageName, tier.layoutRes)
        val snap = JSONObject()
        var touched = false

        val ink = context.getColor(R.color.widget_ink)
        val closed = context.getColor(R.color.widget_closed)
        val onToday = context.getColor(R.color.widget_on_today)
        val todayKey = data.optString("today", formatDateKey(Calendar.getInstance()))
        val shownMonth = data.optString("month", todayKey.take(7))
        val isOtherMonth = shownMonth.isNotEmpty() && shownMonth != todayKey.take(7)
        val title = data.optString("title", "Lịch")

        if (prevSnap.optString("title") != title) {
            partial.setTextViewText(R.id.cal_title, title)
            touched = true
        }
        if (prevSnap.optBoolean("otherMonth") != isOtherMonth) {
            partial.setViewVisibility(R.id.cal_today_btn, if (isOtherMonth) View.VISIBLE else View.INVISIBLE)
            touched = true
        }
        snap.put("title", title)
        snap.put("otherMonth", isOtherMonth)

        val weekdays = data.optJSONArray("weekdays") ?: JSONArray()
        val prevWd = prevSnap.optJSONArray("wd")
        val wdArr = JSONArray()
        for (d in 0 until 7) {
            val wLabel = weekdays.optString(d, "")
            if (prevWd?.optString(d) != wLabel) {
                partial.setTextViewText(WEEKDAY_IDS[d], wLabel)
                touched = true
            }
            wdArr.put(wLabel)
        }
        snap.put("wd", wdArr)

        val cells = data.optJSONArray("cells") ?: JSONArray()
        val prevCells = prevSnap.optJSONArray("cells")
        val cellSnaps = JSONArray()
        for (i in 0 until CELLS) {
            val cell = cells.optJSONObject(i)
            val fp = cellFingerprint(cell)
            cellSnaps.put(fp)
            if (prevCells?.optString(i) != fp) {
                bindCell(context, partial, CELL_IDS[i], cell, tier, ink, closed, onToday)
                touched = true
            }
        }
        snap.put("cells", cellSnaps)

        val day = data.optJSONObject("day") ?: JSONObject()
        val date = day.optString("date", "")
        val dayTitle = day.optString("title", "")
        val hasNote = !day.isNull("noteColor")
        val noteBody = if (day.isNull("note")) "" else day.optString("note", "")
        val noteColor = if (hasNote) argb(day, "noteColor") else null
        val hasData = day.optBoolean("hasData", data.has("days"))
        val noteSig = "${noteColor ?: ""}|$noteBody|$hasData"

        if (prevSnap.optString("date") != date ||
            prevSnap.optString("dayTitle") != dayTitle ||
            prevSnap.optBoolean("hasNote") != hasNote ||
            prevSnap.optString("noteSig") != noteSig
        ) {
            bindDayChrome(context, partial, date, dayTitle, hasNote, noteBody, noteColor, hasData)
            touched = true
        }
        snap.put("date", date)
        snap.put("dayTitle", dayTitle)
        snap.put("hasNote", hasNote)
        snap.put("noteSig", noteSig)

        val listSig = dayListSignature(day)
        val listChanged = prevSnap.optString("listSig") != listSig
        snap.put("listSig", listSig)

        if (listChanged) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                partial.setRemoteAdapter(R.id.cal_list, CalendarWidgetItems.buildCollectionItems(context, day))
            }
            touched = true
        }

        return if (touched) (partial to snap) else null
    }

    private fun bindDayChrome(
        context: Context,
        views: RemoteViews,
        date: String,
        dayTitle: String,
        hasNote: Boolean,
        noteBody: String,
        noteColor: Int?,
        hasData: Boolean,
    ) {
        views.setTextViewText(R.id.cal_day_title, dayTitle)
        val popupPi = DayTasksActivity.pendingIntent(context, date, src = "cal")
        views.setOnClickPendingIntent(R.id.cal_day_row, popupPi)
        views.setOnClickPendingIntent(R.id.cal_open, popupPi)

        val addIntent = QuickAddActivity.pendingIntent(
            context,
            date = date,
            label = dayTitle,
            note = false,
            body = "",
            color = null,
            known = hasData,
        )
        val noteIntent = QuickAddActivity.pendingIntent(
            context,
            date = date,
            label = dayTitle,
            note = true,
            body = noteBody,
            color = noteColor,
            known = hasData,
        )
        views.setOnClickPendingIntent(R.id.cal_add, addIntent)
        views.setOnClickPendingIntent(R.id.cal_btn_add, addIntent)
        views.setTextViewText(R.id.cal_btn_note, if (hasNote) "Sửa Note" else "+ Note ngày")
        views.setOnClickPendingIntent(R.id.cal_btn_note, noteIntent)
    }

    private fun bindCell(
        context: Context,
        views: RemoteViews,
        ids: IntArray,
        cell: JSONObject?,
        tier: WidgetTier,
        ink: Int,
        closed: Int,
        onToday: Int,
    ): String {
        if (cell == null) {
            views.setViewVisibility(ids[0], View.INVISIBLE)
            views.setTextViewText(ids[1], "")
            views.setInt(ids[1], "setBackgroundResource", 0)
            views.setViewVisibility(ids[2], View.INVISIBLE)
            views.setViewVisibility(ids[3], View.INVISIBLE)
            views.setViewVisibility(ids[4], View.INVISIBLE)
            return "empty"
        }
        views.setViewVisibility(ids[0], View.VISIBLE)
        val date = cell.optString("date")
        val num = cell.optInt("n")
        val inMonth = cell.optBoolean("in", true)
        val isToday = cell.optBoolean("today", false)
        val isSelected = cell.optBoolean("sel", false)
        val hasNote = !cell.isNull("ring")
        val noteColor = if (hasNote) argb(cell, "ring") else 0
        val segs = readCellSegs(cell)
        val segTotal = segs[0] + segs[1] + segs[2] + segs[3]

        views.setTextViewText(ids[1], num.toString())
        views.setTextColor(
            ids[1],
            when {
                isToday -> onToday
                !inMonth -> closed
                else -> ink
            },
        )
        views.setInt(
            ids[1],
            "setBackgroundResource",
            when {
                isToday && isSelected -> R.drawable.cal_today_selected
                isToday -> R.drawable.cal_today
                isSelected -> R.drawable.cal_selected
                else -> 0
            },
        )

        // Outer segmented circular ring = Task count & status breakdown.
        // Clockwise from 12 o'clock: Success(green), Overdue/Failed(red), Pass(gray), Open(blue).
        if (segTotal <= 0) {
            views.setViewVisibility(ids[2], View.INVISIBLE)
        } else {
            views.setViewVisibility(ids[2], View.VISIBLE)
            views.setImageViewBitmap(ids[2], segmentedRingBitmap(context, tier, segs))
        }

        // Top-right haloed color dot = Note ngày (completely separate from Task ring).
        if (!hasNote) {
            views.setViewVisibility(ids[3], View.INVISIBLE)
        } else {
            views.setViewVisibility(ids[3], View.VISIBLE)
            views.setInt(ids[4], "setColorFilter", noteColor)
        }

        views.setOnClickPendingIntent(
            ids[0],
            background(context, "tickandtask://calday?date=$date"),
        )
        return cellFingerprint(cell)
    }

    private fun cellFingerprint(cell: JSONObject?): String {
        if (cell == null) return "empty"
        val ring = if (cell.isNull("ring")) "" else cell.optLong("ring").toString()
        val segs = readCellSegs(cell)
        return "${cell.optString("date")}|${cell.optInt("n")}|${cell.optBoolean("in", true)}|" +
            "${cell.optBoolean("today", false)}|${cell.optBoolean("sel", false)}|" +
            "$ring|${segs[0]},${segs[1]},${segs[2]},${segs[3]}"
    }

    private fun dayListSignature(day: JSONObject): String {
        val sb = StringBuilder()
        sb.append(day.optString("date")).append('|')
            .append(if (day.isNull("noteColor")) "" else day.optLong("noteColor")).append('|')
            .append(if (day.isNull("note")) "" else day.optString("note")).append('|')
            .append(day.optInt("more", 0)).append('|')
            .append(day.optString("empty"))
        val tasks = day.optJSONArray("tasks")
        if (tasks != null) {
            for (i in 0 until tasks.length()) {
                val t = tasks.optJSONObject(i) ?: continue
                sb.append(';').append(t.optString("id"))
                    .append(',').append(t.optInt("kind", KIND_OPEN))
                    .append(',').append(t.optString("title"))
                    .append(',').append(t.optString("meta"))
                    .append(',').append(t.optString("note", "").isNotBlank())
            }
        }
        return sb.toString().hashCode().toString() + ":" + (tasks?.length() ?: 0)
    }

    /** ARGB written by Dart as a positive number above Int.MAX_VALUE. */
    private fun argb(obj: JSONObject, key: String): Int = obj.optLong(key).toInt()

    private data class CalendarState(
        val monthYear: Int,
        val month0: Int,
        val selected: Calendar,
        val atMs: Long,
    )

    enum class WidgetTier(
        val key: String,
        val layoutRes: Int,
        val cellDp: Int,
        val ringStrokeDp: Float,
    ) {
        R4("4r", R.layout.calendar_widget_4r, 20, 1.8f),
        R5("5r", R.layout.calendar_widget_5r, 26, 2.0f),
        R6("6r", R.layout.calendar_widget_6r, 29, 2.2f),
        R7("7r", R.layout.calendar_widget_7r, 32, 2.4f),
    }

    data class LocalActionResult(
        val applied: Boolean,
        val hydrated: Boolean,
    )

    companion object {
        const val STATE_KEY = "cal_state"
        const val DATA_KEY = "cal_json"
        const val CELLS = 42
        const val MAX_TASK_ROWS = 50
        const val MAX_RING_SEGMENTS = 16

        private const val LAYOUT_VERSION = "v5"
        private const val LIST_TEMPLATE_REQ_CODE = 4242
        private const val STALE_MS = 3_600_000L
        private const val FLUTTER_PREFS = "FlutterSharedPreferences"

        // DotKind in lib/domain/task_rules.dart, by index.
        const val KIND_OVERDUE = 0
        const val KIND_OPEN = 1
        const val KIND_FAILED = 2
        const val KIND_SUCCESS = 3
        const val KIND_PASS = 4

        private val WEEKDAY_SHORT = arrayOf("T2", "T3", "T4", "T5", "T6", "T7", "CN")

        private val RING_CACHE = LruCache<String, Bitmap>(128)

        val WEEKDAY_IDS = intArrayOf(
            R.id.wd_0, R.id.wd_1, R.id.wd_2, R.id.wd_3, R.id.wd_4, R.id.wd_5, R.id.wd_6,
        )

        /** Per day cell: container, number, segmented Task ring, Note halo, Note dot. */
        val CELL_IDS: Array<IntArray> = arrayOf(
            intArrayOf(R.id.cell_0, R.id.num_0, R.id.ring_0, R.id.note_0, R.id.note_dot_0),
            intArrayOf(R.id.cell_1, R.id.num_1, R.id.ring_1, R.id.note_1, R.id.note_dot_1),
            intArrayOf(R.id.cell_2, R.id.num_2, R.id.ring_2, R.id.note_2, R.id.note_dot_2),
            intArrayOf(R.id.cell_3, R.id.num_3, R.id.ring_3, R.id.note_3, R.id.note_dot_3),
            intArrayOf(R.id.cell_4, R.id.num_4, R.id.ring_4, R.id.note_4, R.id.note_dot_4),
            intArrayOf(R.id.cell_5, R.id.num_5, R.id.ring_5, R.id.note_5, R.id.note_dot_5),
            intArrayOf(R.id.cell_6, R.id.num_6, R.id.ring_6, R.id.note_6, R.id.note_dot_6),
            intArrayOf(R.id.cell_7, R.id.num_7, R.id.ring_7, R.id.note_7, R.id.note_dot_7),
            intArrayOf(R.id.cell_8, R.id.num_8, R.id.ring_8, R.id.note_8, R.id.note_dot_8),
            intArrayOf(R.id.cell_9, R.id.num_9, R.id.ring_9, R.id.note_9, R.id.note_dot_9),
            intArrayOf(R.id.cell_10, R.id.num_10, R.id.ring_10, R.id.note_10, R.id.note_dot_10),
            intArrayOf(R.id.cell_11, R.id.num_11, R.id.ring_11, R.id.note_11, R.id.note_dot_11),
            intArrayOf(R.id.cell_12, R.id.num_12, R.id.ring_12, R.id.note_12, R.id.note_dot_12),
            intArrayOf(R.id.cell_13, R.id.num_13, R.id.ring_13, R.id.note_13, R.id.note_dot_13),
            intArrayOf(R.id.cell_14, R.id.num_14, R.id.ring_14, R.id.note_14, R.id.note_dot_14),
            intArrayOf(R.id.cell_15, R.id.num_15, R.id.ring_15, R.id.note_15, R.id.note_dot_15),
            intArrayOf(R.id.cell_16, R.id.num_16, R.id.ring_16, R.id.note_16, R.id.note_dot_16),
            intArrayOf(R.id.cell_17, R.id.num_17, R.id.ring_17, R.id.note_17, R.id.note_dot_17),
            intArrayOf(R.id.cell_18, R.id.num_18, R.id.ring_18, R.id.note_18, R.id.note_dot_18),
            intArrayOf(R.id.cell_19, R.id.num_19, R.id.ring_19, R.id.note_19, R.id.note_dot_19),
            intArrayOf(R.id.cell_20, R.id.num_20, R.id.ring_20, R.id.note_20, R.id.note_dot_20),
            intArrayOf(R.id.cell_21, R.id.num_21, R.id.ring_21, R.id.note_21, R.id.note_dot_21),
            intArrayOf(R.id.cell_22, R.id.num_22, R.id.ring_22, R.id.note_22, R.id.note_dot_22),
            intArrayOf(R.id.cell_23, R.id.num_23, R.id.ring_23, R.id.note_23, R.id.note_dot_23),
            intArrayOf(R.id.cell_24, R.id.num_24, R.id.ring_24, R.id.note_24, R.id.note_dot_24),
            intArrayOf(R.id.cell_25, R.id.num_25, R.id.ring_25, R.id.note_25, R.id.note_dot_25),
            intArrayOf(R.id.cell_26, R.id.num_26, R.id.ring_26, R.id.note_26, R.id.note_dot_26),
            intArrayOf(R.id.cell_27, R.id.num_27, R.id.ring_27, R.id.note_27, R.id.note_dot_27),
            intArrayOf(R.id.cell_28, R.id.num_28, R.id.ring_28, R.id.note_28, R.id.note_dot_28),
            intArrayOf(R.id.cell_29, R.id.num_29, R.id.ring_29, R.id.note_29, R.id.note_dot_29),
            intArrayOf(R.id.cell_30, R.id.num_30, R.id.ring_30, R.id.note_30, R.id.note_dot_30),
            intArrayOf(R.id.cell_31, R.id.num_31, R.id.ring_31, R.id.note_31, R.id.note_dot_31),
            intArrayOf(R.id.cell_32, R.id.num_32, R.id.ring_32, R.id.note_32, R.id.note_dot_32),
            intArrayOf(R.id.cell_33, R.id.num_33, R.id.ring_33, R.id.note_33, R.id.note_dot_33),
            intArrayOf(R.id.cell_34, R.id.num_34, R.id.ring_34, R.id.note_34, R.id.note_dot_34),
            intArrayOf(R.id.cell_35, R.id.num_35, R.id.ring_35, R.id.note_35, R.id.note_dot_35),
            intArrayOf(R.id.cell_36, R.id.num_36, R.id.ring_36, R.id.note_36, R.id.note_dot_36),
            intArrayOf(R.id.cell_37, R.id.num_37, R.id.ring_37, R.id.note_37, R.id.note_dot_37),
            intArrayOf(R.id.cell_38, R.id.num_38, R.id.ring_38, R.id.note_38, R.id.note_dot_38),
            intArrayOf(R.id.cell_39, R.id.num_39, R.id.ring_39, R.id.note_39, R.id.note_dot_39),
            intArrayOf(R.id.cell_40, R.id.num_40, R.id.ring_40, R.id.note_40, R.id.note_dot_40),
            intArrayOf(R.id.cell_41, R.id.num_41, R.id.ring_41, R.id.note_41, R.id.note_dot_41),
        )

        fun tickDrawable(kind: Int): Int = when (kind) {
            KIND_OVERDUE -> R.drawable.widget_tick_overdue
            KIND_SUCCESS -> R.drawable.widget_tick_success
            KIND_FAILED -> R.drawable.widget_tick_failed
            KIND_PASS -> R.drawable.widget_tick_pass
            else -> R.drawable.widget_tick
        }

        fun dotDrawable(kind: Int): Int = when (kind) {
            KIND_OVERDUE, KIND_FAILED -> R.drawable.cal_dot_overdue
            KIND_SUCCESS -> R.drawable.cal_dot_success
            KIND_PASS -> R.drawable.cal_dot_pass
            else -> R.drawable.cal_dot_open
        }

        /**
         * Reads `[success, red, gray, open]` segment counts from a cell or day JSON object.
         * Falls back to deriving from `tasks` or legacy `mark` when older cached JSON lacks `segs`.
         */
        fun readCellSegs(obj: JSONObject?): IntArray {
            if (obj == null) return IntArray(4)
            val arr = obj.optJSONArray("segs")
            if (arr != null && arr.length() >= 4) {
                return intArrayOf(
                    arr.optInt(0, 0).coerceAtLeast(0),
                    arr.optInt(1, 0).coerceAtLeast(0),
                    arr.optInt(2, 0).coerceAtLeast(0),
                    arr.optInt(3, 0).coerceAtLeast(0),
                )
            }
            val tasks = obj.optJSONArray("tasks")
            if (tasks != null && tasks.length() > 0) {
                return computeSegs(tasks)
            }
            if (!obj.isNull("mark")) {
                val out = IntArray(4)
                when (obj.optInt("mark", KIND_OPEN)) {
                    KIND_SUCCESS -> out[0] = 1
                    KIND_OVERDUE, KIND_FAILED -> out[1] = 1
                    KIND_PASS -> out[2] = 1
                    else -> out[3] = 1
                }
                return out
            }
            return IntArray(4)
        }

        fun computeSegs(tasks: JSONArray?): IntArray {
            val out = IntArray(4)
            if (tasks == null) return out
            for (i in 0 until tasks.length()) {
                when (tasks.optJSONObject(i)?.optInt("kind", KIND_OPEN) ?: KIND_OPEN) {
                    KIND_SUCCESS -> out[0]++
                    KIND_OVERDUE, KIND_FAILED -> out[1]++
                    KIND_PASS -> out[2]++
                    else -> out[3]++
                }
            }
            return out
        }

        private fun segsToJson(segs: IntArray): JSONArray = JSONArray().apply {
            put(segs[0])
            put(segs[1])
            put(segs[2])
            put(segs[3])
        }

        private fun scaleSegments(counts: IntArray, maxTotal: Int = MAX_RING_SEGMENTS): IntArray {
            val total = counts[0] + counts[1] + counts[2] + counts[3]
            if (total <= maxTotal) return counts.copyOf()
            val out = IntArray(4)
            val remainders = DoubleArray(4)
            var assigned = 0
            for (i in 0 until 4) {
                if (counts[i] == 0) continue
                val exact = counts[i].toDouble() * maxTotal / total
                val base = exact.toInt().coerceAtLeast(1)
                out[i] = base
                remainders[i] = exact - base
                assigned += base
            }
            while (assigned < maxTotal) {
                var best = -1
                for (i in 0 until 4) {
                    if (counts[i] > 0 && (best == -1 || remainders[i] > remainders[best])) {
                        best = i
                    }
                }
                if (best == -1) break
                out[best]++
                remainders[best] = -1.0
                assigned++
            }
            while (assigned > maxTotal) {
                var best = -1
                for (i in 0 until 4) {
                    if (out[i] > 1 && (best == -1 || out[i] > out[best])) {
                        best = i
                    }
                }
                if (best == -1) break
                out[best]--
                assigned--
            }
            return out
        }

        private fun segmentedRingBitmap(
            context: Context,
            tier: WidgetTier,
            rawSegs: IntArray,
        ): Bitmap {
            val scaled = scaleSegments(rawSegs)
            val cGreen = context.getColor(R.color.widget_success)
            val cRed = context.getColor(R.color.widget_overdue)
            val cGray = context.getColor(R.color.widget_closed)
            val cOpen = context.getColor(R.color.widget_primary)
            val density = context.resources.displayMetrics.density
            val sizePx = (tier.cellDp * density).toInt().coerceAtLeast(24)
            val strokePx = tier.ringStrokeDp * density
            val key = "$sizePx|${strokePx.toInt()}|${scaled[0]},${scaled[1]},${scaled[2]},${scaled[3]}|$cGreen|$cRed|$cGray|$cOpen"
            synchronized(RING_CACHE) {
                RING_CACHE.get(key)?.let { return it }
            }

            val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bmp)
            val inset = strokePx / 2f + 0.5f
            val rect = RectF(inset, inset, sizePx - inset, sizePx - inset)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = strokePx
                strokeCap = Paint.Cap.BUTT
            }

            val total = scaled[0] + scaled[1] + scaled[2] + scaled[3]
            val colors = intArrayOf(cGreen, cRed, cGray, cOpen)
            if (total == 1) {
                val color = colors[scaled.indexOfFirst { it > 0 }.coerceAtLeast(0)]
                paint.color = color
                canvas.drawArc(rect, -90f, 360f, false, paint)
            } else if (total > 1) {
                val gapDeg = when {
                    total <= 5 -> 11f
                    total <= 10 -> 8f
                    else -> 5.5f
                }
                val step = 360f / total
                val sweep = (step - gapDeg).coerceAtLeast(4f)
                var idx = 0
                for (b in 0 until 4) {
                    paint.color = colors[b]
                    repeat(scaled[b]) {
                        val startAngle = -90f + idx * step + gapDeg / 2f
                        canvas.drawArc(rect, startAngle, sweep, false, paint)
                        idx++
                    }
                }
            }

            synchronized(RING_CACHE) {
                RING_CACHE.put(key, bmp)
            }
            return bmp
        }

        fun findDayObject(data: JSONObject, date: String): JSONObject? {
            val current = data.optJSONObject("day")
            if (current != null && current.optString("date") == date) return current
            data.optJSONObject("days")?.optJSONObject(date)?.let { return it }
            data.optJSONObject("cache")?.optJSONObject(date)?.let { return it }
            return null
        }

        private fun tierKey(appWidgetId: Int) = "cal_tier_$appWidgetId"
        private fun snapKey(appWidgetId: Int) = "cal_snap_$appWidgetId"
        private fun tierTag(tier: WidgetTier) = "${LAYOUT_VERSION}_${tier.key}"

        private fun tierForOptions(context: Context, options: Bundle?): WidgetTier {
            if (options == null) return WidgetTier.R4
            val isLandscape = context.resources.configuration.orientation ==
                Configuration.ORIENTATION_LANDSCAPE
            val h = if (isLandscape) {
                options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0)
            } else {
                val maxH = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 0)
                if (maxH > 0) maxH else options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0)
            }
            return when {
                h >= 530 -> WidgetTier.R7
                h >= 440 -> WidgetTier.R6
                h >= 350 -> WidgetTier.R5
                else -> WidgetTier.R4
            }
        }

        private fun pushToWidgets(
            context: Context,
            manager: AppWidgetManager,
            ids: IntArray,
            prefs: SharedPreferences,
            json: JSONObject,
            forceFull: Boolean,
        ) {
            if (ids.isEmpty()) return
            val provider = CalendarWidgetProvider()
            var editor: SharedPreferences.Editor? = null
            for (id in ids) {
                val tier = tierForOptions(context, manager.getAppWidgetOptions(id))
                val expectedTag = tierTag(tier)
                val prevTier = prefs.getString(tierKey(id), null)
                val prevSnap = prefs.getString(snapKey(id), null)?.let { parseJson(it) }
                    ?.takeIf { it.has("cells") && it.has("listSig") }

                if (forceFull || prevTier != expectedTag || prevSnap == null) {
                    val (views, newSnap) = provider.buildFull(context, id, json, tier)
                    manager.updateAppWidget(id, views)
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
                        @Suppress("DEPRECATION")
                        manager.notifyAppWidgetViewDataChanged(id, R.id.cal_list)
                    }
                    if (editor == null) editor = prefs.edit()
                    editor.putString(tierKey(id), expectedTag)
                    editor.putString(snapKey(id), newSnap.toString())
                } else {
                    val oldListSig = prevSnap.optString("listSig")
                    val diff = provider.buildPartialDiff(context, json, tier, prevSnap)
                    if (diff != null) {
                        val (partial, newSnap) = diff
                        manager.partiallyUpdateAppWidget(id, partial)
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S &&
                            oldListSig != newSnap.optString("listSig")
                        ) {
                            @Suppress("DEPRECATION")
                            manager.notifyAppWidgetViewDataChanged(id, R.id.cal_list)
                        }
                        if (editor == null) editor = prefs.edit()
                        editor.putString(snapKey(id), newSnap.toString())
                    }
                }
            }
            editor?.commit()
        }

        fun handlesLocally(uri: Uri): Boolean =
            uri.host in setOf("calday", "calmonth", "caltoday")

        @Synchronized
        fun applyLocalAction(context: Context, uri: Uri): LocalActionResult {
            val prefs = HomeWidgetPlugin.getData(context)
            val nowMs = System.currentTimeMillis()
            val today = Calendar.getInstance().apply { timeInMillis = nowMs }
            val current = readState(prefs, nowMs, today)

            val next = when (uri.host) {
                "calday" -> {
                    val picked = parseDateKey(uri.getQueryParameter("date"))
                        ?: return LocalActionResult(applied = false, hydrated = false)
                    CalendarState(
                        monthYear = picked.get(Calendar.YEAR),
                        month0 = picked.get(Calendar.MONTH),
                        selected = picked,
                        atMs = nowMs,
                    )
                }
                "calmonth" -> {
                    val shift = uri.getQueryParameter("shift")?.toIntOrNull() ?: 0
                    val target = Calendar.getInstance().apply {
                        clear()
                        set(current.monthYear, current.month0, 1)
                        add(Calendar.MONTH, shift)
                    }
                    val tYear = target.get(Calendar.YEAR)
                    val tMonth0 = target.get(Calendar.MONTH)
                    val isThisMonth =
                        tYear == today.get(Calendar.YEAR) && tMonth0 == today.get(Calendar.MONTH)
                    val pick = if (isThisMonth) cloneDate(today) else target
                    CalendarState(
                        monthYear = tYear,
                        month0 = tMonth0,
                        selected = pick,
                        atMs = nowMs,
                    )
                }
                else -> CalendarState(
                    monthYear = today.get(Calendar.YEAR),
                    month0 = today.get(Calendar.MONTH),
                    selected = cloneDate(today),
                    atMs = nowMs,
                )
            }

            saveState(prefs, next)

            val existing = parseJson(prefs.getString(DATA_KEY, null))
            val nextMonthKey = String.format(Locale.US, "%04d-%02d", next.monthYear, next.month0 + 1)
            val nextSelectedKey = formatDateKey(next.selected)
            val todayKey = formatDateKey(today)
            val existingCells = existing.optJSONArray("cells")
            val mergedCache = mergeDayCache(existing)
            var hydrated = false

            val updatedJson = if (
                existingCells != null &&
                existingCells.length() >= CELLS &&
                jsonMatchesMonth(existing, nextMonthKey)
            ) {
                for (i in 0 until existingCells.length()) {
                    val cell = existingCells.optJSONObject(i) ?: continue
                    val cellDate = cell.optString("date")
                    cell.put("sel", cellDate == nextSelectedKey)
                    cell.put("today", cellDate == todayKey)
                }
                existing.put("today", todayKey)
                existing.put("stateAt", nowMs)
                existing.put("cache", mergedCache)
                val cachedDay = existing.optJSONObject("days")?.optJSONObject(nextSelectedKey)
                    ?: mergedCache.optJSONObject(nextSelectedKey)
                hydrated = cachedDay?.optBoolean("hasData", false) == true
                existing.put("day", cachedDay ?: buildFallbackDayJson(next.selected, today))
                existing
            } else {
                val built = buildFallbackMonthJson(
                    monthYear = next.monthYear,
                    month0 = next.month0,
                    selected = next.selected,
                    today = today,
                    mondayFirst = readMondayFirst(context),
                    dayCache = mergedCache,
                    stateAt = nowMs,
                )
                // Only treat month jump as hydrated if we already have cached entries for that month.
                hydrated = built.optJSONObject("days")?.length() ?: 0 > 0
                built
            }

            prefs.edit().putString(DATA_KEY, updatedJson.toString()).commit()
            redrawAll(context, prefs, updatedJson)
            return LocalActionResult(applied = true, hydrated = hydrated)
        }

        @Synchronized
        fun applyOptimisticWrite(context: Context, uri: Uri): Boolean {
            val prefs = HomeWidgetPlugin.getData(context)
            val existing = parseJson(prefs.getString(DATA_KEY, null))
            if (!existing.has("cells")) return false

            val changed = when (uri.host) {
                "tick" -> {
                    val id = uri.getQueryParameter("id")?.takeIf { it.isNotEmpty() } ?: return false
                    optimisticUpdateTaskStatus(existing, id, targetStatus = null)
                }
                "setstatus" -> {
                    val id = uri.getQueryParameter("id")?.takeIf { it.isNotEmpty() } ?: return false
                    val status = uri.getQueryParameter("status")?.takeIf { it.isNotEmpty() } ?: return false
                    optimisticUpdateTaskStatus(existing, id, targetStatus = status)
                }
                "reschedule" -> {
                    val id = uri.getQueryParameter("id")?.takeIf { it.isNotEmpty() } ?: return false
                    val mode = uri.getQueryParameter("mode")?.takeIf { it.isNotEmpty() } ?: return false
                    val from = uri.getQueryParameter("from").orEmpty()
                    optimisticReschedule(existing, id, mode, from)
                }
                "daynote" -> {
                    val date = uri.getQueryParameter("date")?.takeIf { it.isNotEmpty() } ?: return false
                    val body = uri.getQueryParameter("body").orEmpty()
                    val color = uri.getQueryParameter("color")?.toLongOrNull() ?: 0xFF8A4FD8L
                    optimisticDayNote(existing, date, body, color)
                }
                "daynotedel" -> {
                    val date = uri.getQueryParameter("date")?.takeIf { it.isNotEmpty() } ?: return false
                    optimisticDeleteDayNote(existing, date)
                }
                "addtask" -> {
                    val date = uri.getQueryParameter("date")?.takeIf { it.isNotEmpty() } ?: return false
                    val title = uri.getQueryParameter("title")?.trim()?.takeIf { it.isNotEmpty() } ?: return false
                    optimisticAddTask(existing, date, title)
                }
                else -> false
            }
            if (!changed) return false
            prefs.edit().putString(DATA_KEY, existing.toString()).commit()
            redrawAll(context, prefs, existing)
            return true
        }

        private fun redrawAll(context: Context, prefs: SharedPreferences, json: JSONObject) {
            val manager = AppWidgetManager.getInstance(context.applicationContext)
            val ids = manager.getAppWidgetIds(ComponentName(context, CalendarWidgetProvider::class.java))
            pushToWidgets(context, manager, ids, prefs, json, forceFull = false)
        }

        private fun optimisticUpdateTaskStatus(
            data: JSONObject,
            taskId: String,
            targetStatus: String?,
        ): Boolean {
            var changed = false
            val touchedDates = mutableSetOf<String>()

            fun updateDayObj(dayObj: JSONObject?) {
                if (dayObj == null) return
                val tasks = dayObj.optJSONArray("tasks") ?: return
                var dayChanged = false
                for (i in 0 until tasks.length()) {
                    val t = tasks.optJSONObject(i) ?: continue
                    if (t.optString("id") == taskId) {
                        val oldKind = t.optInt("kind", KIND_OPEN)
                        val (newKind, newStatus) = if (targetStatus == null) {
                            if (oldKind == KIND_OPEN || oldKind == KIND_OVERDUE) {
                                KIND_SUCCESS to "success"
                            } else {
                                KIND_OPEN to "open"
                            }
                        } else {
                            when (targetStatus) {
                                "success" -> KIND_SUCCESS to "success"
                                "failed" -> KIND_FAILED to "failed"
                                "pass" -> KIND_PASS to "pass"
                                else -> KIND_OPEN to "open"
                            }
                        }
                        t.put("kind", newKind)
                        t.put("status", newStatus)
                        dayChanged = true
                    }
                }
                if (!dayChanged) return
                changed = true
                val date = dayObj.optString("date")
                if (date.isNotEmpty()) touchedDates.add(date)
                recomputeDayMeta(dayObj)
            }

            updateDayObj(data.optJSONObject("day"))
            val days = data.optJSONObject("days")
            days?.keys()?.forEach { k -> updateDayObj(days.optJSONObject(k)) }
            val cache = data.optJSONObject("cache")
            cache?.keys()?.forEach { k -> updateDayObj(cache.optJSONObject(k)) }

            if (changed) {
                syncCellsForDates(data, touchedDates)
            }
            return changed
        }

        private fun optimisticReschedule(
            data: JSONObject,
            taskId: String,
            mode: String,
            fromHint: String,
        ): Boolean {
            val today = cloneDate(Calendar.getInstance())
            val sourceDate = fromHint.ifEmpty { findTaskDate(data, taskId) } ?: return false
            val targetDate = when (mode) {
                "tomorrow" -> formatDateKey(cloneDate(today).apply { add(Calendar.DAY_OF_MONTH, 1) })
                "week" -> {
                    val srcCal = parseDateKey(sourceDate) ?: today
                    val base = if (srcCal.before(today)) today else srcCal
                    formatDateKey(cloneDate(base).apply { add(Calendar.DAY_OF_MONTH, 7) })
                }
                "clear" -> null
                else -> return false
            }

            var movedTask: JSONObject? = null
            val touchedDates = mutableSetOf<String>()

            fun removeFromDay(dayObj: JSONObject?): Boolean {
                if (dayObj == null) return false
                val tasks = dayObj.optJSONArray("tasks") ?: return false
                val kept = JSONArray()
                var removed = false
                for (i in 0 until tasks.length()) {
                    val t = tasks.optJSONObject(i) ?: continue
                    if (t.optString("id") == taskId) {
                        if (movedTask == null) movedTask = JSONObject(t.toString())
                        removed = true
                    } else {
                        kept.put(t)
                    }
                }
                if (!removed) return false
                dayObj.put("tasks", kept)
                val oldTotal = dayObj.optInt("total", kept.length() + 1)
                dayObj.put("total", (oldTotal - 1).coerceAtLeast(kept.length()))
                recomputeDayMeta(dayObj)
                val d = dayObj.optString("date")
                if (d.isNotEmpty()) touchedDates.add(d)
                return true
            }

            var changed = false
            changed = removeFromDay(data.optJSONObject("day")) || changed
            val days = data.optJSONObject("days")
            days?.keys()?.forEach { k -> changed = removeFromDay(days.optJSONObject(k)) || changed }
            val cache = data.optJSONObject("cache")
            cache?.keys()?.forEach { k -> changed = removeFromDay(cache.optJSONObject(k)) || changed }

            val taskCopy = movedTask
            if (changed && targetDate != null && targetDate != sourceDate && taskCopy != null) {
                taskCopy.put("date", targetDate)
                val destObj = findOrCreateDayObj(data, targetDate)
                val destTasks = destObj.optJSONArray("tasks") ?: JSONArray().also { destObj.put("tasks", it) }
                if (destTasks.length() < MAX_TASK_ROWS) {
                    destTasks.put(taskCopy)
                } else {
                    destObj.put("more", destObj.optInt("more", 0) + 1)
                }
                destObj.put("total", maxOf(destObj.optInt("total", 0) + 1, destTasks.length()))
                recomputeDayMeta(destObj)
                syncDayAcrossJson(data, targetDate, destObj, updateRing = false, ringColor = null)
                touchedDates.add(targetDate)
            }
            if (changed) {
                syncCellsForDates(data, touchedDates)
            }
            return changed
        }

        private fun findTaskDate(data: JSONObject, taskId: String): String? {
            fun scan(dayObj: JSONObject?): String? {
                val tasks = dayObj?.optJSONArray("tasks") ?: return null
                for (i in 0 until tasks.length()) {
                    if (tasks.optJSONObject(i)?.optString("id") == taskId) {
                        return dayObj.optString("date").takeIf { it.isNotEmpty() }
                    }
                }
                return null
            }
            scan(data.optJSONObject("day"))?.let { return it }
            data.optJSONObject("days")?.let { days ->
                days.keys().forEach { k -> scan(days.optJSONObject(k))?.let { return it } }
            }
            data.optJSONObject("cache")?.let { cache ->
                cache.keys().forEach { k -> scan(cache.optJSONObject(k))?.let { return it } }
            }
            return null
        }

        private fun optimisticDayNote(data: JSONObject, date: String, body: String, color: Long): Boolean {
            val dayObj = findOrCreateDayObj(data, date)
            dayObj.put("note", body)
            dayObj.put("noteColor", color)
            dayObj.put("hasData", true)
            syncDayAcrossJson(data, date, dayObj, ringColor = color)
            return true
        }

        private fun optimisticDeleteDayNote(data: JSONObject, date: String): Boolean {
            val dayObj = findOrCreateDayObj(data, date)
            dayObj.put("note", JSONObject.NULL)
            dayObj.put("noteColor", JSONObject.NULL)
            syncDayAcrossJson(data, date, dayObj, ringColor = null)
            return true
        }

        private fun optimisticAddTask(data: JSONObject, date: String, title: String): Boolean {
            val dayObj = findOrCreateDayObj(data, date)
            val tasks = dayObj.optJSONArray("tasks") ?: JSONArray().also { dayObj.put("tasks", it) }
            val oldTotal = maxOf(dayObj.optInt("total", tasks.length() + dayObj.optInt("more", 0)), tasks.length())
            if (tasks.length() < MAX_TASK_ROWS) {
                tasks.put(
                    JSONObject()
                        .put("id", "tmp_${System.currentTimeMillis()}")
                        .put("date", date)
                        .put("title", title)
                        .put("meta", "")
                        .put("status", "open")
                        .put("kind", KIND_OPEN),
                )
            } else {
                dayObj.put("more", dayObj.optInt("more", 0) + 1)
            }
            dayObj.put("total", oldTotal + 1)
            recomputeDayMeta(dayObj)
            syncDayAcrossJson(data, date, dayObj, updateRing = false, ringColor = null)
            return true
        }

        private fun recomputeDayMeta(dayObj: JSONObject) {
            val tasks = dayObj.optJSONArray("tasks") ?: JSONArray()
            val more = dayObj.optInt("more", 0)
            val total = maxOf(dayObj.optInt("total", tasks.length() + more), tasks.length() + more)
            var open = 0
            for (i in 0 until tasks.length()) {
                val k = tasks.optJSONObject(i)?.optInt("kind", KIND_OPEN) ?: KIND_OPEN
                if (k == KIND_OPEN || k == KIND_OVERDUE) open++
            }
            open += (total - tasks.length()).coerceAtLeast(0)
            val mark = computeMark(tasks)
            val segs = computeSegs(tasks)
            val overflow = (total - tasks.length()).coerceAtLeast(0)
            segs[3] += overflow
            dayObj.put("mark", mark ?: JSONObject.NULL)
            dayObj.put("segs", segsToJson(segs))
            dayObj.put("total", total)
            dayObj.put("open", open)
            val base = dayObj.optString("title").substringBefore(" · ")
            dayObj.put(
                "title",
                if (total == 0) base else "$base · $open/$total việc chưa xong",
            )
        }

        private fun syncCellsForDates(data: JSONObject, dates: Set<String>) {
            val cells = data.optJSONArray("cells") ?: return
            val days = data.optJSONObject("days")
            val cache = data.optJSONObject("cache")
            val currentDay = data.optJSONObject("day")
            for (i in 0 until cells.length()) {
                val cell = cells.optJSONObject(i) ?: continue
                val cellDate = cell.optString("date")
                if (cellDate !in dates) continue
                val src = (if (currentDay?.optString("date") == cellDate) currentDay else null)
                    ?: days?.optJSONObject(cellDate)
                    ?: cache?.optJSONObject(cellDate)
                    ?: continue
                cell.put("mark", if (src.isNull("mark")) JSONObject.NULL else src.optInt("mark"))
                cell.put("segs", segsToJson(readCellSegs(src)))
                cell.put("total", src.optInt("total", 0))
                cell.put("open", src.optInt("open", 0))
            }
        }

        private fun findOrCreateDayObj(data: JSONObject, date: String): JSONObject {
            findDayObject(data, date)?.let { return JSONObject(it.toString()) }
            val cal = parseDateKey(date) ?: Calendar.getInstance()
            return buildFallbackDayJson(cal, Calendar.getInstance())
        }

        private fun syncDayAcrossJson(
            data: JSONObject,
            date: String,
            dayObj: JSONObject,
            updateRing: Boolean = true,
            ringColor: Long? = null,
        ) {
            if (data.optJSONObject("day")?.optString("date") == date) {
                data.put("day", JSONObject(dayObj.toString()))
            }
            val days = data.optJSONObject("days") ?: JSONObject().also { data.put("days", it) }
            days.put(date, JSONObject(dayObj.toString()))
            val cache = data.optJSONObject("cache") ?: JSONObject().also { data.put("cache", it) }
            cache.put(date, JSONObject(dayObj.toString()))

            val cells = data.optJSONArray("cells") ?: return
            for (i in 0 until cells.length()) {
                val cell = cells.optJSONObject(i) ?: continue
                if (cell.optString("date") == date) {
                    if (updateRing) {
                        cell.put("ring", ringColor ?: JSONObject.NULL)
                    }
                    cell.put("mark", if (dayObj.isNull("mark")) JSONObject.NULL else dayObj.optInt("mark"))
                    cell.put("segs", segsToJson(readCellSegs(dayObj)))
                    cell.put("total", dayObj.optInt("total", 0))
                    cell.put("open", dayObj.optInt("open", 0))
                }
            }
        }

        private fun computeMark(tasks: JSONArray?): Int? {
            if (tasks == null || tasks.length() == 0) return null
            var best: Int? = null
            for (i in 0 until tasks.length()) {
                val k = tasks.optJSONObject(i)?.optInt("kind", KIND_OPEN) ?: continue
                if (best == null || k < best) best = k
            }
            return best
        }

        private fun mergeDayCache(existing: JSONObject): JSONObject {
            val merged = JSONObject()
            fun absorb(source: JSONObject?) {
                if (source == null) return
                val keys = source.keys()
                while (keys.hasNext()) {
                    val k = keys.next()
                    val obj = source.optJSONObject(k) ?: continue
                    val hasNote = !obj.isNull("noteColor")
                    val hasTasks = (obj.optJSONArray("tasks")?.length() ?: 0) > 0
                    val hasData = obj.optBoolean("hasData", hasNote || hasTasks)
                    if (hasData && (hasNote || hasTasks || !merged.has(k))) {
                        merged.put(k, obj)
                    }
                }
            }
            absorb(existing.optJSONObject("cache"))
            absorb(existing.optJSONObject("days"))
            val currentDay = existing.optJSONObject("day")
            if (currentDay != null) {
                val k = currentDay.optString("date")
                val hasNote = !currentDay.isNull("noteColor")
                val hasTasks = (currentDay.optJSONArray("tasks")?.length() ?: 0) > 0
                if (k.isNotEmpty() && currentDay.optBoolean("hasData", hasNote || hasTasks)) {
                    merged.put(k, currentDay)
                }
            }
            return merged
        }

        private fun parseJson(raw: String?): JSONObject = try {
            JSONObject(raw ?: "{}")
        } catch (_: Exception) {
            JSONObject()
        }

        private fun readMondayFirst(context: Context): Boolean {
            return try {
                val prefs = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
                val raw = prefs.getString("flutter.settings", null) ?: return true
                JSONObject(raw).optBoolean("mondayFirst", true)
            } catch (_: Exception) {
                true
            }
        }

        private fun readState(prefs: SharedPreferences, nowMs: Long, today: Calendar): CalendarState {
            val fallback = CalendarState(
                monthYear = today.get(Calendar.YEAR),
                month0 = today.get(Calendar.MONTH),
                selected = cloneDate(today),
                atMs = nowMs,
            )
            val raw = prefs.getString(STATE_KEY, null) ?: return fallback
            return try {
                val obj = JSONObject(raw)
                val at = obj.optLong("at", -1L)
                if (at <= 0L || nowMs - at > STALE_MS || at > nowMs + 5_000L) {
                    return fallback
                }
                val selected = parseDateKey(obj.optString("selected")) ?: return fallback
                val month = parseDateKey("${obj.optString("month")}-01") ?: return fallback
                CalendarState(
                    monthYear = month.get(Calendar.YEAR),
                    month0 = month.get(Calendar.MONTH),
                    selected = selected,
                    atMs = at,
                )
            } catch (_: Exception) {
                fallback
            }
        }

        private fun saveState(prefs: SharedPreferences, state: CalendarState) {
            val encoded = JSONObject()
                .put("month", String.format(Locale.US, "%04d-%02d", state.monthYear, state.month0 + 1))
                .put("selected", formatDateKey(state.selected))
                .put("at", state.atMs)
                .toString()
            prefs.edit().putString(STATE_KEY, encoded).commit()
        }

        private fun jsonMatchesMonth(json: JSONObject, monthKey: String): Boolean {
            val explicit = json.optString("month", "")
            if (explicit.isNotEmpty()) return explicit == monthKey
            val cells = json.optJSONArray("cells") ?: return false
            for (i in 0 until cells.length()) {
                val cell = cells.optJSONObject(i) ?: continue
                if (cell.optBoolean("in", true)) {
                    return cell.optString("date").startsWith("$monthKey-")
                }
            }
            return false
        }

        private fun findTodayInCells(json: JSONObject): String {
            val cells = json.optJSONArray("cells") ?: return ""
            for (i in 0 until cells.length()) {
                val cell = cells.optJSONObject(i) ?: continue
                if (cell.optBoolean("today", false)) return cell.optString("date", "")
            }
            return ""
        }

        private fun buildFallbackMonthJson(
            monthYear: Int,
            month0: Int,
            selected: Calendar,
            today: Calendar,
            mondayFirst: Boolean,
            dayCache: JSONObject,
            stateAt: Long = System.currentTimeMillis(),
        ): JSONObject {
            val first = Calendar.getInstance().apply {
                clear()
                set(monthYear, month0, 1)
            }
            val start = startOfWeek(first, mondayFirst)

            val weekdays = JSONArray()
            if (mondayFirst) {
                for (w in WEEKDAY_SHORT) weekdays.put(w)
            } else {
                weekdays.put(WEEKDAY_SHORT.last())
                for (i in 0 until 6) weekdays.put(WEEKDAY_SHORT[i])
            }

            val todayKey = formatDateKey(today)
            val selectedKey = formatDateKey(selected)
            val cells = JSONArray()
            val monthDays = JSONObject()
            val cur = cloneDate(start)
            for (idx in 0 until CELLS) {
                val key = formatDateKey(cur)
                val cached = dayCache.optJSONObject(key)
                if (cached != null) monthDays.put(key, cached)
                val cell = JSONObject()
                    .put("date", key)
                    .put("n", cur.get(Calendar.DAY_OF_MONTH))
                    .put("in", cur.get(Calendar.YEAR) == monthYear && cur.get(Calendar.MONTH) == month0)
                    .put("today", key == todayKey)
                    .put("sel", key == selectedKey)
                if (cached != null && !cached.isNull("noteColor")) {
                    cell.put("ring", cached.optLong("noteColor"))
                } else {
                    cell.put("ring", JSONObject.NULL)
                }
                val mark = when {
                    cached != null && cached.has("mark") && !cached.isNull("mark") -> cached.optInt("mark")
                    cached != null -> computeMark(cached.optJSONArray("tasks"))
                    else -> null
                }
                cell.put("mark", mark ?: JSONObject.NULL)
                cell.put("segs", segsToJson(readCellSegs(cached)))
                cell.put("total", cached?.optInt("total", cached.optJSONArray("tasks")?.length() ?: 0) ?: 0)
                cell.put("open", cached?.optInt("open", 0) ?: 0)
                cells.put(cell)
                cur.add(Calendar.DAY_OF_MONTH, 1)
            }

            val dayObj = dayCache.optJSONObject(selectedKey)
                ?: buildFallbackDayJson(selected, today)

            return JSONObject()
                .put("month", String.format(Locale.US, "%04d-%02d", monthYear, month0 + 1))
                .put("today", todayKey)
                .put("stateAt", stateAt)
                .put("title", "Tháng ${month0 + 1} $monthYear")
                .put("weekdays", weekdays)
                .put("weeks", 6)
                .put("cells", cells)
                .put("day", dayObj)
                .put("days", monthDays)
                .put("cache", dayCache)
        }

        fun buildFallbackDayJson(day: Calendar, today: Calendar): JSONObject {
            val dayKey = formatDateKey(day)
            val isToday = dayKey == formatDateKey(today)
            val wLabel = WEEKDAY_SHORT[dartWeekday(day) - 1]
            val shortDay = String.format(
                Locale.US,
                "%s, %02d/%02d",
                wLabel,
                day.get(Calendar.DAY_OF_MONTH),
                day.get(Calendar.MONTH) + 1,
            )
            return JSONObject()
                .put("date", dayKey)
                .put("title", shortDay)
                .put("note", JSONObject.NULL)
                .put("noteColor", JSONObject.NULL)
                .put("mark", JSONObject.NULL)
                .put("hasData", false)
                .put("total", 0)
                .put("open", 0)
                .put("tasks", JSONArray())
                .put("more", 0)
                .put("empty", if (isToday) "Hôm nay chưa có việc" else "Chưa có việc ngày này")
        }

        private fun dartWeekday(cal: Calendar): Int {
            val dow = cal.get(Calendar.DAY_OF_WEEK)
            return if (dow == Calendar.SUNDAY) 7 else dow - 1
        }

        private fun startOfWeek(cal: Calendar, mondayFirst: Boolean): Calendar {
            val wd = dartWeekday(cal)
            val offset = if (mondayFirst) wd - 1 else wd % 7
            return cloneDate(cal).apply { add(Calendar.DAY_OF_MONTH, -offset) }
        }

        private fun cloneDate(cal: Calendar): Calendar = Calendar.getInstance().apply {
            clear()
            set(cal.get(Calendar.YEAR), cal.get(Calendar.MONTH), cal.get(Calendar.DAY_OF_MONTH))
        }

        fun formatDateKey(cal: Calendar): String = String.format(
            Locale.US,
            "%04d-%02d-%02d",
            cal.get(Calendar.YEAR),
            cal.get(Calendar.MONTH) + 1,
            cal.get(Calendar.DAY_OF_MONTH),
        )

        fun parseDateKey(raw: String?): Calendar? {
            if (raw == null) return null
            val parts = raw.split('-')
            if (parts.size != 3) return null
            val y = parts[0].toIntOrNull() ?: return null
            val m = parts[1].toIntOrNull() ?: return null
            val d = parts[2].toIntOrNull() ?: return null
            if (m !in 1..12 || d !in 1..31) return null
            return Calendar.getInstance().apply {
                clear()
                set(y, m - 1, d)
            }
        }
    }
}
