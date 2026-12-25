import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/layout.dart';
import '../../app/sizes.dart';
import '../../app/theme.dart';
import '../../core/dates.dart';
import '../../core/format.dart';
import '../../core/text.dart';
import '../../data/db/database.dart';
import '../../domain/task_rules.dart';
import '../../state/providers.dart';
import '../deadline/deadline_sheet.dart';
import 'undo.dart';
import 'widgets.dart';

/// Payload when dragging a Task onto a calendar day (Desktop).
class TaskDrag {
  const TaskDrag(this.task, {this.also = const []});

  /// The Task under the pointer.
  final Task task;

  /// Other selected Tasks dragged along with it.
  final List<Task> also;

  List<Task> get all => [task, ...also];
}

/// Task being renamed in place (F2 or the row menu, Desktop).
final renamingProvider = NotifierProvider<Value<String?>, String?>(
  () => Value(null),
);

/// Color of a calendar dot, matching [TickBox].
Color dotColor(AppColors colors, DotKind kind) => switch (kind) {
  DotKind.overdue => colors.overdue,
  DotKind.open => colors.ink,
  DotKind.failed => colors.overdue,
  DotKind.success => colors.success,
  DotKind.pass => colors.closed,
};

String statusLabel(TaskStatus s) => switch (s) {
  TaskStatus.open => 'Mở',
  TaskStatus.success => 'Success',
  TaskStatus.failed => 'Failed',
  TaskStatus.pass => 'Pass',
};

Future<void> setStatusWithUndo(
  BuildContext context,
  WidgetRef ref,
  List<String> ids,
  TaskStatus status,
) => withUndo(
  context,
  ref,
  status == TaskStatus.open
      ? 'Đã mở lại'
      : status == TaskStatus.success
      ? (ids.length == 1 ? 'Đã xong' : 'Đã xong ${ids.length} Task')
      : 'Đã chuyển sang ${statusLabel(status)}',
  () => ref.read(repositoryProvider).setStatus(ids, status),
  group: 'status:${status.name}',
  items: ids.length,
  grouped: (n) => status == TaskStatus.open
      ? 'Đã mở lại $n Task'
      : status == TaskStatus.success
      ? 'Đã xong $n Task'
      : 'Đã chuyển $n Task sang ${statusLabel(status)}',
);

/// Menu when holding the Tick box.
Future<void> showStatusMenu(
  BuildContext context,
  WidgetRef ref,
  Task task,
  Offset position,
) async {
  final colors = AppColors.of(context);
  final picked = await showMenu<TaskStatus>(
    context: context,
    position: RelativeRect.fromLTRB(position.dx, position.dy, position.dx, 0),
    items: [
      PopupMenuItem(
        value: TaskStatus.success,
        child: _menuRow(context, Icons.check, colors.success, 'Success'),
      ),
      PopupMenuItem(
        value: TaskStatus.failed,
        child: _menuRow(context, Icons.close, colors.overdue, 'Failed'),
      ),
      PopupMenuItem(
        value: TaskStatus.pass,
        child: _menuRow(context, Icons.remove, colors.inkMuted, 'Pass'),
      ),
      if (task.isClosed)
        PopupMenuItem(
          value: TaskStatus.open,
          child: _menuRow(context, Icons.undo, colors.ink, 'Mở lại'),
        ),
    ],
  );
  if (picked != null && context.mounted) {
    await setStatusWithUndo(context, ref, [task.id], picked);
  }
}

Widget _menuRow(
  BuildContext context,
  IconData icon,
  Color color,
  String label,
) => Row(
  children: [
    Icon(icon, size: context.sizes.iconSm, color: color),
    SizedBox(width: context.space(2.5)),
    Text(label),
  ],
);

/// Tick box: tap = Success (or reopen), hold = choose a status.
/// The box is [AppSizes.tickBox] × [factor]; the tap area is at least
/// [AppSizes.touch].
class TickBox extends ConsumerWidget {
  const TickBox({super.key, required this.task, this.factor = 1});

