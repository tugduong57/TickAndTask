import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

import '../core/dates.dart';
import '../core/format.dart';
import '../data/db/database.dart';
import '../domain/task_rules.dart';

/// Which month the "Lịch" widget shows and which day is picked on it.
///
/// Kept in the widget's own storage, so taps on the home screen move it
/// without opening the app. A pick older than [stale] falls back to today:
/// the widget opens on today the next time it is looked at.
@immutable
class CalendarWidgetState {
  const CalendarWidgetState({
    required this.month,
    required this.selected,
    required this.at,
  });

  /// First day of the shown month.
  final DateTime month;
  final DateTime selected;

  /// When it was last moved by a tap.
  final DateTime at;

  static const stale = Duration(hours: 1);

  factory CalendarWidgetState.today(DateTime now) => CalendarWidgetState(
    month: DateTime(now.year, now.month),
    selected: dateOnly(now),
    at: now,
  );

  /// Reads what [save] wrote; today when missing, broken or [stale].
  factory CalendarWidgetState.decode(String? json, DateTime now) {
    if (json == null || json.isEmpty) return CalendarWidgetState.today(now);
    try {
      final m = jsonDecode(json) as Map<String, Object?>;
      final at = DateTime.fromMillisecondsSinceEpoch(m['at']! as int);
      if (now.difference(at) > stale ||
          at.isAfter(now.add(const Duration(seconds: 5)))) {
        return CalendarWidgetState.today(now);
      }
      final selected = parseDateKey(m['selected']! as String);
      final month = parseDateKey('${m['month']! as String}-01');
      return CalendarWidgetState(month: month, selected: selected, at: at);
    } on Object {
      return CalendarWidgetState.today(now);
    }
  }

  String encode() => jsonEncode({
    'month': dateKey(month).substring(0, 7),
    'selected': dateKey(selected),
    'at': at.millisecondsSinceEpoch,
  });

  /// [months] earlier or later; picks the 1st, or today in today's month.
  CalendarWidgetState shift(int months, DateTime now) {
    final m = DateTime(month.year, month.month + months);
    final pick = m.year == now.year && m.month == now.month ? dateOnly(now) : m;
    return CalendarWidgetState(month: m, selected: pick, at: now);
  }

  CalendarWidgetState pick(DateTime day, DateTime now) => CalendarWidgetState(
    month: DateTime(day.year, day.month),
    selected: dateOnly(day),
    at: now,
  );
}

/// Maximum tasks serialized per day for the scrollable widget list and native
/// day popup; matches CalendarWidgetProvider.MAX_TASK_ROWS.
const calendarWidgetTaskRows = 50;

const _maxWidgetNoteChars = 600;

