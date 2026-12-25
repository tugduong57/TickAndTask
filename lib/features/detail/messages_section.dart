import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/sizes.dart';
import '../../app/theme.dart';
import '../../core/dates.dart';
import '../../core/format.dart';
import '../../data/db/database.dart';
import '../../domain/messages.dart';
import '../../state/providers.dart';
import '../common/undo.dart';
import '../common/widgets.dart';

/// "Tin nhắn hẹn giờ & Chat" in Chi tiết Task: notes to self sent as a
/// notification around the Deadline, plus quick access to the Messenger
/// conversation of the Task.
class MessagesSection extends ConsumerWidget {
  const MessagesSection({
    super.key,
    required this.task,
    this.onOpenChat,
  });

  final Task task;
  final VoidCallback? onOpenChat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allMessages =
        ref.watch(messagesProvider(task.id)).value ?? const [];
    final messages = [
      for (final m in allMessages)
        if (m.isScheduledKind) m,
    ];
    final settings = ref.watch(settingsProvider);
    final now = ref.watch(nowProvider);
    final z = context.sizes;
    // Sorted by when they go out; ones that cannot go out last.
    final sorted = [...messages]
      ..sort((a, b) {
        final ta = messageTime(a, task, settings.reminderMinutes);
        final tb = messageTime(b, task, settings.reminderMinutes);
        if (ta == null || tb == null) return ta == null ? 1 : -1;
        return ta.compareTo(tb);
      });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionLabel(
          'Tin nhắn hẹn giờ',
          inset: false,
          count: messages.isEmpty ? null : messages.length,
        ),
        for (final m in sorted)
          _MessageCard(
            message: m,
            task: task,
            state: messageState(m, task, now, settings.reminderMinutes),
            at: messageTime(m, task, settings.reminderMinutes),
            onOpenChat: onOpenChat,
          ),
        TextButton.icon(
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.primary,
            padding: EdgeInsets.symmetric(horizontal: z.space(2)),
          ),
          onPressed: () => editMessage(context, ref, task),
          icon: const Icon(Icons.add),
          label: Text(
            messages.isEmpty
                ? 'Hẹn tin nhắn cho mình quanh Deadline'
                : 'Hẹn thêm tin nhắn',
          ),
        ),
      ],
    );
  }
}

class _MessageCard extends ConsumerWidget {
  const _MessageCard({
    required this.message,
    required this.task,
    required this.state,
    required this.at,
    this.onOpenChat,
  });

