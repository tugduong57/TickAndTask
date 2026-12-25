import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

import '../core/dates.dart';
import '../core/format.dart';
import '../data/db/database.dart';
import '../domain/task_rules.dart';

/// One row of the "Hôm nay" home screen widget.
@immutable
class WidgetRow {
  const WidgetRow(this.id, this.title, this.meta, {this.overdue = false});

  final String id;
  final String title;
  final String meta;
  final bool overdue;
}

/// What the widget shows: today's open Tasks by time, like the Hôm nay tab.
/// Overdue Tasks of earlier days are left to the Task tab. Rows beyond
/// [rows] are counted in [more].
class WidgetContent {
  const WidgetContent(this.rows, this.summary, this.more);

  final List<WidgetRow> rows;
  final String summary;
  final int more;
}

/// Rows on the legacy widget summary; kept for compatibility.
const widgetRows = 5;

/// Maximum rows serialized in `today_json` for the scrollable "Hôm nay" list.
const todayWidgetMaxRows = 50;

const _maxTodayNoteChars = 600;

WidgetContent buildWidgetContent(
  List<Task> tasks,
  DateTime now, {
  Map<String, Project> projects = const {},
  Map<String, ProjectGroup> groups = const {},
}) {
  final todayKey = dateKey(now);
  final open = [
    for (final t in tasks)
      if (t.deletedAt == null && !t.isClosed && t.deadlineDate == todayKey) t,
  ]..sort((a, b) => compareForList(a, b, now));
  final done = tasks
      .where((t) => t.deletedAt == null && t.isClosed)
      .where((t) => t.deadlineDate == todayKey)
      .length;
  final rows = [
    for (final t in open.take(widgetRows))
      WidgetRow(
        t.id,
        t.title,
        [
          if (t.isOverdue(now))
            'Quá giờ ${t.deadlineTime ?? ''}'.trim()
          else if (t.deadlineTime != null)
            t.deadlineTime!,
          ?projectLabelOf(t, projects, groups),
        ].join(' · '),
        overdue: t.isOverdue(now),
      ),
  ];
  final summary = [
    if (done > 0) '$done đã xong',
    formatShortDay(now),
  ].join(' · ');
  return WidgetContent(rows, summary, open.length - rows.length);
}

/// Full JSON payload for the scrollable "Hôm nay" widget and native detail
/// popup (`TodayWidgetProvider.kt`). Includes all open tasks due today.
Map<String, Object?> buildTodayWidgetJson(
  List<Task> tasks,
  DateTime now, {
  Map<String, Project> projects = const {},
  Map<String, ProjectGroup> groups = const {},
}) {
  final todayKey = dateKey(now);
  final todayAll = [
    for (final t in tasks)
      if (t.deletedAt == null && t.deadlineDate == todayKey) t,
  ]..sort((a, b) => compareForList(a, b, now));
  final openCount = todayAll.where((t) => !t.isClosed).length;
  final doneCount = todayAll.length - openCount;
  final summary = [
    if (doneCount > 0) '$doneCount đã xong',
    formatShortDay(now),
  ].join(' · ');
  final openTasks = [
    for (final t in todayAll)
      if (!t.isClosed) t,
  ];
  return {
    'date': todayKey,
    'title': 'Hôm nay',
    'summary': summary,
    'open': openCount,
    'done': doneCount,
    'total': todayAll.length,
    'empty': 'Không còn việc nào hôm nay',
    'tasks': [
      for (final t in openTasks.take(todayWidgetMaxRows))
        () {
          final project = projectLabelOf(t, projects, groups);
          final pColor = projectColorOf(t, projects, groups);
          final rawNote = t.noteText.trim();
          final truncated = rawNote.length > _maxTodayNoteChars;
          final shownNote = truncated
              ? rawNote.substring(0, _maxTodayNoteChars).trimRight()
              : rawNote;
          final overdue = t.isOverdue(now);
          return {
            'id': t.id,
            'date': todayKey,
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
            'overdue': overdue,
          };
        }(),
    ],
  };
}

/// Pushes [content] to the Android widget. No-op elsewhere.
abstract final class TodayWidget {
  static const _provider = 'com.tugduong57.tick_and_task.TodayWidgetProvider';
  static const dataKey = 'today_json';

  static bool get supported => !kIsWeb && Platform.isAndroid;

  static Future<void> update(
    WidgetContent content, {
    Map<String, Object?>? jsonPayload,
  }) async {
    if (!supported) return;
    try {
      await HomeWidget.saveWidgetData<String>('title', 'Hôm nay');
      await HomeWidget.saveWidgetData<String>('summary', content.summary);
      await HomeWidget.saveWidgetData<int>('count', content.rows.length);
      await HomeWidget.saveWidgetData<int>('more', content.more);
      await HomeWidget.saveWidgetData<String>(
        'empty',
        'Không còn việc nào hôm nay',
      );
      for (var i = 0; i < content.rows.length; i++) {
        final r = content.rows[i];
        await HomeWidget.saveWidgetData<String>('id_$i', r.id);
        await HomeWidget.saveWidgetData<String>('title_$i', r.title);
        await HomeWidget.saveWidgetData<String>('meta_$i', r.meta);
        await HomeWidget.saveWidgetData<bool>('overdue_$i', r.overdue);
        await HomeWidget.saveWidgetData<bool>('ticked_$i', false);
      }
      if (jsonPayload != null) {
        await HomeWidget.saveWidgetData<String>(
          dataKey,
          jsonEncode(jsonPayload),
        );
      }
      await HomeWidget.updateWidget(qualifiedAndroidName: _provider);
    } on Object catch (e) {
      debugPrint('Widget update failed: $e');
    }
  }
}
