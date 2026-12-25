"""Writes height-tiered anti-bounce Calendar widget layouts:
  - calendar_widget_4r.xml (4 rows, compact)
  - calendar_widget_5r.xml (5 rows)
  - calendar_widget_6r.xml (6 rows)
  - calendar_widget_7r.xml (7 rows, tall)
  - calendar_widget.xml    (default initialLayout = 4r)

Design goals for zero resize/bounce on HyperOS/Android launchers:
  - Root FrameLayout with match_parent dimensions and solid rounded background.
  - Zero View.GONE toggling anywhere inside the widget hierarchy (use INVISIBLE
    inside fixed-size slots so tapping days, switching months, or ticking tasks
    never triggers requestLayout()).
  - Zero minHeight on cal_grid so the grid shares remaining height cleanly
    without ever overflowing or pushing cal_bottom_panel out of bounds.
  - Strictly fixed-height cal_bottom_panel containing a fixed day header row,
    a scrollable ListView (cal_list) for ALL tasks + Note ngày with fading edge
    scroll cues, and a fixed always-visible 2-button quick action strip.
  - Non-overlapping cell geometry: outer segmented circular Task ring around
    the day number (1–N tasks, no numeric badges, no bottom dots), inset
    Today/Selected disc inside the ring, and a compact haloed color dot at the
    top-right corner outside the ring when the day has a Note ngày.

Run from the repo root: python3 tool/widget/gen_calendar_layout.py
"""

from pathlib import Path

TIERS = [
    dict(
        name='4r',
        pad_h=8, pad_v=5,
        header_h=26, title_sp=13.5, icon_dp=26, icon_pad=4,
        today_w=52, today_h=20, today_sp=9.5, today_mr=8,
        wd_h=12, wd_sp=9,
        grid_pad_v=3,
        cell_dp=20, wrap_w=34, wrap_h=20, note_dp=7, num_sp=9.0,
        div_margin=2,
        bottom_h=106,
        day_h=18, day_sp=11,
        act_h=26, act_sp=10.5, act_pad_t=3,
    ),
    dict(
        name='5r',
        pad_h=10, pad_v=7,
        header_h=30, title_sp=14.5, icon_dp=28, icon_pad=5,
        today_w=56, today_h=22, today_sp=10, today_mr=8,
        wd_h=13, wd_sp=9.5,
        grid_pad_v=3,
        cell_dp=26, wrap_w=39, wrap_h=26, note_dp=8, num_sp=10.5,
        div_margin=2,
        bottom_h=152,
        day_h=22, day_sp=12,
        act_h=32, act_sp=11, act_pad_t=4,
    ),
    dict(
        name='6r',
        pad_h=10, pad_v=8,
        header_h=32, title_sp=15.5, icon_dp=30, icon_pad=5,
        today_w=58, today_h=24, today_sp=10, today_mr=8,
        wd_h=14, wd_sp=10,
        grid_pad_v=4,
        cell_dp=29, wrap_w=43, wrap_h=29, note_dp=9, num_sp=11.5,
        div_margin=3,
        bottom_h=190,
        day_h=24, day_sp=12.5,
        act_h=34, act_sp=11.5, act_pad_t=4,
    ),
    dict(
        name='7r',
        pad_h=10, pad_v=9,
        header_h=34, title_sp=16, icon_dp=32, icon_pad=6,
        today_w=60, today_h=24, today_sp=10.5, today_mr=8,
        wd_h=15, wd_sp=10.5,
        grid_pad_v=4,
        cell_dp=32, wrap_w=46, wrap_h=32, note_dp=9, num_sp=12,
        div_margin=3,
        bottom_h=276,
        day_h=24, day_sp=13,
        act_h=36, act_sp=12, act_pad_t=4,
    ),
]


def cell(i, t):
    return f'''
            <FrameLayout
                android:id="@+id/cell_{i}"
                android:layout_width="0dp"
                android:layout_height="match_parent"
                android:layout_weight="1">

                <FrameLayout
                    android:layout_width="{t['wrap_w']}dp"
                    android:layout_height="{t['wrap_h']}dp"
                    android:layout_gravity="center">

                    <FrameLayout
                        android:layout_width="{t['cell_dp']}dp"
                        android:layout_height="{t['cell_dp']}dp"
                        android:layout_gravity="center">

                        <ImageView
                            android:id="@+id/ring_{i}"
                            android:layout_width="match_parent"
                            android:layout_height="match_parent"
                            android:importantForAccessibility="no"
                            android:scaleType="fitCenter"
                            android:visibility="invisible" />

                        <TextView
                            android:id="@+id/num_{i}"
                            android:layout_width="match_parent"
                            android:layout_height="match_parent"
                            android:gravity="center"
                            android:includeFontPadding="false"
                            android:textColor="@color/widget_ink"
                            android:textSize="{t['num_sp']}sp" />
                    </FrameLayout>

                    <FrameLayout
                        android:id="@+id/note_{i}"
                        android:layout_width="{t['note_dp']}dp"
                        android:layout_height="{t['note_dp']}dp"
                        android:layout_gravity="top|end"
                        android:background="@drawable/cal_note_halo"
                        android:visibility="invisible">

                        <ImageView
                            android:id="@+id/note_dot_{i}"
                            android:layout_width="match_parent"
                            android:layout_height="match_parent"
                            android:layout_margin="1dp"
                            android:importantForAccessibility="no"
                            android:src="@drawable/cal_note_dot" />
                    </FrameLayout>
                </FrameLayout>
            </FrameLayout>'''