  final Task task;
  final double factor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final size = z.tickBox * factor;
    final now = ref.watch(nowProvider);
    final (Color border, Color? fill, IconData? icon) = switch (task.status) {
      TaskStatus.open => (
        task.isOverdue(now) ? colors.overdue : colors.closed,
        null,
        null,
      ),
      TaskStatus.success => (colors.success, colors.success, Icons.check),
      TaskStatus.failed => (colors.overdue, colors.overdue, Icons.close),
      TaskStatus.pass => (colors.closed, colors.closed, Icons.remove),
    };
    void tick() {
      if (!task.isClosed) unawaited(HapticFeedback.lightImpact());
      setStatusWithUndo(context, ref, [
        task.id,
      ], task.isClosed ? TaskStatus.open : TaskStatus.success);
    }

    // At least 48 dp to tap, whatever the UI size (Android guideline).
    final target = math.max(z.touch, z.hit);
    return Semantics(
      button: true,
      checked: task.isClosed,
      label: 'Trạng thái: ${statusLabel(task.status)}',
      hint: task.isClosed ? 'Chạm để mở lại' : 'Chạm để đánh dấu Success',
      onTap: tick,
      excludeSemantics: true,
      child: GestureDetector(
        onLongPressStart: (d) =>
            showStatusMenu(context, ref, task, d.globalPosition),
        onSecondaryTapDown: (d) =>
            showStatusMenu(context, ref, task, d.globalPosition),
        child: InkResponse(
          radius: target / 2,
          onTap: tick,
          child: SizedBox.square(
            dimension: target,
            child: Center(
              child: AnimatedContainer(
                duration: _tickAnimation,
                curve: Curves.easeOutBack,
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(size / 4),
                  border: Border.all(color: border, width: size / 12),
                ),
                child: AnimatedSwitcher(
                  duration: _tickAnimation,
                  transitionBuilder: (child, a) =>
                      ScaleTransition(scale: a, child: child),
                  child: icon == null
                      ? const SizedBox.shrink()
                      : Icon(
                          icon,
                          key: ValueKey(icon),
                          size: size * 0.75,
                          color: Colors.white,
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const _tickAnimation = Duration(milliseconds: 220);

/// Day chip on the right of a row: red when overdue, orange today.
class DateChip extends ConsumerWidget {
  const DateChip({super.key, required this.task, this.onTap});

  final Task task;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final now = ref.watch(nowProvider);
    final day = task.deadlineDay;
    final (Color fg, Color? bg) = task.isClosed
        ? (colors.closed, null)
        : task.isOverdue(now)
        ? (colors.overdue, colors.overdueSoft)
        : day != null && isSameDay(day, now)
        ? (AppColors.of(context).accentText, colors.accentSoft)
        : (colors.ink, null);
    return InfoChip(
      label: day == null ? 'Không hạn' : formatDayMonth(day),
      foreground: fg,
      background: bg,
      dense: true,
      onTap: onTap,
    );
  }
}

/// One Task in a list.
class TaskTile extends ConsumerWidget {
  const TaskTile({
    super.key,
    required this.task,
    required this.onOpen,
    this.selected = false,
    this.selectable = false,
    this.highlight = '',
    this.showDate = true,
  });

  final Task task;
  final VoidCallback onOpen;
  final bool selected;

  /// False under a heading that already names the day (Hôm nay, Ngày mai).
  final bool showDate;

  /// Search text to highlight in the title.
  final String highlight;

  /// Holding the row starts multi-select (Task tab).
  final bool selectable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final now = ref.watch(nowProvider);
    final projects = ref.watch(projectMapProvider);
    final groups = ref.watch(groupMapProvider);
    final project = projects[task.projectId];
    final projectLabel = projectLabelOf(task, projects, groups);
    final projectColor = projectColorOf(task, projects, groups);
    final extras = ref.watch(extrasProvider).value?[task.id];
    final selection = ref.watch(selectionProvider);
    final selecting = selection.isNotEmpty;
    final picked = selection.contains(task.id);
    final text = Theme.of(context).textTheme;
    final z = context.sizes;

    void toggle() {
      final next = {...selection};
      picked ? next.remove(task.id) : next.add(task.id);
      ref.read(selectionProvider.notifier).set(next);
    }

    final meta = <InlineSpan>[];
    void sep() {
      if (meta.isNotEmpty) meta.add(const TextSpan(text: '  ·  '));
    }

    if (project != null) {
      meta.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: EdgeInsets.only(right: z.space(1)),
            child: ProjectDot(Color(projectColor!), factor: 0.9),
          ),
        ),
      );
      meta.add(TextSpan(text: projectLabel));
    }
    if (task.deadlineTime != null) {
      sep();
      meta.add(TextSpan(text: task.deadlineTime));
    }
    if (task.isOverdue(now) && task.daysLate(now) > 0) {
      sep();
      meta.add(TextSpan(text: 'Trễ ${task.daysLate(now)} ngày'));
    }
    final icons = [
      if ((extras?.links ?? 0) > 0) Icons.link,
      if ((extras?.images ?? 0) > 0) Icons.image_outlined,
      if (task.noteText.trim().isNotEmpty) Icons.notes,
      if ((extras?.messages ?? 0) > 0) Icons.schedule_send_outlined,
    ];
    for (final icon in icons) {
      meta.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: EdgeInsets.only(left: z.space(1.5)),
            child: Icon(icon, size: z.iconXs, color: colors.inkMuted),
          ),
        ),
      );
    }

    final row = Material(
      color: selected || picked ? colors.primarySoft : Colors.transparent,
      child: InkWell(
        // Ctrl+click adds to the selection on Desktop, as in file managers.
        onTap: () {
          final ctrl =
              HardwareKeyboard.instance.isControlPressed ||
              HardwareKeyboard.instance.isMetaPressed;
          if (selecting || (ctrl && !context.isCompact)) {
            toggle();
          } else {
            onOpen();
          }
        },
        onSecondaryTapDown: context.isCompact
            ? null
            : (d) => showTaskMenu(context, ref, task, d.globalPosition),
        onLongPress: selectable && !selecting ? toggle : null,
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: selected && !context.isCompact
                    ? Theme.of(context).colorScheme.primary
                    : Colors.transparent,
                width: z.space(0.75),
              ),
              bottom: BorderSide(color: colors.line, width: z.hairline * 0.6),
            ),
          ),
          padding: EdgeInsets.fromLTRB(
            z.space(1),
            z.space(0.5),
            z.space(3),
            z.space(0.5),
          ),
          child: Row(
            children: [
              if (selecting)
                SizedBox.square(
                  dimension: z.touch,
                  child: Icon(
                    picked ? Icons.check_circle : Icons.radio_button_unchecked,
                    size: z.iconLg,
                    color: picked
                        ? Theme.of(context).colorScheme.primary
                        : colors.closed,
                  ),
                )
              else
                TickBox(task: task),
              SizedBox(width: z.space(0.5)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (ref.watch(renamingProvider) == task.id)
                      _RenameField(task: task)
                    else
                      Text.rich(
                        highlightSpan(
                          task.title.isEmpty ? '(Chưa có tên)' : task.title,
                          highlight,
                          colors.primarySoft,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w500,
                          color: task.isClosed ? colors.closed : colors.ink,
                          // Success is shown by the green tick, not by
                          // crossing the title out.
                          decoration:
                              task.isClosed && task.status != TaskStatus.success
                              ? TextDecoration.lineThrough
                              : null,
                          decorationColor: colors.closed,
                        ),
                      ),
                    if (meta.isNotEmpty)
                      Padding(
                        padding: EdgeInsets.only(top: z.space(0.5)),
                        child: Text.rich(
                          TextSpan(children: meta),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(
                            color: task.isClosed
                                ? colors.closed
                                : colors.inkMuted,
                          ),
                        ),
                      ),
                    // Phones are for reading: the Note's first line shows
                    // without opening the Task.
                    if (context.isCompact &&
                        !task.isClosed &&
                        task.noteText.trim().isNotEmpty)
                      Padding(
                        padding: EdgeInsets.only(top: z.space(0.5)),
                        child: Text(
                          task.noteText.trim().split('\n').first,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(
                            color: colors.inkMuted,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(width: z.space(2)),
              if (showDate)
                // Shows the day only: moving a Task is in its menu, a few
                // taps away, so it is never done by accident.
                DateChip(task: task, onTap: selecting ? toggle : null)
              else
                Icon(Icons.chevron_right, size: z.iconSm, color: colors.line),
            ],
          ),
        ),
      ),
    );

    if (selecting && context.isCompact) return row;

    if (context.isCompact) {
      // Phones are for looking and ticking. Swipe right: Success (or Mở
      // lại), with Undo. Moving and deleting stay in the detail menu, away
      // from an accidental swipe. The list updates from the database, so
      // the tile is never dismissed.
      return Dismissible(
        key: ValueKey('swipe-${task.id}'),
        direction: DismissDirection.startToEnd,
        background: _SwipeBg(
          color: task.isClosed ? colors.inkMuted : colors.success,
          icon: task.isClosed ? Icons.undo : Icons.check,
          label: task.isClosed ? 'Mở lại' : 'Success',
          alignLeft: true,
        ),
        confirmDismiss: (direction) async {
          // Fire and forget: the tick must not wait on the vibrator.
          if (!task.isClosed) unawaited(HapticFeedback.lightImpact());
          await setStatusWithUndo(context, ref, [
            task.id,
          ], task.isClosed ? TaskStatus.open : TaskStatus.success);
          return false;
        },
        child: row,
      );
    }

    // Dragging a selected Task carries the whole selection.
    final others = picked
        ? [
            for (final t in ref.read(tasksProvider).value ?? const <Task>[])
              if (selection.contains(t.id) && t.id != task.id) t,
          ]
        : const <Task>[];
    return Draggable<TaskDrag>(
      data: TaskDrag(task, also: others),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: others.isEmpty
          ? _DragFeedback(task: task, color: projectColor)
          : DragChip(title: '${others.length + 1} Task', color: projectColor),
      childWhenDragging: Opacity(opacity: 0.4, child: row),
      child: row,
    );
  }
}

