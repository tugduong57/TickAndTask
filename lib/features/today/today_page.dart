import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/layout.dart';
import '../../app/sizes.dart';
import '../../app/theme.dart';
import '../../core/dates.dart';
import '../../core/format.dart';
import '../../data/db/database.dart';
import '../../domain/task_rules.dart';
import '../../state/providers.dart';
import '../add/add_task_sheet.dart';
import '../common/refresh.dart';
import '../common/task_tile.dart';
import '../common/widgets.dart';
import '../day/day_note.dart';
import '../day/day_pane.dart';

/// Today screen: today's Tasks, to look at and tick.
///
/// One list: every Task due today, open ones first, finished ones below
/// with their status, all in the same place.
class TodayPage extends ConsumerWidget {
  const TodayPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(todayTasksProvider);
    final now = ref.watch(nowProvider);
    final colors = AppColors.of(context);
    final z = context.sizes;
    final text = Theme.of(context).textTheme;
    final open = tasks.where((t) => !t.isClosed).length;
    final done = tasks.length - open;

    if (!context.isCompact) {
      return _WideToday(tasks: tasks, now: now, done: done);
    }

    final today = dateOnly(now);

    // Phone: one card with the date, Note ngày, progress, and today's Tasks.
    final card = AppCard(
      margin: EdgeInsets.fromLTRB(z.space(4), z.space(3), z.space(4), 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              z.space(4),
              z.space(4),
              z.space(4),
              z.space(1),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    formatLongDay(now),
                    style: text.titleMedium?.copyWith(
                      color: colors.accentText,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (tasks.isNotEmpty)
                  Text(
                    '${tasks.length} việc',
                    style: text.labelLarge?.copyWith(
                      color: colors.inkMuted,
                      fontWeight: FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
          ),
          DayNoteCard(day: today),
          if (tasks.isNotEmpty) ...[
            DayProgress(done: done, total: tasks.length),
            SizedBox(height: z.space(1.5)),
          ],
          if (tasks.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: z.space(8)),
              child: EmptyState(
                icon: Icons.wb_sunny_outlined,
                text: 'Không có việc hôm nay.',
                actionLabel: 'Thêm Task',
                onAction: () => showAddTask(context, ref, day: today),
              ),
            ),
          // compareForList already puts closed Tasks after open ones.
          for (final t in tasks)
            TaskTile(
              key: ValueKey('today-${t.id}'),
              task: t,
              showDate: false,
              onOpen: () => openTask(context, ref, t.id),
            ),
        ],
      ),
    );

    return RefreshIndicator(
      onRefresh: () => pullToSync(context, ref),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        // Room for the floating + button.
        padding: EdgeInsets.only(bottom: z.touch * 2),
        children: [card],
      ),
    );
  }
}

class _WideToday extends ConsumerWidget {
  const _WideToday({
    required this.tasks,
    required this.now,
    required this.done,
  });

  final List<Task> tasks;
  final DateTime now;
  final int done;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final text = Theme.of(context).textTheme;
    final selectedId = ref.watch(selectedTaskProvider);
    final selection = ref.watch(selectionProvider);
    final today = dateOnly(now);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (selection.isNotEmpty) SelectionHint(count: selection.length),
        Expanded(
          child: PullToSync(
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.only(bottom: z.touch * 2),
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    z.space(4),
                    z.space(3),
                    z.space(4),
                    0,
                  ),
                  child: Text(
                    'Hôm nay',
                    style: text.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    z.space(4),
                    z.space(1),
                    z.space(4),
                    0,
                  ),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: formatLongDay(now),
                          style: text.titleSmall?.copyWith(
                            color: colors.accentText,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        TextSpan(
                          text: '  ·  ${tasks.length} việc',
                          style: text.bodyMedium?.copyWith(
                            color: colors.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                DayNoteCard(day: today),
                if (tasks.isNotEmpty)
                  DayProgress(done: done, total: tasks.length),
                if (tasks.isNotEmpty) SizedBox(height: z.space(2)),
                if (tasks.isEmpty)
                  Padding(
                    padding: EdgeInsets.only(top: z.space(8)),
                    child: const EmptyState(
                      icon: Icons.wb_sunny_outlined,
                      text: 'Không có việc hôm nay.',
                    ),
                  ),
                for (final t in tasks)
                  TaskTile(
                    key: ValueKey('today-${t.id}'),
                    task: t,
                    showDate: false,
                    selected: t.id == selectedId,
                    onOpen: () => openTask(context, ref, t.id),
                  ),
                Padding(
                  padding: EdgeInsets.all(z.space(4)),
                  child: AddTaskButton(
                    onTap: () => showAddTask(context, ref, day: today),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