def week(w, t):
    cells = ''.join(cell(w * 7 + d, t) for d in range(7))
    return f'''
        <LinearLayout
            android:id="@+id/week_{w}"
            android:layout_width="match_parent"
            android:layout_height="0dp"
            android:layout_weight="1"
            android:orientation="horizontal">{cells}
        </LinearLayout>
'''


def weekday(d, t):
    return f'''
        <TextView
            android:id="@+id/wd_{d}"
            android:layout_width="0dp"
            android:layout_height="match_parent"
            android:layout_weight="1"
            android:gravity="center"
            android:includeFontPadding="false"
            android:textColor="@color/widget_muted"
            android:textSize="{t['wd_sp']}sp"
            android:textStyle="bold" />'''


def icon(id_, src, desc, t):
    return f'''
        <ImageView
            android:id="@+id/{id_}"
            android:layout_width="{t['icon_dp']}dp"
            android:layout_height="{t['icon_dp']}dp"
            android:contentDescription="{desc}"
            android:padding="{t['icon_pad']}dp"
            android:src="@drawable/{src}" />
'''


def render(t):
    return f'''<?xml version="1.0" encoding="utf-8"?>
<!-- "Lịch" widget ({t['name']}); filled by CalendarWidgetProvider.kt.
     Generated by tool/widget/gen_calendar_layout.py: edit that, not this.
     Zero View.GONE toggling, zero minHeight on cal_grid, fixed cal_bottom_panel
     with scrollable ListView so tapping never resizes or bounces the widget. -->
<FrameLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:id="@+id/cal_root"
    android:layout_width="match_parent"
    android:layout_height="match_parent"
    android:background="@drawable/widget_background">

    <LinearLayout
        android:layout_width="match_parent"
        android:layout_height="match_parent"
        android:orientation="vertical"
        android:paddingLeft="{t['pad_h']}dp"
        android:paddingTop="{t['pad_v']}dp"
        android:paddingRight="{t['pad_h']}dp"
        android:paddingBottom="{t['pad_v']}dp">

        <LinearLayout
            android:layout_width="match_parent"
            android:layout_height="{t['header_h']}dp"
            android:gravity="center_vertical"
            android:orientation="horizontal">

            <TextView
                android:id="@+id/cal_title"
                android:layout_width="0dp"
                android:layout_height="match_parent"
                android:layout_weight="1"
                android:ellipsize="end"
                android:gravity="center_vertical"
                android:includeFontPadding="false"
                android:maxLines="1"
                android:paddingStart="6dp"
                android:textColor="@color/widget_accent"
                android:textSize="{t['title_sp']}sp"
                android:textStyle="bold" />

            <TextView
                android:id="@+id/cal_today_btn"
                android:layout_width="{t['today_w']}dp"
                android:layout_height="{t['today_h']}dp"
                android:layout_marginEnd="{t['today_mr']}dp"
                android:background="@drawable/cal_today_pill"
                android:ellipsize="end"
                android:gravity="center"
                android:includeFontPadding="false"
                android:maxLines="1"
                android:text="Hôm nay"
                android:textColor="@color/widget_primary_text"
                android:textSize="{t['today_sp']}sp"
                android:textStyle="bold"
                android:visibility="invisible" />
{icon('cal_prev', 'ic_widget_prev', 'Tháng trước', t)}{icon('cal_next', 'ic_widget_next', 'Tháng sau', t)}{icon('cal_refresh', 'ic_widget_refresh', 'Làm mới', t)}{icon('cal_add', 'ic_widget_add', 'Thêm', t)}
        </LinearLayout>

        <LinearLayout
            android:layout_width="match_parent"
            android:layout_height="{t['wd_h']}dp"
            android:orientation="horizontal">{''.join(weekday(d, t) for d in range(7))}
        </LinearLayout>

        <LinearLayout
            android:id="@+id/cal_grid"
            android:layout_width="match_parent"
            android:layout_height="0dp"
            android:layout_weight="1"
            android:orientation="vertical"
            android:paddingTop="{t['grid_pad_v']}dp"
            android:paddingBottom="{t['grid_pad_v']}dp">{''.join(week(w, t) for w in range(6))}
        </LinearLayout>

        <FrameLayout
            android:layout_width="match_parent"
            android:layout_height="1dp"
            android:layout_marginTop="{t['div_margin']}dp"
            android:layout_marginBottom="{t['div_margin']}dp"
            android:background="@color/widget_line" />

        <LinearLayout
            android:id="@+id/cal_bottom_panel"
            android:layout_width="match_parent"
            android:layout_height="{t['bottom_h']}dp"
            android:orientation="vertical">

            <LinearLayout
                android:id="@+id/cal_day_row"
                android:layout_width="match_parent"
                android:layout_height="{t['day_h']}dp"
                android:gravity="center_vertical"
                android:orientation="horizontal"
                android:paddingStart="6dp">

                <TextView
                    android:id="@+id/cal_day_title"
                    android:layout_width="0dp"
                    android:layout_height="match_parent"
                    android:layout_weight="1"
                    android:ellipsize="end"
                    android:gravity="center_vertical"
                    android:includeFontPadding="false"
                    android:maxLines="1"
                    android:textColor="@color/widget_ink"
                    android:textSize="{t['day_sp']}sp"
                    android:textStyle="bold" />

                <TextView
                    android:id="@+id/cal_open"
                    android:layout_width="wrap_content"
                    android:layout_height="match_parent"
                    android:gravity="center_vertical"
                    android:includeFontPadding="false"
                    android:paddingStart="6dp"
                    android:paddingEnd="4dp"
                    android:text="Chi tiết ›"
                    android:textColor="@color/widget_primary"
                    android:textSize="{t['day_sp']}sp"
                    android:textStyle="bold" />
            </LinearLayout>

            <FrameLayout
                android:layout_width="match_parent"
                android:layout_height="0dp"
                android:layout_weight="1">

                <ListView
                    android:id="@+id/cal_list"
                    android:layout_width="match_parent"
                    android:layout_height="match_parent"
                    android:cacheColorHint="#00000000"
                    android:divider="@null"
                    android:dividerHeight="0dp"
                    android:fadingEdgeLength="10dp"
                    android:listSelector="#00000000"
                    android:requiresFadingEdge="vertical"
                    android:scrollbars="none" />
            </FrameLayout>

            <LinearLayout
                android:id="@+id/cal_actions"
                android:layout_width="match_parent"
                android:layout_height="{t['act_h']}dp"
                android:gravity="center_vertical"
                android:orientation="horizontal"
                android:paddingStart="2dp"
                android:paddingTop="{t['act_pad_t']}dp"
                android:paddingEnd="2dp">

                <TextView
                    android:id="@+id/cal_btn_add"
                    android:layout_width="0dp"
                    android:layout_height="match_parent"
                    android:layout_marginEnd="4dp"
                    android:layout_weight="1"
                    android:background="@drawable/cal_action_primary"
                    android:ellipsize="end"
                    android:gravity="center"
                    android:includeFontPadding="false"
                    android:maxLines="1"
                    android:text="+ Thêm Task"
                    android:textColor="@color/widget_primary_text"
                    android:textSize="{t['act_sp']}sp"
                    android:textStyle="bold" />

                <TextView
                    android:id="@+id/cal_btn_note"
                    android:layout_width="0dp"
                    android:layout_height="match_parent"
                    android:layout_marginStart="4dp"
                    android:layout_weight="1"
                    android:background="@drawable/cal_action_secondary"
                    android:ellipsize="end"
                    android:gravity="center"
                    android:includeFontPadding="false"
                    android:maxLines="1"
                    android:text="+ Note ngày"
                    android:textColor="@color/widget_ink"
                    android:textSize="{t['act_sp']}sp"
                    android:textStyle="bold" />
            </LinearLayout>
        </LinearLayout>
    </LinearLayout>
</FrameLayout>
'''


layout_dir = Path('android/app/src/main/res/layout')
for tier in TIERS:
    out = layout_dir / f"calendar_widget_{tier['name']}.xml"
    xml = render(tier)
    out.write_text(xml, encoding='utf-8')
    print(f'wrote {out}')
    if tier['name'] == '4r':
        default_out = layout_dir / 'calendar_widget.xml'
        default_out.write_text(xml, encoding='utf-8')
        print(f'wrote {default_out}')