Future<void> deleteWithUndo(
  BuildContext context,
  WidgetRef ref,
  List<String> ids,
) {
  final selected = ref.read(selectedTaskProvider);
  if (selected != null && ids.contains(selected)) {
    ref.read(selectedTaskProvider.notifier).set(null);
  }
  return withUndo(
    context,
    ref,
    ids.length == 1 ? 'Đã xóa Task' : 'Đã xóa ${ids.length} Task',
    () => ref.read(repositoryProvider).deleteTasks(ids),
    group: 'delete',
    items: ids.length,
    grouped: (n) => 'Đã xóa $n Task',
  );
}

class _SwipeBg extends StatelessWidget {
  const _SwipeBg({
    required this.color,
    required this.icon,
    required this.label,
    required this.alignLeft,
  });

  final Color color;
  final IconData icon;
  final String label;
  final bool alignLeft;

  @override
  Widget build(BuildContext context) => Container(
    color: color,
    alignment: alignLeft ? Alignment.centerLeft : Alignment.centerRight,
    padding: EdgeInsets.symmetric(horizontal: context.space(5)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: Colors.white, size: context.sizes.iconMd),
        SizedBox(width: context.space(2)),
        Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.labelLarge?.copyWith(color: Colors.white),
        ),
      ],
    ),
  );
}

