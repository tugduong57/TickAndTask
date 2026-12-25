package com.tugduong57.tick_and_task

import android.content.Context
import android.content.Intent
import android.graphics.Paint
import android.net.Uri
import android.os.Build
import android.view.View
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import androidx.annotation.RequiresApi
import es.antonborri.home_widget.HomeWidgetPlugin
import org.json.JSONArray
import org.json.JSONObject

/**
 * Shared row model & RemoteViews builder for the Calendar widget's scrollable
 * `ListView`, used by both API 31+ `RemoteCollectionItems` and the
 * [CalendarListService] fallback on older Android versions.
 */
object CalendarWidgetItems {
    const val TYPE_NOTE = 0
    const val TYPE_TASK = 1
    const val TYPE_EMPTY = 2
    const val VIEW_TYPE_COUNT = 3
    private const val MAX_ITEMS = 50

    sealed class Item {
        data class Note(val date: String, val body: String, val color: Int) : Item()
        data class TaskRow(
            val id: String,
            val date: String,
            val title: String,
            val meta: String,
            val kind: Int,
            val hasNote: Boolean,
        ) : Item()
        data class Info(val text: String, val targetUri: String) : Item()
    }

    fun readItems(day: JSONObject?): List<Item> {
        if (day == null) {
            return listOf(Item.Info("Chưa có việc ngày này", "tickandtask://daypopup?date=&src=cal"))
        }
        val date = day.optString("date", "")
        val list = mutableListOf<Item>()
        if (!day.isNull("noteColor")) {
            val body = if (day.isNull("note")) "" else day.optString("note", "")
            val color = day.optLong("noteColor").toInt()
            list.add(Item.Note(date, body.ifBlank { "Ngày đã khoanh" }, color))
        }
        val tasks = day.optJSONArray("tasks") ?: JSONArray()
        val count = minOf(tasks.length(), MAX_ITEMS)
        for (i in 0 until count) {
            val t = tasks.optJSONObject(i) ?: continue
            val id = t.optString("id")
            if (id.isEmpty()) continue
            list.add(
                Item.TaskRow(
                    id = id,
                    date = t.optString("date", date).ifEmpty { date },
                    title = t.optString("title", "(Chưa có tên)"),
                    meta = t.optString("meta", ""),
                    kind = t.optInt("kind", CalendarWidgetProvider.KIND_OPEN),
                    hasNote = t.optString("note", "").isNotBlank(),
                ),
            )
        }
        val more = day.optInt("more", 0)
        if (tasks.length() == 0) {
            val emptyText = day.optString("empty", "Chưa có việc ngày này")
            list.add(Item.Info(emptyText, "tickandtask://daypopup?date=$date&src=cal"))
        } else if (more > 0) {
            val openUri = Uri.parse("tickandtask://openapp").buildUpon()
                .appendQueryParameter("target", "tickandtask://day?date=$date")
                .build()
                .toString()
            list.add(Item.Info("+$more việc khác · Mở app ›", openUri))
        }
        return list
    }

    fun viewTypeOf(item: Item): Int = when (item) {
        is Item.Note -> TYPE_NOTE
        is Item.TaskRow -> TYPE_TASK
        is Item.Info -> TYPE_EMPTY
    }

    fun stableIdOf(item: Item, index: Int): Long = when (item) {
        is Item.Note -> ("note:" + item.date).hashCode().toLong()
        is Item.TaskRow -> ("task:" + item.id).hashCode().toLong()
        is Item.Info -> ("info:$index:" + item.text).hashCode().toLong()
    }

