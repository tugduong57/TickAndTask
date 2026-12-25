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
import '../detail/task_detail.dart';
import '../help/shortcuts_help.dart';
import 'day_note.dart';

/// Opens a Task: a new page on phones, the detail pane elsewhere.
void openTask(BuildContext context, WidgetRef ref, String id) {
  ref.read(selectedTaskProvider.notifier).set(id);
  if (context.isCompact) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => TaskDetailPage(taskId: id)));
  }
}

/// List Task of the selected day, or Tasks without a Deadline.
class DayPane extends ConsumerWidget {
  const DayPane({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showNoDeadline =
        !context.isCompact && ref.watch(showNoDeadlineProvider);
    final day = ref.watch(selectedDateProvider);
    final noDeadline = ref.watch(noDeadlineTasksProvider);
    final selected = ref.watch(selectionProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!context.isCompact && selected.isNotEmpty)
          SelectionHint(count: selected.length),
        if (!context.isCompact)
          Padding(
            padding: EdgeInsets.fromLTRB(
              context.space(4),
              context.space(3),
              context.space(4),
              0,
            ),
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: false, label: Text(formatShortDay(day))),
                ButtonSegment(
                  value: true,
                  label: Text('Không hạn ${noDeadline.length}'),
                ),
              ],
              selected: {showNoDeadline},
              onSelectionChanged: (v) =>
                  ref.read(showNoDeadlineProvider.notifier).set(v.first),
            ),
          ),
        Expanded(
          child: showNoDeadline
              ? _NoDeadlineList(tasks: noDeadline)
              : const _DayList(),
        ),
      ],
    );
  }
}

class _DayList extends ConsumerWidget {
  const _DayList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(selectedDateProvider);
    final now = ref.watch(nowProvider);
    final tasks = ref.watch(dayTasksProvider);
    final selectedId = ref.watch(selectedTaskProvider);
    final colors = AppColors.of(context);
    final key = dateKey(day);
    final overdue = [
      for (final t in tasks)
        if (t.isOverdue(now)) t,
    ];
    final rest = [
      for (final t in tasks)
        if (!t.isOverdue(now)) t,
    ];
    final fromBefore = overdue.where((t) => t.deadlineDate != key).length;
    final isToday = isSameDay(day, now);
    final ofDay = [
      for (final t in tasks)
        if (t.deadlineDate == key) t,
    ];
    final done = ofDay.where((t) => t.isClosed).length;
    final z = context.sizes;
    final text = Theme.of(context).textTheme;

    Widget tile(Task t) => TaskTile(
      task: t,
      selected: !context.isCompact && t.id == selectedId,
      onOpen: () => openTask(context, ref, t.id),
    );

    return PullToSync(
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        // Room under the last Task for the floating + button.
        padding: EdgeInsets.only(bottom: z.touch * 2),
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(z.space(4), z.space(4), z.space(4), 0),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: context.isCompact
                        ? '${formatLongDay(day).split(',').first}, ${formatDayMonth(day)}'
                        : formatLongDay(day),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  if (context.isCompact)
                    TextSpan(
                      text: '  ${tasks.length} việc',
                      style: text.bodyMedium?.copyWith(
                        color: colors.inkMuted,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                ],
              ),
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          if (!context.isCompact)
            Padding(
              padding: EdgeInsets.only(left: z.space(4), top: z.space(0.5)),
              child: Text(
                fromBefore > 0
                    ? '${tasks.length} việc · $fromBefore quá hạn từ trước'
                    : '${tasks.length} việc',
                style: text.bodyMedium?.copyWith(color: colors.inkMuted),
              ),
            ),
          DayNoteCard(day: day),
          if (ofDay.isNotEmpty) DayProgress(done: done, total: ofDay.length),
          if (overdue.isNotEmpty) ...[
            SectionLabel('Quá hạn', color: colors.overdue),
            for (final t in overdue) tile(t),
          ],
          if (rest.isNotEmpty) ...[
            SectionLabel(isToday ? 'Hôm nay' : formatShortDay(day)),
            for (final t in rest) tile(t),
          ],
          if (tasks.isEmpty)
            Padding(
              padding: EdgeInsets.only(top: z.space(8)),
              child: EmptyState(
                icon: Icons.event_available_outlined,
                text: 'Ngày này chưa có Task.',
                actionLabel: context.isCompact ? 'Thêm Task' : null,
                onAction: () => showAddTask(context, ref, day: day),
              ),
            ),
          if (!context.isCompact)
            Padding(
              padding: EdgeInsets.all(z.space(4)),
              child: AddTaskButton(
                onTap: () => showAddTask(context, ref, day: day),
              ),
            ),
        ],
      ),
    );
  }
}

