package com.tugduong57.tick_and_task

import android.app.Activity
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Bundle
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import java.util.Locale

/**
 * Native popup over the home screen showing the full task list and Note ngày
 * for a selected day without opening the main Flutter app.
 *
 * Features:
 * - Full scrollable list of tasks (no row limit) with live optimistic tick.
 * - Tap any task card to expand its detail drawer: full note text, project/group,
 *   deadline time, 4-status switcher (`Mở lại` / `Success` / `Failed` / `Pass`),
 *   quick reschedule (`Ngày mai` / `+1 tuần` / `Xóa hạn`), and optional `Mở trong app`.
 * - Quick `+ Thêm Task` and `+ / Sửa Note ngày` buttons launching [QuickAddActivity]
 *   and refreshing automatically when returning.
 */
class DayTasksActivity : Activity() {

    private var date = ""
    private var source = "cal"
    private var expandedTaskId: String? = null
    private var initialScrollDone = false

    private lateinit var prefs: SharedPreferences
    private lateinit var titleView: TextView
    private lateinit var subtitleView: TextView
    private lateinit var noteCard: LinearLayout
    private lateinit var noteBar: ImageView
    private lateinit var noteLabel: TextView
    private lateinit var noteBody: TextView
    private lateinit var syncWarn: TextView
    private lateinit var scrollView: ScrollView
    private lateinit var listView: LinearLayout
    private lateinit var addTaskBtn: TextView
    private lateinit var addNoteBtn: TextView

    private val prefsListener = SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
        if (key == CalendarWidgetProvider.DATA_KEY || key == TodayWidgetProvider.DATA_KEY) {
            runOnUiThread { render() }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.day_tasks_popup)

        val maxHeight = (resources.displayMetrics.heightPixels * 0.82f).toInt()
        window.setLayout(WindowManager.LayoutParams.MATCH_PARENT, maxHeight)
        setFinishOnTouchOutside(true)

        prefs = HomeWidgetPlugin.getData(this)
        titleView = findViewById(R.id.dp_title)
        subtitleView = findViewById(R.id.dp_subtitle)
        noteCard = findViewById(R.id.dp_note_card)
        noteBar = findViewById(R.id.dp_note_bar)
        noteLabel = findViewById(R.id.dp_note_label)
        noteBody = findViewById(R.id.dp_note_body)
        syncWarn = findViewById(R.id.dp_sync_warn)
        scrollView = findViewById(R.id.dp_scroll)
        listView = findViewById(R.id.dp_list)
        addTaskBtn = findViewById(R.id.dp_add_task)
        addNoteBtn = findViewById(R.id.dp_add_note)

        findViewById<ImageView>(R.id.dp_close).setOnClickListener { finish() }
        findViewById<TextView>(R.id.dp_open_app).setOnClickListener {
            openInApp(if (source == "today") "tickandtask://today" else "tickandtask://day?date=$date")
        }

