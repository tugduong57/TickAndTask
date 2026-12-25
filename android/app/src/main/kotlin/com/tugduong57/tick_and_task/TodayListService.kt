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
import org.json.JSONArray
import org.json.JSONObject

/**
 * Shared row model & RemoteViews builder for the "Hôm nay" widget's scrollable
 * `ListView`, used by both API 31+ `RemoteCollectionItems` and [TodayListService].
 */
object TodayWidgetItems {
    const val TYPE_TASK = 0
    const val TYPE_EMPTY = 1
    const val VIEW_TYPE_COUNT = 2
    private const val MAX_ITEMS = 50

    sealed class Item {
        data class TaskRow(
            val id: String,
            val date: String,
            val title: String,
            val meta: String,
            val kind: Int,
            val overdue: Boolean,
            val hasNote: Boolean,
        ) : Item()
        data class Empty(val date: String, val text: String) : Item()
    }

    fun readItems(data: JSONObject): List<Item> {
        val date = data.optString("date", TodayWidgetProvider.todayKey())
        val tasks = data.optJSONArray("tasks") ?: JSONArray()
        val list = mutableListOf<Item>()
        val count = minOf(tasks.length(), MAX_ITEMS)
        for (i in 0 until count) {
            val t = tasks.optJSONObject(i) ?: continue
            val id = t.optString("id")
            if (id.isEmpty()) continue
            val kind = t.optInt(
                "kind",
                if (t.optBoolean("overdue", false)) CalendarWidgetProvider.KIND_OVERDUE else CalendarWidgetProvider.KIND_OPEN,
            )
            list.add(
                Item.TaskRow(
                    id = id,
                    date = t.optString("date", date).ifEmpty { date },
                    title = t.optString("title", "(Chưa có tên)"),
                    meta = t.optString("meta", ""),
                    kind = kind,
                    overdue = t.optBoolean("overdue", kind == CalendarWidgetProvider.KIND_OVERDUE),
                    hasNote = t.optString("note", "").isNotBlank(),
                ),
            )
        }
        if (list.isEmpty()) {
            list.add(Item.Empty(date, data.optString("empty", "Không còn việc nào hôm nay")))
        }
        return list
    }

    fun stableIdOf(item: Item, index: Int): Long = when (item) {
        is Item.TaskRow -> ("today:" + item.id).hashCode().toLong()
        is Item.Empty -> ("today_empty:$index").hashCode().toLong()
    }

    fun render(context: Context, item: Item): RemoteViews {
        val ink = context.getColor(R.color.widget_ink)
        val muted = context.getColor(R.color.widget_muted)
        val overdueColor = context.getColor(R.color.widget_overdue)
        return when (item) {
            is Item.TaskRow -> {
                val isOpen = item.kind == CalendarWidgetProvider.KIND_OPEN ||
                    item.kind == CalendarWidgetProvider.KIND_OVERDUE
                val strikeFlags = if (isOpen) 0 else Paint.STRIKE_THRU_TEXT_FLAG
                val popupUri = Uri.parse("tickandtask://daypopup").buildUpon()
                    .appendQueryParameter("date", item.date)
                    .appendQueryParameter("task", item.id)
                    .appendQueryParameter("src", "today")
                    .build()
                    .toString()
                val tickUri = Uri.parse("tickandtask://tick").buildUpon()
                    .appendQueryParameter("id", item.id)
                    .build()
                    .toString()
                RemoteViews(context.packageName, R.layout.today_item_task).apply {
                    setTextViewText(R.id.ti_title, item.title)
                    setTextColor(R.id.ti_title, if (isOpen) ink else muted)
                    setInt(R.id.ti_title, "setPaintFlags", Paint.ANTI_ALIAS_FLAG or strikeFlags)
                    setTextViewText(R.id.ti_meta, item.meta)
                    setViewVisibility(
                        R.id.ti_meta,
                        if (item.meta.isEmpty()) View.GONE else View.VISIBLE,
                    )
                    setTextColor(R.id.ti_meta, if (item.overdue && isOpen) overdueColor else muted)
                    setImageViewResource(R.id.ti_tick, CalendarWidgetProvider.tickDrawable(item.kind))
                    setViewVisibility(
                        R.id.ti_note_icon,
                        if (item.hasNote) View.VISIBLE else View.INVISIBLE,
                    )
                    setOnClickFillInIntent(R.id.ti_tick, fillIntent(tickUri))
                    setOnClickFillInIntent(R.id.ti_text, fillIntent(popupUri))
                    setOnClickFillInIntent(R.id.ti_note_icon, fillIntent(popupUri))
                    setOnClickFillInIntent(R.id.ti_task_root, fillIntent(popupUri))
                }
            }
            is Item.Empty -> {
                RemoteViews(context.packageName, R.layout.today_item_empty).apply {
                    setTextViewText(R.id.ti_empty_text, item.text)
                    setOnClickFillInIntent(
                        R.id.ti_empty_root,
                        fillIntent("tickandtask://daypopup?date=${item.date}&src=today"),
                    )
                }
            }
        }
    }

    @RequiresApi(Build.VERSION_CODES.S)
    fun buildCollectionItems(context: Context, data: JSONObject): RemoteViews.RemoteCollectionItems {
        val items = readItems(data)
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
class TodayListService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory =
        TodayListFactory(applicationContext)
}

private class TodayListFactory(
    private val context: Context,
) : RemoteViewsService.RemoteViewsFactory {
    private var items: List<TodayWidgetItems.Item> = emptyList()

    override fun onCreate() {
        load()
    }

    override fun onDataSetChanged() {
        load()
    }

    private fun load() {
        items = TodayWidgetItems.readItems(TodayWidgetProvider.readEffectiveJson(context))
    }

    override fun onDestroy() {
        items = emptyList()
    }

    override fun getCount(): Int = items.size

    override fun getViewAt(position: Int): RemoteViews {
        val item = items.getOrNull(position)
            ?: TodayWidgetItems.Item.Empty(TodayWidgetProvider.todayKey(), "Không còn việc nào hôm nay")
        return TodayWidgetItems.render(context, item)
    }

    override fun getLoadingView(): RemoteViews? = null

    override fun getViewTypeCount(): Int = TodayWidgetItems.VIEW_TYPE_COUNT

    override fun getItemId(position: Int): Long {
        val item = items.getOrNull(position) ?: return position.toLong()
        return TodayWidgetItems.stableIdOf(item, position)
    }

    override fun hasStableIds(): Boolean = true
}
