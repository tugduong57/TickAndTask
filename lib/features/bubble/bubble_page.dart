import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/sizes.dart';
import '../../app/theme.dart';
import '../../core/dates.dart';
import '../../core/format.dart';
import '../../data/db/database.dart';
import '../../domain/task_rules.dart';
import '../../reminders/reminders.dart';
import '../../state/providers.dart';
import '../common/task_tile.dart';
import '../common/widgets.dart';
import '../deadline/deadline_sheet.dart';
import '../detail/messages_section.dart';
import '../detail/task_chat.dart';
import '../detail/task_detail.dart';

export '../detail/task_chat.dart'
    show BubbleDraft, BubbleSendAs, resolveBubbleDraft;

/// What the bubble does outside its own screen; tests swap it.
class BubbleActions {
  const BubbleActions({
    required this.afterChange,
    required this.close,
    required this.openApp,
    this.minimize,
  });

  /// After Success, Dời or sending a message: reschedule notifications,
  /// refresh the widget, and sync in the background.
  final Future<void> Function() afterChange;

  /// Removes the bubble and its notification when ✕ is tapped.
  final Future<void> Function(String taskId) close;

  /// Opens the app on the Task.
  final Future<void> Function(String taskId) openApp;

  /// Collapses the bubble panel back to the round floating bubble head.
  final Future<void> Function(String taskId)? minimize;
}

final bubbleActionsProvider = Provider<BubbleActions>(
  (ref) => BubbleActions(
    afterChange: () async {},
    close: (_) async {},
    openApp: (_) async {},
    minimize: (_) async {},
  ),
);

/// Inside the Messenger-style chat bubble of a Task:
/// - Compact header with Project-colored interactive status checkbox,
///   tappable title/subtitle opening the quick Task info sheet (Note, Links,
///   Images, Deadline history), Mở app, ⋮ menu, and ✕ Đóng;
/// - Maximum vertical room for the chronological Messenger timeline and
///   collapsible "Sắp gửi" section;
/// - Ultra-compact multi-mode composer with live Quick Parse preview and
///   quick attachments (Ảnh, Link, Ghim, Hẹn theo Deadline).
class BubblePage extends ConsumerStatefulWidget {
  const BubblePage({super.key, required this.taskId});

  final String taskId;

  @override
  ConsumerState<BubblePage> createState() => _BubblePageState();
}

class _BubblePageState extends ConsumerState<BubblePage> {
  bool _busy = false;
  final _extraLogs = <(String, DateTime, IconData?)>[];

  static const _pickOther = 'pick';
  static const _scheduleDeadlineMsg = 'schedule_msg';
  static const _quickInfo = 'quick_info';
  static const _minimize = 'minimize';
  static const _markFailed = 'mark_failed';
  static const _markPass = 'mark_pass';