class _NoDeadlineList extends ConsumerWidget {
  const _NoDeadlineList({required this.tasks});

  final List<Task> tasks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedId = ref.watch(selectedTaskProvider);
    return ListView(
      children: [
        for (final t in tasks)
          TaskTile(
            task: t,
            selected: t.id == selectedId,
            onOpen: () => openTask(context, ref, t.id),
          ),
        if (tasks.isEmpty)
          const EmptyState(
            icon: Icons.inbox_outlined,
            text: 'Không có Task nào thiếu Deadline.',
          ),
        Padding(
          padding: EdgeInsets.all(context.space(4)),
          child: AddTaskButton(onTap: () => showAddTask(context, ref)),
        ),
      ],
    );
  }
}

/// Desktop multi-select in a day list: Ctrl+click picks, dragging one
/// picked Task onto the calendar moves them all.
class SelectionHint extends ConsumerWidget {
  const SelectionHint({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final ids = ref.watch(selectionProvider).toList();
    void clear() => ref.read(selectionProvider.notifier).set(const {});
    return Container(
      color: colors.primarySoft,
      padding: EdgeInsets.fromLTRB(
        z.space(4),
        z.space(1),
        z.space(1),
        z.space(1),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Đã chọn $count',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colors.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Success cho cả nhóm',
            iconSize: z.iconSm,
            icon: const Icon(Icons.check),
            onPressed: () async {
              await setStatusWithUndo(context, ref, ids, TaskStatus.success);
              clear();
            },
          ),
          IconButton(
            tooltip: 'Bỏ chọn (Esc)',
            iconSize: z.iconSm,
            icon: const Icon(Icons.close),
            onPressed: clear,
          ),
        ],
      ),
    );
  }
}

/// Dashed "+ Thêm Task  N" button on Desktop.
class AddTaskButton extends StatelessWidget {
  const AddTaskButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(z.radiusLg),
      child: CustomPaint(
        painter: _DashedBorder(colors.closed, z.radiusLg, z.space(1)),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: z.space(4),
            vertical: z.space(3),
          ),
          child: Row(
            children: [
              Text(
                '+ Thêm Task',
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: colors.inkMuted),
              ),
              const Spacer(),
              const KeyCap('N'),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  _DashedBorder(this.color, this.radius, this.dash);

  final Color color;
  final double radius;
  final double dash;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      );
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += dash * 2.2) {
        canvas.drawPath(metric.extractPath(d, d + dash * 1.25), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) =>
      old.color != color || old.radius != radius || old.dash != dash;
}

/// "Đã xong 2/5" with a thin bar, under the day title.
class DayProgress extends StatelessWidget {
  const DayProgress({super.key, required this.done, required this.total});

  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final all = done == total;
    return Padding(
      padding: EdgeInsets.fromLTRB(z.space(4), z.space(2), z.space(4), 0),
      child: Row(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(z.progressBar),
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: total == 0 ? 0 : done / total),
                duration: const Duration(milliseconds: 300),
                builder: (context, v, _) => LinearProgressIndicator(
                  value: v,
                  minHeight: z.progressBar,
                  color: all ? colors.success : colors.accent,
                  backgroundColor: colors.surfaceMuted,
                ),
              ),
            ),
          ),
          SizedBox(width: z.space(3)),
          Text(
            all ? 'Xong hết $total/$total' : 'Đã xong $done/$total',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: all ? colors.success : colors.inkMuted,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