/// Everything the "Lịch" widget draws, as JSON for
/// CalendarWidgetProvider.kt. Always emits 42 cells (6 full weeks) so there
/// is never an empty blank row on 5-week months.
Map<String, Object?> buildCalendarWidget({
  required List<Task> tasks,
  required Map<String, DayNote> notes,
  required DateTime now,
  required CalendarWidgetState state,
  bool mondayFirst = true,
  Map<String, Project> projects = const {},
  Map<String, ProjectGroup> groups = const {},
}) {
  final byDay = <String, List<Task>>{};
  for (final t in tasks) {
    if (t.deletedAt != null || t.deadlineDate == null) continue;
    (byDay[t.deadlineDate!] ??= []).add(t);
  }
  final days = [...monthGridDays(state.month, mondayFirst: mondayFirst)];
  while (days.length < 42) {
    days.add(addDays(days.last, 1));
  }
  final labels = mondayFirst
      ? weekdayShort
      : [weekdayShort.last, ...weekdayShort.take(6)];

  List<int> taskSegments(List<Task> dayTasks) {
    var green = 0;
    var red = 0;
    var gray = 0;
    var open = 0;
    for (final t in dayTasks) {
      switch (dotKindOf(t, now)) {
        case DotKind.success:
          green++;
        case DotKind.overdue:
        case DotKind.failed:
          red++;
        case DotKind.pass:
          gray++;
        case DotKind.open:
          open++;
      }
    }
    return [green, red, gray, open];
  }

  Map<String, Object?> buildDay(DateTime d) {
    final key = dateKey(d);
    final dayTasks = [...?byDay[key]]
      ..sort((a, b) => compareForList(a, b, now));
    final note = notes[key];
    final open = dayTasks.where((t) => !t.isClosed).length;
    final dots = dayDots(dayTasks, now);
    final segs = taskSegments(dayTasks);
    return {
      'date': key,
      'title': [
        formatShortDay(d),
        if (dayTasks.isNotEmpty) '$open/${dayTasks.length} việc chưa xong',
      ].join(' · '),
      'note': note?.body,
      'noteColor': note?.color,
      'mark': dots.isEmpty ? null : dots.first.index,
      'segs': segs,
      'hasData': true,
      'total': dayTasks.length,
      'open': open,
      'tasks': [
        for (final t in dayTasks.take(calendarWidgetTaskRows))
          () {
            final project = projectLabelOf(t, projects, groups);
            final pColor = projectColorOf(t, projects, groups);
            final rawNote = t.noteText.trim();
            final truncated = rawNote.length > _maxWidgetNoteChars;
            final shownNote = truncated
                ? rawNote.substring(0, _maxWidgetNoteChars).trimRight()
                : rawNote;
            final overdue = t.isOverdue(now);
            return {
              'id': t.id,
              'date': key,
              'title': t.title.isEmpty ? '(Chưa có tên)' : t.title,
              'meta': [
                if (overdue)
                  'Quá giờ ${t.deadlineTime ?? ''}'.trim()
                else if (t.deadlineTime != null)
                  t.deadlineTime!,
                ?project,
              ].join(' · '),
              if (t.deadlineTime != null) 'time': t.deadlineTime,
              'project': ?project,
              'projectColor': ?pColor,
              if (shownNote.isNotEmpty) 'note': shownNote,
              if (truncated) 'noteTruncated': true,
              'status': t.status.name,
              'kind': dotKindOf(t, now).index,
            };
          }(),
      ],
      'more': dayTasks.length > calendarWidgetTaskRows
          ? dayTasks.length - calendarWidgetTaskRows
          : 0,
      'empty': isSameDay(d, now)
          ? 'Hôm nay chưa có việc'
          : 'Ngày này chưa có việc',
    };
  }

  final cells = [
    for (final d in days)
      () {
        final key = dateKey(d);
        final dayTasks = byDay[key] ?? const [];
        final dots = dayDots(dayTasks, now);
        final open = dayTasks.where((t) => !t.isClosed).length;
        return {
          'date': key,
          'n': d.day,
          'in': d.month == state.month.month,
          'today': isSameDay(d, now),
          'sel': isSameDay(d, state.selected),
          'ring': notes[key]?.color,
          // Most pressing status index kept for legacy callers.
          'mark': dots.isEmpty ? null : dots.first.index,
          // Ordered segment counts for the outer circular Task ring:
          // [success(green), overdue+failed(red), pass(gray), open(blue)].
          'segs': taskSegments(dayTasks),
          'total': dayTasks.length,
          'open': open,
        };
      }(),
  ];

  // Compact multi-month cache (±2 months around visible month + today's month)
  // storing every day that has Tasks or a Note ngày so month switching and
  // midnight rollovers on Android never flash or lose data before Dart wakes.
  final windowStart = DateTime(state.month.year, state.month.month - 2, 1);
  final windowEnd = DateTime(state.month.year, state.month.month + 3, 0);
  final todayStart = DateTime(now.year, now.month - 1, 1);
  final todayEnd = DateTime(now.year, now.month + 2, 0);
  bool inCacheWindow(DateTime d) =>
      (!d.isBefore(windowStart) && !d.isAfter(windowEnd)) ||
      (!d.isBefore(todayStart) && !d.isAfter(todayEnd));

  final cachedKeys = <String>{
    for (final k in byDay.keys)
      if (inCacheWindow(parseDateKey(k))) k,
    for (final k in notes.keys)
      if (inCacheWindow(parseDateKey(k))) k,
  };

  return {
    'month': dateKey(state.month).substring(0, 7),
    'today': dateKey(now),
    'updatedAt': now.millisecondsSinceEpoch,
    'stateAt': state.at.millisecondsSinceEpoch,
    'title': '${monthTitle(state.month)} ${state.month.year}',
    'weekdays': labels,
    'weeks': days.length ~/ 7,
    'cells': cells,
    'day': buildDay(state.selected),
    'days': {for (final d in days) dateKey(d): buildDay(d)},
    'cache': {for (final k in cachedKeys) k: buildDay(parseDateKey(k))},
  };
}

/// Pushes the "Lịch" widget. No-op outside Android.
abstract final class CalendarWidget {
  static const _provider =
      'com.tugduong57.tick_and_task.CalendarWidgetProvider';

  /// Widget storage keys, shared with CalendarWidgetProvider.kt.
  static const stateKey = 'cal_state';
  static const dataKey = 'cal_json';

  static bool get supported => !kIsWeb && Platform.isAndroid;

  static Future<CalendarWidgetState> readState(DateTime now) async {
    if (!supported) return CalendarWidgetState.today(now);
    try {
      return CalendarWidgetState.decode(
        await HomeWidget.getWidgetData<String>(stateKey),
        now,
      );
    } on Object {
      return CalendarWidgetState.today(now);
    }
  }

  static Future<void> saveState(CalendarWidgetState state) async {
    if (!supported) return;
    await HomeWidget.saveWidgetData<String>(stateKey, state.encode());
  }

  /// Redraws the widget from the data, keeping its month and picked day.
  /// Guards against overwriting a newer state written concurrently by Kotlin.
  static Future<void> refresh({
    required List<Task> tasks,
    required Map<String, DayNote> notes,
    required DateTime now,
    bool mondayFirst = true,
    Map<String, Project> projects = const {},
    Map<String, ProjectGroup> groups = const {},
    CalendarWidgetState? state,
  }) async {
    if (!supported) return;
    var s = state ?? await readState(now);
    var payload = buildCalendarWidget(
      tasks: tasks,
      notes: notes,
      now: now,
      state: s,
      mondayFirst: mondayFirst,
      projects: projects,
      groups: groups,
    );
    // Re-check cal_state right before saving so a tap handled synchronously
    // on Android while Dart was computing is never reverted.
    if (state == null) {
      final latest = await readState(now);
      if (latest.at.isAfter(s.at)) {
        s = latest;
        payload = buildCalendarWidget(
          tasks: tasks,
          notes: notes,
          now: now,
          state: s,
          mondayFirst: mondayFirst,
          projects: projects,
          groups: groups,
        );
      }
    }
    await update(payload);
  }

  static Future<void> update(Map<String, Object?> content) async {
    if (!supported) return;
    try {
      await HomeWidget.saveWidgetData<String>(dataKey, jsonEncode(content));
      await HomeWidget.updateWidget(qualifiedAndroidName: _provider);
    } on Object catch (e) {
      debugPrint('Calendar widget update failed: $e');
    }
  }
}