  Future<void> _setStatus(Task task, TaskStatus nextStatus) async {
    if (_busy || task.status == nextStatus) return;
    final repo = ref.read(repositoryProvider);
    final now = ref.read(clockProvider)();
    final logText = switch (nextStatus) {
      TaskStatus.open => 'Đã mở lại Task',
      TaskStatus.success => 'Đã đánh dấu Success',
      TaskStatus.failed => 'Đã đánh dấu Failed',
      TaskStatus.pass => 'Đã đánh dấu Pass',
    };
    final icon = switch (nextStatus) {
      TaskStatus.open => Icons.undo,
      TaskStatus.success => Icons.check_circle,
      TaskStatus.failed => Icons.cancel_outlined,
      TaskStatus.pass => Icons.skip_next_outlined,
    };
    unawaited(HapticFeedback.lightImpact());
    setState(() {
      _busy = true;
      _extraLogs.add((logText, now, icon));
    });
    try {
      await repo.setStatus([task.id], nextStatus);
      await repo.addLogMessage(task.id, logText, at: now);
      await ref.read(bubbleActionsProvider).afterChange();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _answer(Task task, String action) async {
    if (_busy) return;
    if (action == actionSuccess) {
      await _setStatus(
        task,
        task.isClosed ? TaskStatus.open : TaskStatus.success,
      );
      return;
    }

    final repo = ref.read(repositoryProvider);
    final now = ref.read(clockProvider)();
    final moved = movedDeadline(task, action, now);
    if (moved == null) return;
    final logText =
        'Dời đến ${formatDeadline(moved.$1, moved.$2, withYear: false)}';
    setState(() {
      _busy = true;
      _extraLogs.add((logText, now, Icons.schedule));
    });
    try {
      await repo.changeDeadline([task.id], moved.$1, moved.$2);
      await repo.addLogMessage(task.id, logText, at: now);
      await ref.read(bubbleActionsProvider).afterChange();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Dời sang ngày khác…: the usual Đổi Deadline sheet.
  Future<void> _moveToPicked(Task task) async {
    final choice = await showAdaptiveSheet<DeadlineChoice>(
      context,
      (_) => DeadlineSheet(
        subtitle:
            '${task.title} · đang là '
            '${formatDeadline(task.deadlineDate, task.deadlineTime, withYear: false)}',
        date: task.deadlineDate,
        time: task.deadlineTime,
      ),
    );
    if (choice == null || !mounted) return;
    final repo = ref.read(repositoryProvider);
    final now = ref.read(clockProvider)();
    final logText = choice.date == null
        ? 'Chuyển sang Không hạn'
        : 'Dời đến ${formatDeadline(choice.date, choice.time, withYear: false)}';
    setState(() {
      _busy = true;
      _extraLogs.add((logText, now, Icons.schedule));
    });
    try {
      await repo.changeDeadline([task.id], choice.date, choice.time);
      await repo.addLogMessage(task.id, logText, at: now);
      await ref.read(bubbleActionsProvider).afterChange();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showQuickInfo(Task task) async {
    await showAdaptiveSheet<void>(
      context,
      (_) => _BubbleQuickTaskSheet(
        taskId: task.id,
        onStatusChanged: (status) => _setStatus(task, status),
        afterChange: ref.read(bubbleActionsProvider).afterChange,
      ),
      maxWidthUnits: 130,
    );
  }

  @override
  Widget build(BuildContext context) {
    final task = ref.watch(taskProvider(widget.taskId)).value;
    final projects = ref.watch(projectMapProvider);
    final groups = ref.watch(groupMapProvider);
    final project = task == null ? null : projectLabelOf(task, projects, groups);
    final accentArgb = task == null ? null : projectColorOf(task, projects, groups);
    final now = ref.watch(nowProvider);
    final colors = AppColors.of(context);
    final z = context.sizes;
    final text = Theme.of(context).textTheme;

    if (task == null) {
      return Scaffold(
        backgroundColor: colors.background,
        body: Center(
          child: Text(
            'Task không còn nữa',
            style: TextStyle(color: colors.inkMuted),
          ),
        ),
      );
    }

    final deadline = task.deadlineDate == null
        ? 'Không hạn'
        : formatDeadline(task.deadlineDate, task.deadlineTime, withYear: false);
    final overdue = task.isOverdue(now);
    final actions = ref.read(bubbleActionsProvider);
    final accentColor = accentArgb == null ? colors.primary : Color(accentArgb);
    final statusColor = switch (task.status) {
      TaskStatus.success => colors.success,
      TaskStatus.failed => colors.overdue,
      TaskStatus.pass => colors.closed,
      TaskStatus.open => overdue ? colors.overdue : colors.inkMuted,
    };

    final linksCount =
        ref.watch(linksProvider(task.id)).value?.length ?? 0;
    final imagesCount =
        ref.watch(imagesProvider(task.id)).value?.length ?? 0;
    final hasNote = task.noteText.trim().isNotEmpty;
    final hasExtras = hasNote || linksCount > 0 || imagesCount > 0;

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Compact Messenger Header with interactive Project-colored tick &
            // tappable title for quick Task preview (Note, Links, Images, Moves).
            Container(
              padding: EdgeInsets.fromLTRB(
                z.space(1),
                z.space(1),
                z.space(0.5),
                z.space(1),
              ),
              decoration: BoxDecoration(
                color: colors.surface,
                border: Border(bottom: BorderSide(color: colors.line)),
              ),
              child: Row(
                children: [
                  _BubbleStatusTick(
                    task: task,
                    accentColor: accentColor,
                    overdue: overdue,
                    enabled: !_busy,
                    onTap: () => _answer(task, actionSuccess),
                  ),
                  Expanded(
                    child: Tooltip(
                      message: 'Xem nhanh Task',
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(z.radiusMd),
                          onTap: () => _showQuickInfo(task),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minHeight: z.hit),
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: z.space(1),
                                vertical: z.space(1),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          task.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: text.titleSmall?.copyWith(
                                            fontWeight: FontWeight.w700,
                                            color: colors.ink,
                                            decoration:
                                                task.isClosed &&
                                                    task.status !=
                                                        TaskStatus.success
                                                ? TextDecoration.lineThrough
                                                : null,
                                          ),
                                        ),
                                      ),
                                      if (hasExtras)
                                        Padding(
                                          padding: EdgeInsets.only(
                                            left: z.space(1.25),
                                          ),
                                          child: Container(
                                            width: z.space(1.5),
                                            height: z.space(1.5),
                                            decoration: BoxDecoration(
                                              color: accentColor,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                        ),
                                      Icon(
                                        Icons.chevron_right,
                                        size: z.iconSm,
                                        color: colors.inkMuted,
                                      ),
                                    ],
                                  ),
                                  SizedBox(height: z.space(0.25)),
                                  Row(
                                    children: [
                                      Icon(
                                        task.isClosed
                                            ? Icons.check_circle
                                            : Icons.event,
                                        size: z.iconXs,
                                        color: statusColor,
                                      ),
                                      SizedBox(width: z.space(0.75)),
                                      Flexible(
                                        child: Text(
                                          [
                                            if (task.isClosed)
                                              statusLabel(task.status),
                                            deadline,
                                            if (overdue && !task.isClosed)
                                              'quá hạn',
                                            ?project,
                                          ].join(' · '),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: text.labelSmall?.copyWith(
                                            color: statusColor,
                                            fontWeight: overdue && !task.isClosed
                                                ? FontWeight.w600
                                                : null,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Mở app',
                    icon: const Icon(Icons.open_in_new),
                    onPressed: () => actions.openApp(task.id),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Thêm',
                    icon: const Icon(Icons.more_vert),
                    enabled: !_busy,
                    onSelected: (v) async {
                      if (v == _pickOther) {
                        await _moveToPicked(task);
                      } else if (v == _scheduleDeadlineMsg) {
                        await editMessage(context, ref, task);
                        await actions.afterChange();
                      } else if (v == _quickInfo) {
                        await _showQuickInfo(task);
                      } else if (v == _minimize) {
                        await actions.minimize?.call(task.id);
                      } else if (v == _markFailed) {
                        await _setStatus(task, TaskStatus.failed);
                      } else if (v == _markPass) {
                        await _setStatus(task, TaskStatus.pass);
                      } else {
                        await _answer(task, v);
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: _quickInfo,
                        child: Text('Xem Note, Link, Ảnh…'),
                      ),
                      const PopupMenuDivider(),
                      if (!task.isClosed)
                        const PopupMenuItem(
                          value: actionSuccess,
                          child: Text('Đánh dấu Success'),
                        )
                      else
                        const PopupMenuItem(
                          value: actionSuccess,
                          child: Text('Mở lại Task'),
                        ),
                      if (task.status != TaskStatus.failed)
                        const PopupMenuItem(
                          value: _markFailed,
                          child: Text('Đánh dấu Failed'),
                        ),
                      if (task.status != TaskStatus.pass)
                        const PopupMenuItem(
                          value: _markPass,
                          child: Text('Đánh dấu Pass'),
                        ),
                      if (!task.isClosed) const PopupMenuDivider(),
                      if (!task.isClosed && task.deadlineTime != null)
                        const PopupMenuItem(
                          value: actionHour,
                          child: Text('Dời 1 giờ'),
                        ),
                      if (!task.isClosed)
                        const PopupMenuItem(
                          value: actionTomorrow,
                          child: Text('Dời sang mai'),
                        ),
                      if (!task.isClosed)
                        const PopupMenuItem(
                          value: _pickOther,
                          child: Text('Dời sang ngày khác…'),
                        ),
                      const PopupMenuItem(
                        value: _scheduleDeadlineMsg,
                        child: Text('Hẹn tin nhắn theo Deadline…'),
                      ),
                      if (actions.minimize != null) ...[
                        const PopupMenuDivider(),
                        const PopupMenuItem(
                          value: _minimize,
                          child: Text('Thu nhỏ bong bóng'),
                        ),
                      ],
                    ],
                  ),
                  IconButton(
                    tooltip: 'Đóng bong bóng',
                    icon: const Icon(Icons.close),
                    onPressed: () => actions.close(task.id),
                  ),
                ],
              ),
            ),
            Expanded(
              child: TaskChatSection(
                task: task,
                initialSendAs: BubbleSendAs.chat,
                afterChange: actions.afterChange,
                extraLogLines: _extraLogs,
                onAttachImage: () => pickImages(context, ref, task.id),
                onAttachLink: () => editLink(context, ref, task.id),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Interactive Project/Group-colored checkbox with a 48dp accessibility tap area.
class _BubbleStatusTick extends StatelessWidget {
  const _BubbleStatusTick({
    required this.task,
    required this.accentColor,
    required this.overdue,
    required this.enabled,
    required this.onTap,
  });

  final Task task;
  final Color accentColor;
  final bool overdue;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final closed = task.isClosed;
    final fillColor = switch (task.status) {
      TaskStatus.success => colors.success,
      TaskStatus.failed => colors.overdue,
      TaskStatus.pass => colors.closed,
      TaskStatus.open => Colors.transparent,
    };
    final borderColor = closed
        ? fillColor
        : overdue
        ? colors.overdue
        : accentColor;
    final icon = switch (task.status) {
      TaskStatus.success => Icons.check,
      TaskStatus.failed => Icons.close,
      TaskStatus.pass => Icons.remove,
      TaskStatus.open => null,
    };
    return Semantics(
      button: true,
      checked: closed,
      label: closed ? 'Mở lại Task' : 'Đánh dấu Success',
      child: Tooltip(
        message: closed ? 'Mở lại Task' : 'Đánh dấu Success',
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: enabled ? onTap : null,
          child: SizedBox(
            width: z.hit,
            height: z.hit,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: z.tickBox,
                height: z.tickBox,
                decoration: BoxDecoration(
                  color: fillColor,
                  borderRadius: BorderRadius.circular(z.radiusSm * 1.15),
                  border: Border.all(
                    color: borderColor,
                    width: closed ? 0 : 2,
                  ),
                ),
                child: icon == null
                    ? null
                    : Icon(icon, size: z.iconSm, color: Colors.white),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact quick-view sheet inside the bubble: Status chips, Note, Links,
/// Images, and Deadline change history.
class _BubbleQuickTaskSheet extends ConsumerWidget {
  const _BubbleQuickTaskSheet({
    required this.taskId,
    required this.onStatusChanged,
    this.afterChange,
  });

  final String taskId;
  final Future<void> Function(TaskStatus status) onStatusChanged;
  final Future<void> Function()? afterChange;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final task = ref.watch(taskProvider(taskId)).value;
    if (task == null) return const SizedBox.shrink();
    final links = ref.watch(linksProvider(taskId)).value ?? const [];
    final images = ref.watch(imagesProvider(taskId)).value ?? const [];
    final history = ref.watch(historyProvider(taskId)).value ?? const [];
    final colors = AppColors.of(context);
    final z = context.sizes;
    final text = Theme.of(context).textTheme;
    final note = task.noteText.trim();

    return SafeArea(
      child: SingleChildScrollView(
        padding: sheetPadding(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitle(
              task.title,
              subtitle: task.deadlineDate == null
                  ? 'Không hạn'
                  : 'Deadline ${formatDeadline(task.deadlineDate, task.deadlineTime, withYear: false)}',
            ),
            Wrap(
              spacing: z.space(1.5),
              runSpacing: z.space(1.5),
              children: [
                for (final s in TaskStatus.values)
                  ChoiceChip(
                    label: Text(statusLabel(s)),
                    showCheckmark: false,
                    selected: task.status == s,
                    onSelected: (_) async {
                      Navigator.pop(context);
                      await onStatusChanged(s);
                    },
                  ),
              ],
            ),
            SizedBox(height: z.space(3)),
            SectionLabel('Ghi chú (Note)', inset: false),
            Container(
              padding: EdgeInsets.all(z.space(3)),
              decoration: BoxDecoration(
                color: colors.surfaceMuted,
                borderRadius: BorderRadius.circular(z.radiusLg),
                border: Border.all(color: colors.line),
              ),
              child: Text(
                note.isEmpty ? 'Chưa có ghi chú cho Task này.' : note,
                style: text.bodyMedium?.copyWith(
                  color: note.isEmpty ? colors.inkMuted : colors.ink,
                  fontStyle: note.isEmpty ? FontStyle.italic : null,
                ),
              ),
            ),
            SizedBox(height: z.space(3)),
            Row(
              children: [
                Expanded(
                  child: SectionLabel(
                    'Link',
                    inset: false,
                    count: links.isEmpty ? null : links.length,
                  ),
                ),
                TextButton.icon(
                  onPressed: () async {
                    await editLink(context, ref, taskId);
                    await afterChange?.call();
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('Thêm'),
                ),
              ],
            ),
            if (links.isEmpty)
              Padding(
                padding: EdgeInsets.only(bottom: z.space(2)),
                child: Text(
                  'Chưa có link đính kèm.',
                  style: text.bodySmall?.copyWith(color: colors.inkMuted),
                ),
              )
            else
              for (final link in links)
                Padding(
                  padding: EdgeInsets.only(bottom: z.space(1.5)),
                  child: Material(
                    color: colors.surfaceMuted,
                    borderRadius: BorderRadius.circular(z.radiusMd),
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.link, color: colors.primaryText),
                      title: Text(
                        (link.title ?? '').trim().isNotEmpty
                            ? link.title!
                            : link.url,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        link.url,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: const Icon(Icons.open_in_new),
                      onTap: () {
                        final raw = link.url.startsWith('http')
                            ? link.url
                            : 'https://${link.url}';
                        final uri = Uri.tryParse(raw);
                        if (uri != null) {
                          unawaited(
                            launchUrl(
                              uri,
                              mode: LaunchMode.externalApplication,
                            ),
                          );
                        }
                      },
                    ),
                  ),
                ),
            SizedBox(height: z.space(2)),
            Row(
              children: [
                Expanded(
                  child: SectionLabel(
                    'Ảnh',
                    inset: false,
                    count: images.isEmpty ? null : images.length,
                  ),
                ),
                TextButton.icon(
                  onPressed: () async {
                    await pickImages(context, ref, taskId);
                    await afterChange?.call();
                  },
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: const Text('Thêm'),
                ),
              ],
            ),
            if (images.isEmpty)
              Padding(
                padding: EdgeInsets.only(bottom: z.space(2)),
                child: Text(
                  'Chưa có ảnh đính kèm.',
                  style: text.bodySmall?.copyWith(color: colors.inkMuted),
                ),
              )
            else
              Wrap(
                spacing: z.space(2),
                runSpacing: z.space(2),
                children: [
                  for (var i = 0; i < images.length; i++)
                    GestureDetector(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              ImageViewer(images: images, initial: i),
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(z.radiusMd),
                        child: SizedBox(
                          width: z.thumbnail * 0.85,
                          height: z.thumbnail * 0.85,
                          child: LocalImage(
                            image: images[i],
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            if (history.isNotEmpty) ...[
              SizedBox(height: z.space(3)),
              SectionLabel(
                'Lịch sử dời hạn',
                inset: false,
                count: history.length,
              ),
              for (final h in history.take(6))
                Padding(
                  padding: EdgeInsets.only(bottom: z.space(1.25)),
                  child: Row(
                    children: [
                      Icon(
                        Icons.history,
                        size: z.iconXs,
                        color: colors.inkMuted,
                      ),
                      SizedBox(width: z.space(1.5)),
                      Expanded(
                        child: Text(
                          '${h.oldDeadline ?? 'Không hạn'} → ${h.newDeadline ?? 'Không hạn'}',
                          style: text.bodySmall?.copyWith(color: colors.ink),
                        ),
                      ),
                      Text(
                        formatTime(fromMs(h.changedAt)),
                        style: text.labelSmall?.copyWith(
                          color: colors.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