  final TaskMessage message;
  final Task task;
  final MessageState state;
  final DateTime? at;
  final VoidCallback? onOpenChat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final text = Theme.of(context).textTheme;
    final isChat = message.isChat;
    final (String status, Color color, IconData icon) = isChat
        ? (
            message.isPinned ? 'Đã ghim trong Chat' : 'Ghi chú trong Chat',
            colors.primaryText,
            message.isPinned ? Icons.push_pin : Icons.chat_bubble_outline,
          )
        : switch (state) {
            MessageState.scheduled => (
              'Sẽ gửi ${formatTime(at!)} ${formatShortDay(at!)}',
              Theme.of(context).colorScheme.primary,
              Icons.schedule_send_outlined,
            ),
            MessageState.sent => (
              'Đã gửi ${formatTime(at!)} ${formatShortDay(at!)}',
              colors.inkMuted,
              Icons.done_all,
            ),
            MessageState.skipped => (
              'Không gửi: Task đã đóng',
              colors.inkMuted,
              Icons.cancel_schedule_send_outlined,
            ),
            MessageState.noDeadline => (
              'Cần Deadline để gửi',
              colors.overdue,
              Icons.error_outline,
            ),
          };
    final faded =
        !isChat &&
        (state == MessageState.sent || state == MessageState.skipped);
    return Padding(
      padding: EdgeInsets.only(bottom: z.space(2)),
      child: Material(
        color: isChat ? colors.primarySoft : colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(z.radiusLg),
          side: BorderSide(color: colors.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(z.radiusLg),
          onTap: () {
            if (isChat && onOpenChat != null) {
              onOpenChat!();
            } else {
              editMessage(context, ref, task, message: message);
            }
          },
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              z.space(3),
              z.space(2.5),
              z.space(1),
              z.space(2.5),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.only(top: z.space(0.5)),
                  child: Icon(icon, size: z.iconSm, color: color),
                ),
                SizedBox(width: z.space(3)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        message.body,
                        style: text.bodyMedium?.copyWith(
                          color: faded ? colors.inkMuted : colors.ink,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      SizedBox(height: z.space(0.5)),
                      Text(
                        '${describeTiming(message)} · $status',
                        style: text.bodySmall?.copyWith(color: color),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Xóa tin nhắn',
                  iconSize: z.iconSm,
                  color: colors.inkMuted,
                  icon: const Icon(Icons.close),
                  onPressed: () => withUndo(
                    context,
                    ref,
                    'Đã xóa tin nhắn',
                    () =>
                        ref.read(repositoryProvider).deleteMessage(message.id),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Writes a new message for [task], or edits [message].
Future<void> editMessage(
  BuildContext context,
  WidgetRef ref,
  Task task, {
  TaskMessage? message,
  String? initialBody,
}) => showAdaptiveSheet<void>(
  context,
  (_) => MessageEditor(
    task: task,
    message: message,
    initialBody: initialBody,
  ),
  maxWidthUnits: 130,
);

class MessageEditor extends ConsumerStatefulWidget {
  const MessageEditor({
    super.key,
    required this.task,
    this.message,
    this.initialBody,
  });

  final Task task;
  final TaskMessage? message;
  final String? initialBody;

  @override
  ConsumerState<MessageEditor> createState() => _MessageEditorState();
}

enum _Unit {
  minute('phút', 1),
  hour('giờ', 60),
  day('ngày', 1440);

  const _Unit(this.label, this.minutes);

  final String label;
  final int minutes;
}

class _MessageEditorState extends ConsumerState<MessageEditor> {
  late final _body = TextEditingController(
    text: widget.message?.body ?? widget.initialBody ?? '',
  );
  late MessageMode _mode =
      (widget.message?.mode == MessageMode.deadline ||
          widget.message?.mode == MessageMode.at)
      ? widget.message!.mode
      : (widget.task.deadlineDate == null
            ? MessageMode.at
            : MessageMode.deadline);
  late int _offset =
      widget.message != null && widget.message!.isScheduledKind
      ? widget.message!.offsetMinutes
      : -60;
  late DateTime _at =
      widget.message?.at == null || !(widget.message?.isScheduledKind ?? false)
      ? _defaultAt()
      : fromMs(widget.message!.at!);
  bool _custom = false;

  DateTime _defaultAt() {
    // Next whole hour.
    final now = ref.read(nowProvider);
    return DateTime(now.year, now.month, now.day, now.hour + 1);
  }

  @override
  void initState() {
    super.initState();
    _body.addListener(() => setState(() {}));
    _custom = !messagePresets.any((p) => p.$2 == _offset);
  }

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  TaskMessage get _draft => TaskMessage(
    id: widget.message?.id ?? '',
    taskId: widget.task.id,
    body: _body.text,
    mode: _mode,
    offsetMinutes: _offset,
    at: _mode == MessageMode.at ? toMs(_at) : null,
    updatedAt: 0,
    dirty: true,
  );

  Future<void> _save() async {
    final repo = ref.read(repositoryProvider);
    final at = _mode == MessageMode.at ? _at : null;
    final offset = _mode == MessageMode.deadline ? _offset : 0;
    if (widget.message == null) {
      await repo.addMessage(
        widget.task.id,
        body: _body.text,
        mode: _mode,
        offsetMinutes: offset,
        at: at,
      );
    } else {
      await repo.updateMessage(
        widget.message!.id,
        body: _body.text,
        mode: _mode,
        offsetMinutes: offset,
        at: at,
      );
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _at,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(
        () => _at = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _at.hour,
          _at.minute,
        ),
      );
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_at),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked != null) {
      setState(
        () => _at = DateTime(
          _at.year,
          _at.month,
          _at.day,
          picked.hour,
          picked.minute,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final z = context.sizes;
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final settings = ref.watch(settingsProvider);
    final now = ref.watch(nowProvider);
    final when = messageTime(_draft, widget.task, settings.reminderMinutes);
    final noDeadline =
        _mode == MessageMode.deadline && widget.task.deadlineDate == null;
    final past = when != null && !when.isAfter(now);
    final canSave = _body.text.trim().isNotEmpty && !noDeadline;

    final unit = _Unit.values.lastWhere(
      (u) => _offset.abs() % u.minutes == 0,
      orElse: () => _Unit.minute,
    );
    final amount = _offset.abs() ~/ unit.minutes;

    return SafeArea(
      child: SingleChildScrollView(
        padding: sheetPadding(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitle(
              widget.message == null ? 'Hẹn tin nhắn' : 'Sửa tin nhắn',
              subtitle: 'Gửi cho chính bạn · ${widget.task.title}',
            ),
            TextField(
              controller: _body,
              autofocus: widget.message == null,
              minLines: 2,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Vd: Nhớ in 2 bản hợp đồng, mang con dấu',
              ),
            ),
            SizedBox(height: z.space(4)),
            SegmentedButton<MessageMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: MessageMode.deadline,
                  label: Text('Theo Deadline'),
                ),
                ButtonSegment(
                  value: MessageMode.at,
                  label: Text('Giờ cố định'),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: (v) => setState(() => _mode = v.first),
            ),
            SizedBox(height: z.space(3)),
            if (_mode == MessageMode.deadline) ...[
              Wrap(
                spacing: z.space(2),
                runSpacing: z.space(2),
                children: [
                  for (final (label, minutes) in messagePresets)
                    ChoiceChip(
                      label: Text(label),
                      showCheckmark: false,
                      selected: !_custom && _offset == minutes,
                      onSelected: (_) => setState(() {
                        _offset = minutes;
                        _custom = false;
                      }),
                    ),
                  ChoiceChip(
                    label: const Text('Tùy chọn'),
                    showCheckmark: false,
                    selected: _custom,
                    onSelected: (_) => setState(() => _custom = true),
                  ),
                ],
              ),
              if (_custom) ...[
                SizedBox(height: z.space(3)),
                Row(
                  children: [
                    SizedBox(
                      width: z.space(18),
                      child: TextFormField(
                        initialValue: amount == 0 ? '' : '$amount',
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(isDense: true),
                        onChanged: (v) {
                          final n = int.tryParse(v) ?? 0;
                          setState(
                            () => _offset =
                                n * unit.minutes * (_offset > 0 ? 1 : -1),
                          );
                        },
                      ),
                    ),
                    SizedBox(width: z.space(2)),
                    DropdownButton<_Unit>(
                      value: unit,
                      items: [
                        for (final u in _Unit.values)
                          DropdownMenuItem(value: u, child: Text(u.label)),
                      ],
                      onChanged: (u) => setState(
                        () => _offset =
                            amount * u!.minutes * (_offset > 0 ? 1 : -1),
                      ),
                    ),
                    SizedBox(width: z.space(2)),
                    Expanded(
                      child: SegmentedButton<bool>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(value: false, label: Text('Trước')),
                          ButtonSegment(value: true, label: Text('Sau')),
                        ],
                        selected: {_offset > 0},
                        onSelectionChanged: (v) => setState(
                          () => _offset = _offset.abs() * (v.first ? 1 : -1),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ] else
              Wrap(
                spacing: z.space(2),
                children: [
                  InfoChip(
                    leading: Icon(Icons.event, size: z.iconXs),
                    label: formatLongDay(_at),
                    onTap: _pickDate,
                  ),
                  InfoChip(
                    leading: Icon(Icons.schedule, size: z.iconXs),
                    label: formatTime(_at),
                    onTap: _pickTime,
                  ),
                ],
              ),
            SizedBox(height: z.space(4)),
            // Where it lands, in words, before saving.
            Container(
              padding: EdgeInsets.all(z.space(3)),
              decoration: BoxDecoration(
                color: noDeadline || past
                    ? colors.overdueSoft
                    : colors.primarySoft,
                borderRadius: BorderRadius.circular(z.radiusMd),
              ),
              child: Row(
                children: [
                  Icon(
                    noDeadline || past
                        ? Icons.error_outline
                        : Icons.notifications_active_outlined,
                    size: z.iconSm,
                    color: noDeadline || past
                        ? colors.overdue
                        : AppColors.of(context).primaryText,
                  ),
                  SizedBox(width: z.space(2)),
                  Expanded(
                    child: Text(
                      noDeadline
                          ? 'Task chưa có Deadline: chọn "Giờ cố định", '
                                'hoặc đặt Deadline trước.'
                          : past
                          ? 'Thời điểm ${formatTime(when)} '
                                '${formatShortDay(when)} đã qua, tin nhắn '
                                'sẽ không được gửi.'
                          : 'Sẽ gửi lúc ${formatTime(when!)} '
                                '${formatLongDay(when)}'
                                '${_mode == MessageMode.deadline ? ', tự dời theo khi đổi Deadline' : ''}.',
                      style: text.bodySmall?.copyWith(
                        color: noDeadline || past ? colors.overdue : colors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: z.space(4)),
            FilledButton.icon(
              onPressed: canSave ? _save : null,
              icon: const Icon(Icons.schedule_send),
              label: Text(widget.message == null ? 'Hẹn tin nhắn' : 'Lưu'),
            ),
          ],
        ),
      ),
    );
  }
}
