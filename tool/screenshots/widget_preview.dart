// Faithful 1:1 Flutter redraw of android/app/src/main/res/layout/today_widget.xml
// and today_item_{task,empty}.xml, fed by buildTodayWidgetJson().
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tick_and_task/domain/task_rules.dart';
import 'package:tick_and_task/state/providers.dart';
import 'package:tick_and_task/widget/today_widget.dart';

import 'calendar_widget_preview.dart';

class WidgetPreview extends StatelessWidget {
  const WidgetPreview({
    super.key,
    required this.container,
    this.dark = false,
    this.widgetHeight = 260,
    this.label,
  });

  final ProviderContainer container;
  final bool dark;
  final double widgetHeight;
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
              final data = buildTodayWidgetJson(
                ref.watch(tasksProvider).value ?? const [],
                ref.watch(nowProvider),
                projects: ref.watch(projectMapProvider),
                groups: ref.watch(groupMapProvider),
              );
              return _HomeScreen(
                data: data,
                p: p,
                dark: dark,
                widgetHeight: widgetHeight,
                label: label,
              );
            },
          ),
        ),
      ),
    );
  }
}

class _HomeScreen extends StatelessWidget {
  const _HomeScreen({
    required this.data,
    required this.p,
    required this.dark,
    required this.widgetHeight,
    this.label,
  });

  final Map<String, Object?> data;
  final WidgetPalette p;
  final bool dark;
  final double widgetHeight;
  final String? label;

  @override
  Widget build(BuildContext context) {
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
      padding: const EdgeInsets.fromLTRB(16, 56, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '09:41',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: 56,
              fontWeight: FontWeight.w300,
            ),
          ),
          Text(
            label ?? 'Thứ Năm, 12 tháng 11',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, fontSize: 15),
          ),
          const SizedBox(height: 28),
          SizedBox(
            height: widgetHeight,
            child: _TodayCard(data: data, p: p),
          ),
          const Spacer(),
          for (var row = 0; row < 2; row++)
            Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  for (var i = 0; i < 4; i++)
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _TodayCard extends StatelessWidget {
  const _TodayCard({required this.data, required this.p});

  final Map<String, Object?> data;
  final WidgetPalette p;

  @override
  Widget build(BuildContext context) {
    final tasks = (data['tasks']! as List).cast<Map<String, Object?>>();
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Container(
        color: p.surface,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 34,
              child: Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Row(
                  children: [
                    Text(
                      data['title']! as String,
                      style: TextStyle(
                        color: p.accent,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        height: 1,
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 6, right: 4),
                        child: Text(
                          data['summary']! as String,
                          textAlign: TextAlign.end,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: p.muted,
                            fontSize: 11.5,
                            height: 1,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 30,
                      height: 30,
                      child: Icon(Icons.refresh, size: 19, color: p.muted),
                    ),
                    SizedBox(
                      width: 30,
                      height: 30,
                      child: Icon(Icons.add, size: 20, color: p.muted),
                    ),
                  ],
                ),
              ),
            ),
            Container(
              height: 1,
              color: p.line,
              margin: const EdgeInsets.symmetric(vertical: 2),
            ),
            Expanded(
              child: ClipRect(
                child: SingleChildScrollView(
                  physics: const NeverScrollableScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (tasks.isEmpty)
                        SizedBox(
                          height: 56,
                          child: Center(
                            child: Text(
                              data['empty']! as String,
                              style: TextStyle(color: p.muted, fontSize: 13),
                            ),
                          ),
                        ),
                      for (final task in tasks) _TodayRow(task: task, p: p),
                    ],
                  ),
                ),
              ),
            ),
            SizedBox(
              height: 32,
              child: Padding(
                padding: const EdgeInsets.only(left: 2, right: 2, top: 3),
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        margin: const EdgeInsets.only(right: 4),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: p.selected,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: p.primarySoftBorder),
                        ),
                        child: Text(
                          '+ Thêm Task',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: p.primaryText,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            height: 1,
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Container(
                        margin: const EdgeInsets.only(left: 4),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: p.actionBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: p.line),
                        ),
                        child: Text(
                          'Chi tiết ngày ›',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: p.ink,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            height: 1,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TodayRow extends StatelessWidget {
  const _TodayRow({required this.task, required this.p});

  final Map<String, Object?> task;
  final WidgetPalette p;

  @override
  Widget build(BuildContext context) {
    final kind = DotKind.values[task['kind']! as int];
    final meta = (task['meta'] as String?) ?? '';
    final overdue = (task['overdue'] as bool?) ?? false;
    final hasNote = ((task['note'] as String?) ?? '').isNotEmpty;
    final open = kind == DotKind.open || kind == DotKind.overdue;
    final color = overdue ? p.overdue : p.closed;

    return SizedBox(
      height: 40,
      child: Padding(
        padding: const EdgeInsets.only(left: 2, right: 6),
        child: Row(
          children: [
            SizedBox(
              width: 38,
              height: 38,
              child: Center(
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4.5),
                    border: Border.all(color: color, width: 2),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task['title']! as String,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: open ? p.ink : p.muted,
                        fontSize: 13.5,
                        height: 1.1,
                      ),
                    ),
                    if (meta.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: overdue ? p.overdue : p.muted,
                            fontSize: 10.5,
                            height: 1.1,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Opacity(
              opacity: hasNote ? 1 : 0,
              child: Icon(Icons.notes_outlined, size: 14, color: p.muted),
            ),
          ],
        ),
      ),
    );
  }
}