/// Renames a Task in place: Enter saves, Esc cancels.
class _RenameField extends ConsumerStatefulWidget {
  const _RenameField({required this.task});

  final Task task;

  @override
  ConsumerState<_RenameField> createState() => _RenameFieldState();
}

class _RenameFieldState extends ConsumerState<_RenameField> {
  late final _c = TextEditingController(text: widget.task.title)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.task.title.length,
    );
  final _focus = FocusNode();
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _finish(save: true);
    });
  }

  Future<void> _finish({required bool save}) async {
    if (_done) return;
    _done = true;
    final text = _c.text.trim();
    if (save && text.isNotEmpty && text != widget.task.title) {
      await ref.read(repositoryProvider).setTitle(widget.task.id, text);
    }
    ref.read(renamingProvider.notifier).set(null);
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          _finish(save: false),
    },
    child: TextField(
      controller: _c,
      focusNode: _focus,
      autofocus: true,
      style: Theme.of(
        context,
      ).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
      decoration: InputDecoration(
        isDense: true,
        contentPadding: EdgeInsets.symmetric(
          horizontal: context.space(2),
          vertical: context.space(1.5),
        ),
      ),
      onSubmitted: (_) => _finish(save: true),
    ),
  );
}

/// Right-click menu on a row (Desktop).
Future<void> showTaskMenu(
  BuildContext context,
  WidgetRef ref,
  Task task,
  Offset at,
) async {
  final v = await showMenu<String>(
    context: context,
    position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, 0),
    items: [
      const PopupMenuItem(value: 'rename', child: Text('Đổi tên  (F2)')),
      const PopupMenuItem(value: 'deadline', child: Text('Dời ngày…')),
      const PopupMenuItem(value: 'dup', child: Text('Nhân đôi')),
      const PopupMenuItem(value: 'del', child: Text('Xóa  (Del)')),
    ],
  );
  if (!context.mounted) return;
  switch (v) {
    case 'rename':
      ref.read(renamingProvider.notifier).set(task.id);
    case 'deadline':
      await changeDeadline(context, ref, [task]);
    case 'dup':
      await ref.read(repositoryProvider).duplicateTask(task.id);
      if (context.mounted) showMessage(context, 'Đã nhân đôi Task');
    case 'del':
      await deleteWithUndo(context, ref, [task.id]);
  }
}