    fun render(context: Context, item: Item): RemoteViews {
        val ink = context.getColor(R.color.widget_ink)
        val muted = context.getColor(R.color.widget_muted)
        val overdueColor = context.getColor(R.color.widget_overdue)
        return when (item) {
            is Item.Note -> {
                RemoteViews(context.packageName, R.layout.cal_item_note).apply {
                    setInt(R.id.ci_note_bar, "setColorFilter", item.color)
                    setTextViewText(R.id.ci_note_text, item.body)
                    val isBlank = item.body == "Ngày đã khoanh"
                    setTextColor(R.id.ci_note_text, if (isBlank) muted else ink)
                    setOnClickFillInIntent(
                        R.id.ci_note_root,
                        fillIntent("tickandtask://quicknote?date=${item.date}"),
                    )
                }
            }
            is Item.TaskRow -> {
                val isOpen = item.kind == CalendarWidgetProvider.KIND_OPEN ||
                    item.kind == CalendarWidgetProvider.KIND_OVERDUE
                val strikeFlags = if (isOpen) 0 else Paint.STRIKE_THRU_TEXT_FLAG
                val popupUri = Uri.parse("tickandtask://daypopup").buildUpon()
                    .appendQueryParameter("date", item.date)
                    .appendQueryParameter("task", item.id)
                    .appendQueryParameter("src", "cal")
                    .build()
                    .toString()
                val tickUri = Uri.parse("tickandtask://tick").buildUpon()
                    .appendQueryParameter("id", item.id)
                    .build()
                    .toString()
                RemoteViews(context.packageName, R.layout.cal_item_task).apply {
                    setTextViewText(R.id.ci_title, item.title)
                    setTextColor(R.id.ci_title, if (isOpen) ink else muted)
                    setInt(R.id.ci_title, "setPaintFlags", Paint.ANTI_ALIAS_FLAG or strikeFlags)
                    setTextViewText(R.id.ci_meta, item.meta)
                    setViewVisibility(
                        R.id.ci_meta,
                        if (item.meta.isEmpty()) View.GONE else View.VISIBLE,
                    )
                    setTextColor(
                        R.id.ci_meta,
                        if (item.kind == CalendarWidgetProvider.KIND_OVERDUE) overdueColor else muted,
                    )
                    setImageViewResource(R.id.ci_tick, CalendarWidgetProvider.tickDrawable(item.kind))
                    setViewVisibility(
                        R.id.ci_note_icon,
                        if (item.hasNote) View.VISIBLE else View.INVISIBLE,
                    )
                    setOnClickFillInIntent(R.id.ci_tick, fillIntent(tickUri))
                    setOnClickFillInIntent(R.id.ci_text, fillIntent(popupUri))
                    setOnClickFillInIntent(R.id.ci_note_icon, fillIntent(popupUri))
                    setOnClickFillInIntent(R.id.ci_task_root, fillIntent(popupUri))
                }
            }
            is Item.Info -> {
                RemoteViews(context.packageName, R.layout.cal_item_empty).apply {
                    setTextViewText(R.id.ci_empty_text, item.text)
                    setOnClickFillInIntent(R.id.ci_empty_root, fillIntent(item.targetUri))
                }
            }
        }
    }

    @RequiresApi(Build.VERSION_CODES.S)
    fun buildCollectionItems(context: Context, day: JSONObject?): RemoteViews.RemoteCollectionItems {
        val items = readItems(day)
        val builder = RemoteViews.RemoteCollectionItems.Builder()
            .setHasStableIds(true)
            .setViewTypeCount(VIEW_TYPE_COUNT)
        for ((index, item) in items.withIndex()) {
            builder.addItem(stableIdOf(item, index), render(context, item))
        }
        return builder.build()
    }

    private fun fillIntent(uriString: String) = Intent().apply {
        putExtra(WidgetRowActionActivity.EXTRA_URI, uriString)
    }
}

/** Fallback `RemoteViewsService` for Android 7–11 (API < 31). */
class CalendarListService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory =
        CalendarListFactory(applicationContext)
}

private class CalendarListFactory(
    private val context: Context,
) : RemoteViewsService.RemoteViewsFactory {
    private var items: List<CalendarWidgetItems.Item> = emptyList()

    override fun onCreate() {
        load()
    }

    override fun onDataSetChanged() {
        load()
    }

    private fun load() {
        val prefs = HomeWidgetPlugin.getData(context)
        val raw = prefs.getString(CalendarWidgetProvider.DATA_KEY, null)
        val json = try {
            JSONObject(raw ?: "{}")
        } catch (_: Exception) {
            JSONObject()
        }
        items = CalendarWidgetItems.readItems(json.optJSONObject("day"))
    }

    override fun onDestroy() {
        items = emptyList()
    }

    override fun getCount(): Int = items.size

    override fun getViewAt(position: Int): RemoteViews {
        val item = items.getOrNull(position)
            ?: CalendarWidgetItems.Item.Info("", "tickandtask://daypopup?date=&src=cal")
        return CalendarWidgetItems.render(context, item)
    }

    override fun getLoadingView(): RemoteViews? = null

    override fun getViewTypeCount(): Int = CalendarWidgetItems.VIEW_TYPE_COUNT

    override fun getItemId(position: Int): Long {
        val item = items.getOrNull(position) ?: return position.toLong()
        return CalendarWidgetItems.stableIdOf(item, position)
    }

    override fun hasStableIds(): Boolean = true
}
