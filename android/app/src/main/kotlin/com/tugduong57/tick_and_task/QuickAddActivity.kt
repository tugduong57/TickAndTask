package com.tugduong57.tick_and_task

import android.app.Activity
import android.app.AlertDialog
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Bundle
import android.text.InputType
import android.view.KeyEvent
import android.view.View
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.RadioGroup
import android.widget.TextView
import android.widget.Toast
import es.antonborri.home_widget.HomeWidgetLaunchIntent

/**
 * Quick add over the home screen, from the "Lịch" or "Hôm nay" widget: type
 * a Task or a Note ngày for the picked day without opening the app.
 *
 * Writes go through [WidgetActionReceiver], which updates the widgets
 * optimistically and enqueues [WidgetActionWorker] with durable retry so no
 * saved Task or Note ngày is dropped if the background Flutter engine lags.
 */
class QuickAddActivity : Activity() {

    private var date = ""
    private var noteMode = false
    private var hadNote = false
    private var knownDayData = true
    private var color: Int = DEFAULT_COLOR
    private lateinit var text: EditText
    private lateinit var colors: LinearLayout
    private lateinit var hint: TextView
    private lateinit var delete: Button

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.quick_add)
        window.setLayout(WindowManager.LayoutParams.MATCH_PARENT, WindowManager.LayoutParams.WRAP_CONTENT)
        window.setSoftInputMode(
            WindowManager.LayoutParams.SOFT_INPUT_STATE_VISIBLE or
                WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE,
        )
        setFinishOnTouchOutside(true)

        val data = intent.data
        date = data?.getQueryParameter("date").orEmpty()
        if (date.isEmpty()) {
            finish()
            return
        }
        noteMode = data?.getQueryParameter("mode") == "note"
        knownDayData = data?.getQueryParameter("known") != "0"
        val body = data?.getQueryParameter("body").orEmpty()
        val given = data?.getQueryParameter("color")?.toLongOrNull()?.toInt()
        hadNote = given != null
        color = given ?: DEFAULT_COLOR

        findViewById<TextView>(R.id.qa_title).text =
            data?.getQueryParameter("label")?.substringBefore(" · ")?.ifBlank { null } ?: date
        text = findViewById(R.id.qa_text)
        colors = findViewById(R.id.qa_colors)
        hint = findViewById(R.id.qa_hint)
        delete = findViewById(R.id.qa_delete)
        if (noteMode) text.setText(body)
        text.setSelection(text.text.length)

        val mode = findViewById<RadioGroup>(R.id.qa_mode)
        mode.check(if (noteMode) R.id.qa_note else R.id.qa_task)
        mode.setOnCheckedChangeListener { _, checked ->
            noteMode = checked == R.id.qa_note
            showMode()
        }
        buildColors()
        showMode()

        text.setOnEditorActionListener { _, action, event ->
            val enter = event != null &&
                event.keyCode == KeyEvent.KEYCODE_ENTER &&
                event.action == KeyEvent.ACTION_DOWN
            if (!noteMode && (action == EditorInfo.IME_ACTION_DONE || enter)) {
                save()
                true
            } else {
                false
            }
        }
        findViewById<Button>(R.id.qa_save).setOnClickListener { save() }
        findViewById<Button>(R.id.qa_cancel).setOnClickListener { finish() }
        delete.setOnClickListener { confirmDelete() }
        findViewById<Button>(R.id.qa_open).setOnClickListener { openInApp() }
        text.requestFocus()
    }

    private fun openInApp() {
        val open = Intent(this, MainActivity::class.java)
        open.action = HomeWidgetLaunchIntent.HOME_WIDGET_LAUNCH_ACTION
        open.data = Uri.parse("tickandtask://${if (noteMode) "note" else "add"}?date=$date")
        open.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        startActivity(open)
        finish()
    }

    private fun confirmDelete() {
        AlertDialog.Builder(this)
            .setTitle("Xóa Note ngày?")
            .setMessage("Ghi chú và vòng tròn màu của ngày này sẽ bị xóa.")
            .setNegativeButton("Hủy", null)
            .setPositiveButton("Xóa") { _, _ ->
                send(Uri.parse("tickandtask://daynotedel").buildUpon().appendQueryParameter("date", date).build())
                Toast.makeText(this, "Đã xóa Note ngày", Toast.LENGTH_SHORT).show()
                finish()
            }
            .show()
    }

    private fun showMode() {
        if (noteMode) {
            text.inputType = InputType.TYPE_CLASS_TEXT or
                InputType.TYPE_TEXT_FLAG_CAP_SENTENCES or
                InputType.TYPE_TEXT_FLAG_MULTI_LINE
            text.minLines = 3
            text.maxLines = 6
            text.imeOptions = EditorInfo.IME_ACTION_NONE
            text.hint = "Sinh nhật, nghỉ phép, đi công tác..."
            hint.text = if (!knownDayData) {
                "Lưu ý: Dữ liệu ngày này chưa tải xong từ app. Bấm \"Mở app\" để xem Note cũ trước khi sửa."
            } else {
                "Không phải Task: ngày được khoanh tròn trên Lịch bằng màu chọn dưới đây."
            }
            hint.setTextColor(getColor(if (!knownDayData) R.color.widget_overdue else R.color.widget_muted))
        } else {
            text.inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
            text.minLines = 1
            text.maxLines = 3
            text.imeOptions = EditorInfo.IME_ACTION_DONE
            text.hint = "Tên Task, vd: Họp nhóm 9h"
            hint.text = "Giờ viết kèm tên (9h, 14:30) được tự nhận."
            hint.setTextColor(getColor(R.color.widget_muted))
        }
        findViewById<View>(R.id.qa_colors_scroll).visibility = if (noteMode) View.VISIBLE else View.GONE
        delete.visibility = if (noteMode && hadNote) View.VISIBLE else View.GONE
    }

    /** One circle per palette color; the picked one gets a ring. */
    private fun buildColors() {
        colors.removeAllViews()
        val density = resources.displayMetrics.density
        val size = (40 * density).toInt()
        val gap = (6 * density).toInt()
        for (c in PALETTE) {
            val dot = View(this)
            val picked = c == color
            dot.background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(c)
                if (picked) setStroke((4 * density).toInt(), Color.WHITE)
            }
            dot.elevation = if (picked) 6 * density else 0f
            dot.contentDescription = if (picked) "Màu đang chọn" else "Màu"
            val params = LinearLayout.LayoutParams(size, size)
            params.setMargins(gap, gap, gap, gap)
            dot.layoutParams = params
            dot.setOnClickListener {
                color = c
                buildColors()
            }
            colors.addView(dot)
        }
    }

    private fun save() {
        val value = text.text.toString().trim()
        if (!noteMode && value.isEmpty()) {
            text.error = "Nhập tên Task"
            return
        }
        if (noteMode && !knownDayData) {
            AlertDialog.Builder(this)
                .setTitle("Chưa tải xong Note ngày")
                .setMessage("Nếu ngày này đã có Note, lưu ngay có thể ghi đè nội dung cũ. Bạn muốn làm gì?")
                .setNeutralButton("Mở app") { _, _ -> openInApp() }
                .setNegativeButton("Hủy", null)
                .setPositiveButton("Vẫn lưu") { _, _ -> commitSave(value) }
                .show()
            return
        }
        commitSave(value)
    }

    private fun commitSave(value: String) {
        val uri = if (noteMode) {
            Uri.parse("tickandtask://daynote").buildUpon()
                .appendQueryParameter("date", date)
                .appendQueryParameter("body", value)
                .appendQueryParameter("color", (color.toLong() and 0xFFFFFFFFL).toString())
                .build()
        } else {
            Uri.parse("tickandtask://addtask").buildUpon()
                .appendQueryParameter("date", date)
                .appendQueryParameter("title", value)
                .build()
        }
        send(uri)
        Toast.makeText(
            this,
            if (noteMode) "Đã lưu Note ngày" else "Đã thêm Task",
            Toast.LENGTH_SHORT,
        ).show()
        finish()
    }

    /** Runs the change in Dart in the background, like a widget tap. */
    private fun send(uri: Uri) {
        WidgetActionReceiver.dispatch(this, uri)
    }

    companion object {

        /** Same as projectPalette in lib/app/theme.dart. */
        private val PALETTE = longArrayOf(
            0xFF1E66D0, 0xFF2E9E5B, 0xFF8A4FD8, 0xFFD9571C,
            0xFFD23F7A, 0xFF0F9AA8, 0xFFB8860B, 0xFF6B7280,
            0xFFC62828, 0xFF3949AB, 0xFF00796B, 0xFF558B2F,
            0xFFEF6C00, 0xFF6D4C41, 0xFF0277BD, 0xFFAD1457,
        ).map { it.toInt() }

        /** Purple, as defaultDayNoteColor in the app. */
        private val DEFAULT_COLOR = 0xFF8A4FD8.toInt()

        /** Opens the window for [date]; [note] starts on Note ngày. */
        fun pendingIntent(
            context: Context,
            date: String,
            label: String,
            note: Boolean,
            body: String,
            color: Int?,
            known: Boolean = true,
        ): PendingIntent {
            val uri = Uri.parse("tickandtask://quick").buildUpon()
                .appendQueryParameter("date", date)
                .appendQueryParameter("mode", if (note) "note" else "task")
                .appendQueryParameter("label", label)
                .appendQueryParameter("body", body)
                .appendQueryParameter("known", if (known) "1" else "0")
            if (color != null) {
                uri.appendQueryParameter("color", (color.toLong() and 0xFFFFFFFFL).toString())
            }
            val intent = Intent(context, QuickAddActivity::class.java)
            intent.data = uri.build()
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
            return PendingIntent.getActivity(
                context,
                if (note) 1 else 0,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
    }
}
