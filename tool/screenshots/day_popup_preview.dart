// Faithful 1:1 Flutter redraw of android/app/src/main/res/layout/day_tasks_popup.xml
// and DayTasksActivity.kt, fed by buildCalendarWidget().
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tick_and_task/domain/task_rules.dart';
import 'package:tick_and_task/state/providers.dart';
import 'package:tick_and_task/widget/calendar_widget.dart';

import 'calendar_widget_preview.dart';

class DayPopupPreview extends StatelessWidget {
  const DayPopupPreview({
    super.key,
    required this.container,
    this.day,
    this.expandedIndex = 0,
    this.dark = false,
    this.label,
  });

  final ProviderContainer container;
  final DateTime? day;
  final int? expandedIndex;
  final bool dark;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final p = dark ? WidgetPalette.dark : WidgetPalette.light;
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Roboto'),
        home: Material(
          child: Consumer(
            builder: (context, ref, _) {
              final now = ref.watch(nowProvider);
              var state = CalendarWidgetState.today(now);
              if (day != null) state = state.pick(day!, now);
              final data = buildCalendarWidget(
                tasks: ref.watch(tasksProvider).value ?? const [],
                notes: ref.watch(dayNoteMapProvider),
                now: now,
                state: state,
                projects: ref.watch(projectMapProvider),
                groups: ref.watch(groupMapProvider),
              );
              return _PopupScreen(
                dayObj: data['day']! as Map<String, Object?>,
                expandedIndex: expandedIndex,
                p: p,
                dark: dark,
              );
            },
          ),
        ),
      ),
    );
  }
}

class _PopupScreen extends StatelessWidget {
  const _PopupScreen({
    required this.dayObj,
    required this.expandedIndex,
    required this.p,
    required this.dark,
  });