/// What follows the pointer while dragging a Task (from a list or a cell).
class DragChip extends StatelessWidget {
  const DragChip({super.key, required this.title, this.color});

  final String title;
  final int? color;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(z.radiusMd),
      color: colors.surface,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: z.space(3),
          vertical: z.space(2),
        ),
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              color: color == null ? colors.closed : Color(color!),
              width: z.space(0.75),
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.drag_indicator, size: z.iconSm, color: colors.inkMuted),
            SizedBox(width: z.space(1.5)),
            Text(
              title,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.ink),
            ),
          ],
        ),
      ),
    );
  }
}

/// [text] with every match of [query] (case-insensitive) on [color].
TextSpan highlightSpan(String text, String query, Color color) {
  final q = fold(query.trim());
  if (q.isEmpty) return TextSpan(text: text);
  final lower = fold(text);
  final spans = <TextSpan>[];
  var start = 0;
  while (true) {
    final i = lower.indexOf(q, start);
    if (i < 0) break;
    if (i > start) spans.add(TextSpan(text: text.substring(start, i)));
    spans.add(
      TextSpan(
        text: text.substring(i, i + q.length),
        style: TextStyle(backgroundColor: color),
      ),
    );
    start = i + q.length;
  }
  spans.add(TextSpan(text: text.substring(start)));
  return TextSpan(children: spans);
}

class _DragFeedback extends StatelessWidget {
  const _DragFeedback({required this.task, this.color});

  final Task task;
  final int? color;

  @override
  Widget build(BuildContext context) {
    return DragChip(title: task.title, color: color);
  }
}