        readIntent(intent)
        render()
    }

    override fun onNewIntent(newIntent: Intent) {
        super.onNewIntent(newIntent)
        setIntent(newIntent)
        initialScrollDone = false
        readIntent(newIntent)
        render()
    }

    override fun onResume() {
        super.onResume()
        prefs.registerOnSharedPreferenceChangeListener(prefsListener)
        render()
    }

    override fun onPause() {
        prefs.unregisterOnSharedPreferenceChangeListener(prefsListener)
        super.onPause()
    }

    private fun readIntent(i: Intent?) {
        val data = i?.data
        date = data?.getQueryParameter("date")?.takeIf { it.isNotEmpty() }
            ?: TodayWidgetProvider.todayKey()
        source = data?.getQueryParameter("src") ?: "cal"
        expandedTaskId = data?.getQueryParameter("task")?.takeIf { it.isNotEmpty() }
    }

    private fun render() {
        val calData = parseJson(prefs.getString(CalendarWidgetProvider.DATA_KEY, null))
        val dayObj = resolveDay(calData)
        val rawTitle = dayObj.optString("title", formatDateTitle(date))
        val baseDayTitle = rawTitle.substringBefore(" · ").ifBlank { formatDateTitle(date) }
        val tasks = dayObj.optJSONArray("tasks") ?: JSONArray()
        val hasNote = !dayObj.isNull("noteColor")
        val noteText = if (dayObj.isNull("note")) "" else dayObj.optString("note", "")
        val noteColor = if (hasNote) dayObj.optLong("noteColor").toInt() else getColor(R.color.widget_primary)
        val hasData = dayObj.optBoolean("hasData", true)

        var openCount = 0
        for (i in 0 until tasks.length()) {
            val k = tasks.optJSONObject(i)?.optInt("kind", CalendarWidgetProvider.KIND_OPEN)
                ?: CalendarWidgetProvider.KIND_OPEN
            if (k == CalendarWidgetProvider.KIND_OPEN || k == CalendarWidgetProvider.KIND_OVERDUE) {
                openCount++
            }
        }
        val declaredTotal = maxOf(dayObj.optInt("total", tasks.length()), tasks.length())

        titleView.text = if (source == "today" && date == TodayWidgetProvider.todayKey()) {
            "Hôm nay · $baseDayTitle"
        } else {
            baseDayTitle
        }
        subtitleView.text = if (declaredTotal == 0) {
            "Chưa có việc nào"
        } else {
            "$openCount/$declaredTotal việc chưa xong"
        }

        // Note ngày card.
        noteCard.background = roundedRect(
            fill = getColor(if (hasNote) R.color.widget_note_bg else R.color.widget_card_bg),
            stroke = getColor(R.color.widget_line),
            radiusDp = 12f,
            strokeDp = 1f,
        )
        noteBar.setColorFilter(noteColor)
        if (hasNote) {
            noteCard.visibility = View.VISIBLE
            noteLabel.text = "Note ngày · chạm để sửa"
            noteBody.text = noteText.ifBlank { "Ngày đã khoanh tròn" }
            noteBody.setTextColor(getColor(if (noteText.isBlank()) R.color.widget_muted else R.color.widget_ink))
            noteCard.setOnClickListener { openQuickAdd(note = true, baseDayTitle, noteText, noteColor, hasData) }
        } else {
            noteCard.visibility = View.GONE
        }

        syncWarn.visibility = if (!hasData) View.VISIBLE else View.GONE
        if (!hasData) {
            syncWarn.text = "Lưu ý: dữ liệu ngày này chưa đồng bộ xong từ app."
        }

        // Footer buttons.
        addTaskBtn.setOnClickListener { openQuickAdd(note = false, baseDayTitle, "", null, hasData) }
        addNoteBtn.text = if (hasNote) "Sửa Note" else "+ Note ngày"
        addNoteBtn.setOnClickListener {
            openQuickAdd(
                note = true,
                baseDayTitle,
                noteText,
                if (hasNote) noteColor else null,
                hasData,
            )
        }

        // Task list.
        listView.removeAllViews()
        if (tasks.length() == 0) {
            val empty = TextView(this).apply {
                text = dayObj.optString("empty", "Ngày này chưa có việc")
                setTextColor(getColor(R.color.widget_muted))
                textSize = 13.5f
                gravity = Gravity.CENTER
                setPadding(dp(12), dp(28), dp(12), dp(28))
            }
            listView.addView(empty)
            return
        }

        var targetScrollView: View? = null
        for (i in 0 until tasks.length()) {
            val t = tasks.optJSONObject(i) ?: continue
            val taskId = t.optString("id")
            val expanded = taskId == expandedTaskId
            val card = buildTaskCard(t, expanded)
            listView.addView(card)
            if (expanded) targetScrollView = card
        }

        val more = dayObj.optInt("more", 0)
        if (more > 0) {
            val moreBtn = TextView(this).apply {
                text = "+$more việc khác · Mở app để xem đầy đủ ›"
                setTextColor(getColor(R.color.widget_primary))
                textSize = 12.5f
                typeface = Typeface.DEFAULT_BOLD
                gravity = Gravity.CENTER
                setPadding(dp(10), dp(12), dp(10), dp(12))
                setOnClickListener { openInApp("tickandtask://day?date=$date") }
            }
            listView.addView(moreBtn)
        }

        if (!initialScrollDone && targetScrollView != null) {
            initialScrollDone = true
            val anchor = targetScrollView
            scrollView.post { scrollView.smoothScrollTo(0, anchor.top) }
        }
    }

    private fun buildTaskCard(task: JSONObject, expanded: Boolean): View {
        val taskId = task.optString("id")
        val title = task.optString("title", "(Chưa có tên)")
        val meta = task.optString("meta", "")
        val time = task.optString("time", "")
        val project = task.optString("project", "")
        val note = task.optString("note", "")
        val noteTruncated = task.optBoolean("noteTruncated", false)
        val kind = task.optInt("kind", CalendarWidgetProvider.KIND_OPEN)
        val status = task.optString("status", statusFromKind(kind))
        val isOpen = kind == CalendarWidgetProvider.KIND_OPEN || kind == CalendarWidgetProvider.KIND_OVERDUE
        val isOverdue = kind == CalendarWidgetProvider.KIND_OVERDUE
        val projectColor = if (task.has("projectColor") && !task.isNull("projectColor")) {
            task.optLong("projectColor").toInt()
        } else {
            null
        }

        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = roundedRect(
                fill = getColor(if (expanded) R.color.widget_selected else R.color.widget_card_bg),
                stroke = getColor(if (expanded) R.color.widget_primary_soft_border else R.color.widget_line),
                radiusDp = 14f,
                strokeDp = 1f,
            )
            setPadding(dp(8), dp(8), dp(10), dp(8))
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply {
                bottomMargin = dp(8)
            }
        }

        // Top summary row.
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }

        val tick = ImageView(this).apply {
            setImageResource(CalendarWidgetProvider.tickDrawable(kind))
            setPadding(dp(8), dp(8), dp(8), dp(8))
            contentDescription = "Đánh dấu hoàn thành"
            layoutParams = LinearLayout.LayoutParams(dp(40), dp(40))
            setOnClickListener {
                val uri = Uri.parse("tickandtask://tick").buildUpon()
                    .appendQueryParameter("id", taskId)
                    .build()
                WidgetActionReceiver.dispatch(this@DayTasksActivity, uri)
                render()
            }
        }
        row.addView(tick)

        val textCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginStart = dp(2)
                marginEnd = dp(6)
            }
            setOnClickListener {
                expandedTaskId = if (expanded) null else taskId
                render()
            }
        }

        val titleTv = TextView(this).apply {
            text = title
            textSize = 14.5f
            setTextColor(getColor(if (isOpen) R.color.widget_ink else R.color.widget_muted))
            paintFlags = if (isOpen) {
                paintFlags and Paint.STRIKE_THRU_TEXT_FLAG.inv()
            } else {
                paintFlags or Paint.STRIKE_THRU_TEXT_FLAG
            }
        }
        textCol.addView(titleTv)

        if (meta.isNotEmpty() || note.isNotEmpty()) {
            val metaRow = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(0, dp(3), 0, 0)
            }
            if (projectColor != null && project.isNotEmpty()) {
                val dot = View(this).apply {
                    background = GradientDrawable().apply {
                        shape = GradientDrawable.OVAL
                        setColor(projectColor)
                    }
                    layoutParams = LinearLayout.LayoutParams(dp(7), dp(7)).apply {
                        marginEnd = dp(5)
                    }
                }
                metaRow.addView(dot)
            }
            if (meta.isNotEmpty()) {
                val metaTv = TextView(this).apply {
                    text = meta
                    textSize = 11.5f
                    maxLines = if (expanded) 3 else 1
                    ellipsize = TextUtils.TruncateAt.END
                    setTextColor(getColor(if (isOverdue) R.color.widget_overdue else R.color.widget_muted))
                    layoutParams = LinearLayout.LayoutParams(
                        0,
                        ViewGroup.LayoutParams.WRAP_CONTENT,
                        1f,
                    )
                }
                metaRow.addView(metaTv)
            }
            textCol.addView(metaRow)
        }
        row.addView(textCol)

        // Right column: status pill + aligned note icon directly beneath.
        val rightCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.END
            setOnClickListener {
                expandedTaskId = if (expanded) null else taskId
                render()
            }
        }
        val (badgeText, badgeBg, badgeFg) = statusBadgeColors(kind)
        val badge = TextView(this).apply {
            text = badgeText
            textSize = 10.5f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(badgeFg)
            background = roundedRect(badgeBg, stroke = 0, radiusDp = 8f, strokeDp = 0f)
            setPadding(dp(7), dp(3), dp(7), dp(3))
        }
        rightCol.addView(badge)
        if (note.isNotEmpty() && !expanded) {
            val noteIcon = ImageView(this).apply {
                setImageResource(R.drawable.ic_widget_note)
                layoutParams = LinearLayout.LayoutParams(dp(14), dp(14)).apply {
                    topMargin = dp(4)
                    marginEnd = dp(2)
                }
            }
            rightCol.addView(noteIcon)
        }
        row.addView(rightCol)
        card.addView(row)

        if (!expanded) return card

        // Expanded detail drawer.
        val drawer = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(10), dp(8), dp(4), dp(2))
        }

        // Divider.
        drawer.addView(
            View(this).apply {
                setBackgroundColor(getColor(R.color.widget_line))
                layoutParams = LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    dp(1),
                ).apply {
                    bottomMargin = dp(8)
                }
            },
        )

        val formattedDate = formatShortVnDate(date)
        drawer.addView(
            TextView(this).apply {
                text = if (time.isNotEmpty()) {
                    "Ngày hạn: $formattedDate · $time"
                } else {
                    "Ngày hạn: $formattedDate"
                }
                textSize = 12f
                setTextColor(getColor(R.color.widget_muted))
                setPadding(0, 0, 0, dp(6))
            },
        )

        if (note.isNotEmpty()) {
            val noteBox = TextView(this).apply {
                text = if (noteTruncated) "$note…" else note
                textSize = 13f
                setTextIsSelectable(true)
                setTextColor(getColor(R.color.widget_ink))
                background = roundedRect(
                    fill = getColor(R.color.widget_surface),
                    stroke = getColor(R.color.widget_line),
                    radiusDp = 10f,
                    strokeDp = 1f,
                )
                setPadding(dp(10), dp(8), dp(10), dp(8))
                layoutParams = LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                ).apply {
                    bottomMargin = dp(8)
                }
            }
            drawer.addView(noteBox)
        }

        // Status chips row (4 states).
        drawer.addView(sectionLabel("Trạng thái"))
        val statusRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply {
                bottomMargin = dp(8)
            }
        }
        val statuses = listOf(
            Triple("open", "Mở lại", getColor(R.color.widget_ink)),
            Triple("success", "Success", getColor(R.color.widget_success)),
            Triple("failed", "Failed", getColor(R.color.widget_overdue)),
            Triple("pass", "Pass", getColor(R.color.widget_muted)),
        )
        for ((idx, entry) in statuses.withIndex()) {
            val (code, label, accent) = entry
            val active = status == code
            val chip = buildChip(
                label = label,
                active = active,
                accentColor = accent,
                weight = 1f,
                endMarginDp = if (idx < statuses.lastIndex) 5 else 0,
            ) {
                val uri = Uri.parse("tickandtask://setstatus").buildUpon()
                    .appendQueryParameter("id", taskId)
                    .appendQueryParameter("status", code)
                    .build()
                WidgetActionReceiver.dispatch(this@DayTasksActivity, uri)
                Toast.makeText(this@DayTasksActivity, "Đã đổi: $label", Toast.LENGTH_SHORT).show()
                render()
            }
            statusRow.addView(chip)
        }
        drawer.addView(statusRow)

        // Reschedule chips row.
        drawer.addView(sectionLabel("Dời hạn nhanh"))
        val moveRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            ).apply {
                bottomMargin = dp(8)
            }
        }
        val moves = listOf(
            Triple("tomorrow", "Ngày mai", getColor(R.color.widget_primary_text)),
            Triple("week", "+1 tuần", getColor(R.color.widget_primary_text)),
            Triple("clear", "Xóa hạn", getColor(R.color.widget_overdue)),
        )
        for ((idx, entry) in moves.withIndex()) {
            val (mode, label, accent) = entry
            val chip = buildChip(
                label = label,
                active = false,
                accentColor = accent,
                weight = 1f,
                endMarginDp = if (idx < moves.lastIndex) 5 else 0,
            ) {
                val uri = Uri.parse("tickandtask://reschedule").buildUpon()
                    .appendQueryParameter("id", taskId)
                    .appendQueryParameter("mode", mode)
                    .appendQueryParameter("from", date)
                    .build()
                WidgetActionReceiver.dispatch(this@DayTasksActivity, uri)
                expandedTaskId = null
                val toastMsg = when (mode) {
                    "tomorrow" -> "Đã dời sang ngày mai"
                    "week" -> "Đã dời +1 tuần"
                    else -> "Đã xóa hạn"
                }
                Toast.makeText(this@DayTasksActivity, toastMsg, Toast.LENGTH_SHORT).show()
                render()
            }
            moveRow.addView(chip)
        }
        drawer.addView(moveRow)

        // Link to full app editor/chat.
        val openTask = TextView(this).apply {
            text = if (noteTruncated) {
                "Xem hết ghi chú / chat trong app ›"
            } else {
                "Mở chi tiết & chat trong app ›"
            }
            textSize = 12f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(getColor(R.color.widget_primary))
            gravity = Gravity.END
            setPadding(dp(4), dp(4), dp(2), dp(2))
            setOnClickListener { openInApp("tickandtask://task?id=$taskId") }
        }
        drawer.addView(openTask)

        card.addView(drawer)
        return card
    }

    private fun sectionLabel(text: String) = TextView(this).apply {
        this.text = text
        textSize = 11f
        typeface = Typeface.DEFAULT_BOLD
        setTextColor(getColor(R.color.widget_muted))
        setPadding(dp(2), 0, 0, dp(4))
    }

    private fun buildChip(
        label: String,
        active: Boolean,
        accentColor: Int,
        weight: Float,
        endMarginDp: Int,
        onClick: () -> Unit,
    ): TextView = TextView(this).apply {
        text = label
        textSize = 11.5f
        typeface = if (active) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
        gravity = Gravity.CENTER
        maxLines = 1
        ellipsize = TextUtils.TruncateAt.END
        setTextColor(if (active) getColor(R.color.widget_on_badge) else accentColor)
        background = roundedRect(
            fill = if (active) accentColor else getColor(R.color.widget_surface),
            stroke = if (active) accentColor else getColor(R.color.widget_line),
            radiusDp = 10f,
            strokeDp = 1f,
        )
        setPadding(dp(4), dp(8), dp(4), dp(8))
        layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, weight).apply {
            marginEnd = dp(endMarginDp)
        }
        setOnClickListener { onClick() }
    }

    private fun statusBadgeColors(kind: Int): Triple<String, Int, Int> = when (kind) {
        CalendarWidgetProvider.KIND_OVERDUE -> Triple(
            "Quá hạn",
            getColor(R.color.widget_overdue_soft),
            getColor(R.color.widget_overdue),
        )
        CalendarWidgetProvider.KIND_SUCCESS -> Triple(
            "Success",
            getColor(R.color.widget_success_soft),
            getColor(R.color.widget_success),
        )
        CalendarWidgetProvider.KIND_FAILED -> Triple(
            "Failed",
            getColor(R.color.widget_overdue_soft),
            getColor(R.color.widget_overdue),
        )
        CalendarWidgetProvider.KIND_PASS -> Triple(
            "Pass",
            getColor(R.color.widget_pass_soft),
            getColor(R.color.widget_muted),
        )
        else -> Triple(
            "Đang mở",
            getColor(R.color.widget_surface),
            getColor(R.color.widget_muted),
        )
    }

    private fun statusFromKind(kind: Int): String = when (kind) {
        CalendarWidgetProvider.KIND_SUCCESS -> "success"
        CalendarWidgetProvider.KIND_FAILED -> "failed"
        CalendarWidgetProvider.KIND_PASS -> "pass"
        else -> "open"
    }

    private fun formatShortVnDate(dateKey: String): String {
        val parts = dateKey.split('-')
        return if (parts.size == 3) "${parts[2]}/${parts[1]}/${parts[0]}" else dateKey
    }

    private fun resolveDay(calData: JSONObject): JSONObject {
        CalendarWidgetProvider.findDayObject(calData, date)?.let { return it }
        if (source == "today" || date == TodayWidgetProvider.todayKey()) {
            val todayData = TodayWidgetProvider.readEffectiveJson(this, prefs)
            if (todayData.optString("date") == date) {
                return todayData
            }
        }
        val cal = CalendarWidgetProvider.parseDateKey(date) ?: Calendar.getInstance()
        return CalendarWidgetProvider.buildFallbackDayJson(cal, Calendar.getInstance())
    }

    private fun openQuickAdd(
        note: Boolean,
        label: String,
        body: String,
        color: Int?,
        known: Boolean,
    ) {
        val uri = Uri.parse("tickandtask://quick").buildUpon()
            .appendQueryParameter("date", date)
            .appendQueryParameter("mode", if (note) "note" else "task")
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
            data = uri
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
        }
        startActivity(open)
    }

    private fun openInApp(uriString: String) {
        val open = Intent(this, MainActivity::class.java).apply {
            action = HomeWidgetLaunchIntent.HOME_WIDGET_LAUNCH_ACTION
            data = Uri.parse(uriString)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        startActivity(open)
        finish()
    }

    private fun roundedRect(fill: Int, stroke: Int, radiusDp: Float, strokeDp: Float) =
        GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = radiusDp * resources.displayMetrics.density
            setColor(fill)
            if (strokeDp > 0f && stroke != 0) {
                setStroke((strokeDp * resources.displayMetrics.density).toInt().coerceAtLeast(1), stroke)
            }
        }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()

    private fun parseJson(raw: String?): JSONObject = try {
        JSONObject(raw ?: "{}")
    } catch (_: Exception) {
        JSONObject()
    }

    private fun formatDateTitle(dateKey: String): String {
        val cal = CalendarWidgetProvider.parseDateKey(dateKey) ?: return dateKey
        val labels = arrayOf("T2", "T3", "T4", "T5", "T6", "T7", "CN")
        val dow = cal.get(Calendar.DAY_OF_WEEK)
        val idx = if (dow == Calendar.SUNDAY) 6 else dow - 2
        return String.format(
            Locale.US,
            "%s, %02d/%02d",
            labels[idx],
            cal.get(Calendar.DAY_OF_MONTH),
            cal.get(Calendar.MONTH) + 1,
        )
    }

    companion object {
        fun intent(context: Context, date: String, taskId: String? = null, src: String = "cal"): Intent {
            val uri = Uri.parse("tickandtask://daypopup").buildUpon()
                .appendQueryParameter("date", date)
                .appendQueryParameter("src", src)
                .apply { if (!taskId.isNullOrEmpty()) appendQueryParameter("task", taskId) }
                .build()
            return Intent(context, DayTasksActivity::class.java).apply {
                data = uri
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            }
        }

        fun pendingIntent(context: Context, date: String, src: String = "cal"): PendingIntent {
            val i = intent(context, date, taskId = null, src = src)
            return PendingIntent.getActivity(
                context,
                ("daypopup:$src").hashCode(),
                i,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
    }
}