  final Map<String, Object?> dayObj;
  final int? expandedIndex;
  final WidgetPalette p;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final rawTitle = dayObj['title']! as String;
    final baseDayTitle = rawTitle.split(' · ').first;
    final tasks = (dayObj['tasks']! as List).cast<Map<String, Object?>>();
    final noteColor = dayObj['noteColor'] as int?;
    final noteText = (dayObj['note'] as String?) ?? '';
    final hasNote = noteColor != null;
    final openCount = tasks.where((t) {
      final k = DotKind.values[t['kind']! as int];
      return k == DotKind.open || k == DotKind.overdue;
    }).length;
    final total = tasks.length;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0xFF1A2230), Color(0xFF0E131B)]
              : const [Color(0xFF4B6476), Color(0xFF2E3D48)],
        ),
      ),
      child: Container(
        color: Colors.black.withValues(alpha: 0.45),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 731),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Container(
              color: p.surface,
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              baseDayTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: p.accent,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              total == 0
                                  ? 'Chưa có việc nào'
                                  : '$openCount/$total việc chưa xong',
                              style: TextStyle(color: p.muted, fontSize: 12.5),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        height: 32,
                        margin: const EdgeInsets.only(right: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: p.selected,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          'Mở app ›',
                          style: TextStyle(
                            color: p.primary,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 34,
                        height: 34,
                        child: Icon(Icons.close, size: 20, color: p.muted),
                      ),
                    ],
                  ),
                  if (hasNote)
                    Container(
                      margin: const EdgeInsets.only(top: 10),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.noteBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: p.line),
                      ),
                      child: IntrinsicHeight(
                        child: Row(
                          children: [
                            Container(
                              width: 4,
                              constraints: const BoxConstraints(minHeight: 20),
                              decoration: BoxDecoration(
                                color: Color(noteColor),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Note ngày · chạm để sửa',
                                    style: TextStyle(
                                      color: p.muted,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    noteText.isEmpty
                                        ? 'Ngày đã khoanh tròn'
                                        : noteText,
                                    style: TextStyle(
                                      color: noteText.isEmpty ? p.muted : p.ink,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 10),
                  Flexible(
                    child: ClipRect(
                      child: SingleChildScrollView(
                        physics: const NeverScrollableScrollPhysics(),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < tasks.length; i++)
                              _TaskCard(
                                task: tasks[i],
                                expanded: expandedIndex == i,
                                p: p,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 40,
                    child: Row(
                      children: [
                        Expanded(
                          child: Container(
                            margin: const EdgeInsets.only(right: 6),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: p.selected,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: p.primarySoftBorder),
                            ),
                            child: Text(
                              '+ Thêm Task',
                              style: TextStyle(
                                color: p.primaryText,
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Container(
                            margin: const EdgeInsets.only(left: 6),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: p.actionBg,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: p.line),
                            ),
                            child: Text(
                              hasNote ? 'Sửa Note' : '+ Note ngày',
                              style: TextStyle(
                                color: p.ink,
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TaskCard extends StatelessWidget {
  const _TaskCard({
    required this.task,
    required this.expanded,
    required this.p,
  });

  final Map<String, Object?> task;
  final bool expanded;
  final WidgetPalette p;

  String _vnDate(String key) {
    final parts = key.split('-');
    return parts.length == 3 ? '${parts[2]}/${parts[1]}/${parts[0]}' : key;
  }

  @override
  Widget build(BuildContext context) {
    final kind = DotKind.values[task['kind']! as int];
    final status = (task['status'] as String?) ?? 'open';
    final isOpen = kind == DotKind.open || kind == DotKind.overdue;
    final isOverdue = kind == DotKind.overdue;
    final meta = (task['meta'] as String?) ?? '';
    final time = (task['time'] as String?) ?? '';
    final date = (task['date'] as String?) ?? '';
    final project = (task['project'] as String?) ?? '';
    final projectColor = task['projectColor'] as int?;
    final note = (task['note'] as String?) ?? '';

    final (Color tickColor, bool filled, IconData? icon) = switch (kind) {
      DotKind.open => (p.closed, false, null),
      DotKind.overdue => (p.overdue, false, null),
      DotKind.success => (p.success, true, Icons.check),
      DotKind.failed => (p.overdue, true, Icons.close),
      DotKind.pass => (p.closed, true, Icons.remove),
    };

    final (String bText, Color bBg, Color bFg) = switch (kind) {
      DotKind.overdue => ('Quá hạn', p.overdueSoft, p.overdue),
      DotKind.success => ('Success', p.successSoft, p.success),
      DotKind.failed => ('Failed', p.overdueSoft, p.overdue),
      DotKind.pass => ('Pass', p.passSoft, p.muted),
      DotKind.open => ('Đang mở', p.surface, p.muted),
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(8, 8, 10, 8),
      decoration: BoxDecoration(
        color: expanded ? p.selected : p.cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: expanded ? p.primarySoftBorder : p.line,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SizedBox(
                width: 40,
                height: 40,
                child: Center(
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: filled ? tickColor : null,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: tickColor, width: 2),
                    ),
                    child: icon == null
                        ? null
                        : Icon(icon, size: 15, color: Colors.white),
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 2, right: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        task['title']! as String,
                        style: TextStyle(
                          color: isOpen ? p.ink : p.muted,
                          fontSize: 14.5,
                          decoration: isOpen
                              ? null
                              : TextDecoration.lineThrough,
                        ),
                      ),
                      if (meta.isNotEmpty || note.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Row(
                            children: [
                              if (projectColor != null && project.isNotEmpty)
                                Container(
                                  width: 7,
                                  height: 7,
                                  margin: const EdgeInsets.only(right: 5),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Color(projectColor),
                                  ),
                                ),
                              if (meta.isNotEmpty)
                                Expanded(
                                  child: Text(
                                    meta,
                                    maxLines: expanded ? 3 : 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: isOverdue ? p.overdue : p.muted,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: bBg,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      bText,
                      style: TextStyle(
                        color: bFg,
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  if (note.isNotEmpty && !expanded)
                    Padding(
                      padding: const EdgeInsets.only(top: 4, right: 2),
                      child: Icon(
                        Icons.notes_outlined,
                        size: 14,
                        color: p.muted,
                      ),
                    ),
                ],
              ),
            ],
          ),
          if (expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 4, 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    height: 1,
                    color: p.line,
                    margin: const EdgeInsets.only(bottom: 8),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      time.isNotEmpty
                          ? 'Ngày hạn: ${_vnDate(date)} · $time'
                          : 'Ngày hạn: ${_vnDate(date)}',
                      style: TextStyle(color: p.muted, fontSize: 12),
                    ),
                  ),
                  if (note.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.line),
                      ),
                      child: Text(
                        note,
                        style: TextStyle(color: p.ink, fontSize: 13),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(left: 2, bottom: 4),
                    child: Text(
                      'Trạng thái',
                      style: TextStyle(
                        color: p.muted,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      _chip('Mở lại', status == 'open', p.ink, 5),
                      _chip('Success', status == 'success', p.success, 5),
                      _chip('Failed', status == 'failed', p.overdue, 5),
                      _chip('Pass', status == 'pass', p.muted, 0),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.only(left: 2, bottom: 4),
                    child: Text(
                      'Dời hạn nhanh',
                      style: TextStyle(
                        color: p.muted,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      _chip('Ngày mai', false, p.primaryText, 5),
                      _chip('+1 tuần', false, p.primaryText, 5),
                      _chip('Xóa hạn', false, p.overdue, 0),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Mở chi tiết & chat trong app ›',
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      color: p.primary,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _chip(String label, bool active, Color accent, double endMargin) =>
      Expanded(
        child: Container(
          margin: EdgeInsets.only(right: endMargin),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? accent : p.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: active ? accent : p.line),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: active ? p.onBadge : accent,
              fontSize: 11.5,
              fontWeight: active ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ),
      );
}
