import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import 'package:tick_bubble/tick_bubble.dart';

import '../../app/sizes.dart';
import '../../app/theme.dart';
import '../../core/dates.dart';
import '../../core/format.dart';
import '../../data/db/database.dart';
import '../../data/repository.dart';
import '../../domain/messages.dart';
import '../../domain/note_text.dart';
import '../../domain/task_rules.dart';
import '../../reminders/reminders.dart';
import '../../services/image_download.dart';
import '../../services/image_store.dart';
import '../../services/link_title.dart';
import '../../state/providers.dart';
import '../../sync/sync_controller.dart';
import '../common/task_tile.dart';
import '../common/typing.dart';
import '../common/undo.dart';
import '../common/widgets.dart';
import '../deadline/deadline_sheet.dart';
import '../projects/project_picker.dart';
import 'messages_section.dart';
import 'task_chat.dart';

final _urlPattern = RegExp(r'^(https?://|www\.)\S+$', caseSensitive: false);

bool looksLikeUrl(String text) => _urlPattern.hasMatch(text.trim());

/// Active sub-view inside [TaskDetailView]: full details/Note or Messenger chat.
enum TaskDetailPane { info, chat }

/// Pops out a floating chat bubble for [task] on Android.
Future<void> popOutTaskBubble(
  BuildContext context,
  WidgetRef ref,
  Task task,
) async {
  final projects = ref.read(projectMapProvider);
  final groups = ref.read(groupMapProvider);
  final messages = ref.read(messagesProvider(task.id)).value ?? const [];
  final latestText = messages.isNotEmpty
      ? messages.last.body
      : 'Ghi chú & trao đổi cho Task';
  final detail = [
    if (task.deadlineDate != null)
      'Deadline ${formatDeadline(task.deadlineDate, task.deadlineTime, withYear: false)}',
    ?projectLabelOf(task, projects, groups),
  ].join(' · ');
  try {
    await TickBubble.showBubble(
      BubbleMessage(
        id: reminderId('bubble:${task.id}', 0),
        at: ref.read(clockProvider)(),
        taskId: task.id,
        text: latestText,
        taskTitle: task.title,
        detail: detail,
        height: context.sizes.bubbleHeight.round(),
        color: projectColorOf(task, projects, groups),
      ),
    );
    if (context.mounted) {
      showMessage(context, 'Đã bật bong bóng chat cho Task');
    }
  } on Object {
    if (context.mounted) {
      showMessage(context, 'Thiết bị chưa bật bong bóng chat');
    }
  }
}

/// Phone: Chi tiết Task as its own page.
///
/// Phones are mostly for reading and ticking, so the page opens read-only:
/// larger text, links as buttons, the Note as plain reading. The pencil
/// switches to the same editor as on Desktop.
class TaskDetailPage extends ConsumerStatefulWidget {
  const TaskDetailPage({
    super.key,
    required this.taskId,
    this.initialPane = TaskDetailPane.info,
  });

  final String taskId;
  final TaskDetailPane initialPane;

  @override
  ConsumerState<TaskDetailPage> createState() => _TaskDetailPageState();
}

class _TaskDetailPageState extends ConsumerState<TaskDetailPage> {
  bool _editing = false;
  late TaskDetailPane _pane = widget.initialPane;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_editing ? 'Sửa Task' : 'Chi tiết'),
      actions: [
        if (_editing)
          TextButton.icon(
            onPressed: () => setState(() => _editing = false),
            icon: const Icon(Icons.check),
            label: const Text('Xong'),
          )
        else
          IconButton(
            tooltip: 'Sửa',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => setState(() => _editing = true),
          ),
        _TaskMenu(taskId: widget.taskId, popOnDelete: true),
      ],
    ),
    body: TaskDetailView(
      taskId: widget.taskId,
      showHeader: false,
      editable: _editing,
      initialPane: _pane,
      onPaneChanged: (p) => setState(() => _pane = p),
    ),
    // Read mode on Info tab: the moves made on the go stay under the thumb.
    // On Chat tab, the Messenger composer sits at the bottom instead.
    bottomNavigationBar: _editing || _pane == TaskDetailPane.chat
        ? null
        : _ActionBar(taskId: widget.taskId),
  );
}

class _ActionBar extends ConsumerWidget {
  const _ActionBar({required this.taskId});

  final String taskId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final task = ref.watch(taskProvider(taskId)).value;
    if (task == null) return const SizedBox.shrink();
    final colors = AppColors.of(context);
    final z = context.sizes;
    return Material(
      color: colors.surface,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            z.space(4),
            z.space(2),
            z.space(4),
            z.space(2),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 4,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: task.isClosed
                        ? colors.inkMuted
                        : colors.success,
                  ),
                  onPressed: () => setStatusWithUndo(context, ref, [
                    task.id,
                  ], task.isClosed ? TaskStatus.open : TaskStatus.success),
                  icon: Icon(task.isClosed ? Icons.undo : Icons.check),
                  label: FittedBox(
                    child: Text(task.isClosed ? 'Mở lại' : 'Success'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Detail pane, shared by the phone page and the Desktop column.
/// Every field saves as you type; there is no Save button.
class TaskDetailView extends ConsumerStatefulWidget {
  const TaskDetailView({
    super.key,
    required this.taskId,
    this.showHeader = true,
    this.onBack,
    this.editable = true,
    this.initialPane = TaskDetailPane.info,
    this.onPaneChanged,
  });

  final String taskId;
  final bool showHeader;

  /// False on the phone page until the pencil is pressed.
  final bool editable;

  /// Shown in two-column layout, where the detail covers the list.
  final VoidCallback? onBack;

  final TaskDetailPane initialPane;
  final ValueChanged<TaskDetailPane>? onPaneChanged;

  @override
  ConsumerState<TaskDetailView> createState() => _TaskDetailViewState();
}

class _TaskDetailViewState extends ConsumerState<TaskDetailView> {
  /// Shared with the Note editor, so the page scrolls the caret above the
  /// on-screen keyboard while typing.
  final _scroll = ScrollController();
  late TaskDetailPane _pane = widget.initialPane;

  void _setPane(TaskDetailPane pane) {
    if (_pane == pane) return;
    setState(() => _pane = pane);
    widget.onPaneChanged?.call(pane);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final taskId = widget.taskId;
    final showHeader = widget.showHeader;
    final onBack = widget.onBack;
    final editable = widget.editable;
    final task = ref.watch(taskProvider(taskId)).value;
    if (task == null) {
      return const EmptyState(
        icon: Icons.task_alt,
        text: 'Chọn 1 Task để xem chi tiết.',
      );
    }
    final allMessages = ref.watch(messagesProvider(taskId)).value ?? const [];
    final messageCount = [
      for (final m in allMessages)
        if (!m.isLog) m,
    ].length;
    final android = defaultTargetPlatform == TargetPlatform.android;
    final pad = context.space(5);

    final switcher = Row(
      children: [
        Expanded(
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<TaskDetailPane>(
              showSelectedIcon: false,
              style: ButtonStyle(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.padded,
                padding: WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: context.space(2)),
                ),
              ),
              segments: [
                const ButtonSegment(
                  value: TaskDetailPane.info,
                  label: Text('Thông tin', maxLines: 1, softWrap: false),
                ),
                ButtonSegment(
                  value: TaskDetailPane.chat,
                  label: Text(
                    messageCount > 0 ? 'Chat ($messageCount)' : 'Chat',
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ],
              selected: {_pane},
              onSelectionChanged: (v) => _setPane(v.first),
            ),
          ),
        ),
        if (android && !showHeader) ...[
          SizedBox(width: context.space(2)),
          IconButton(
            tooltip: 'Mở bong bóng chat',
            icon: const Icon(Icons.chat_bubble_outline),
            onPressed: () => popOutTaskBubble(context, ref, task),
          ),
        ],
      ],
    );

    if (_pane == TaskDetailPane.chat) {
      return _PasteAndDrop(
        task: task,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(pad, 0, pad, context.space(2)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (showHeader)
                    Row(
                      children: [
                        if (onBack != null)
                          IconButton(
                            tooltip: 'Quay lại',
                            icon: const Icon(Icons.arrow_back),
                            onPressed: onBack,
                          ),
                        Expanded(child: switcher),
                        SizedBox(width: context.space(1)),
                        _TaskMenu(taskId: taskId),
                      ],
                    ),
                  if (editable)
                    _TitleField(task: task)
                  else
                    _ReadTitle(task: task),
                  SizedBox(height: context.space(2)),
                  _MetaChips(task: task, editable: editable),
                  if (!showHeader) ...[
                    SizedBox(height: context.space(2)),
                    switcher,
                  ],
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: TaskChatSection(
                task: task,
                initialSendAs: BubbleSendAs.chat,
                onAttachImage: () => pickImages(context, ref, task.id),
                onAttachLink: () => editLink(context, ref, task.id),
              ),
            ),
          ],
        ),
      );
    }

    final body = ListView(
      controller: _scroll,
      padding: EdgeInsets.fromLTRB(pad, 0, pad, context.space(6)),
      children: [
        if (showHeader)
          Row(
            children: [
              if (onBack != null)
                IconButton(
                  tooltip: 'Quay lại',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: onBack,
                ),
              Expanded(child: switcher),
              SizedBox(width: context.space(1)),
              _TaskMenu(taskId: taskId),
            ],
          ),
        if (editable) _TitleField(task: task) else _ReadTitle(task: task),
        SizedBox(height: context.space(3)),
        LayoutBuilder(
          builder: (context, c) {
            final text = Theme.of(context).textTheme;
            // One text size for all four, picked by the pane width.
            final narrow = c.maxWidth < context.space(90);
            return SizedBox(
              width: double.infinity,
              child: SegmentedButton<TaskStatus>(
                showSelectedIcon: false,
                style: ButtonStyle(
                  textStyle: WidgetStatePropertyAll(
                    narrow ? text.labelMedium : text.labelLarge,
                  ),
                  // Narrow pane: less padding, so four labels fit whole.
                  padding: narrow
                      ? WidgetStatePropertyAll(
                          EdgeInsets.symmetric(horizontal: context.space(1)),
                        )
                      : null,
                ),
                segments: [
                  for (final s in TaskStatus.values)
                    ButtonSegment(
                      value: s,
                      label: Text(statusLabel(s), maxLines: 1, softWrap: false),
                    ),
                ],
                selected: {task.status},
                onSelectionChanged: (v) =>
                    setStatusWithUndo(context, ref, [task.id], v.first),
              ),
            );
          },
        ),
        SizedBox(height: context.space(3)),
        _MetaChips(task: task, editable: editable),
        if (!showHeader) ...[
          SizedBox(height: context.space(2.5)),
          switcher,
        ],
        MessagesSection(
          task: task,
          onOpenChat: () => _setPane(TaskDetailPane.chat),
        ),
        _LinksAndImages(task: task, editable: editable),
        if (editable || task.noteText.trim().isNotEmpty) ...[
          const SectionLabel('Note', inset: false),
          NoteEditor(
            key: ValueKey('note-${task.id}-$editable'),
            task: task,
            readOnly: !editable,
            scrollController: _scroll,
          ),
        ],
        _Footer(task: task, editable: editable),
      ],
    );

    return _PasteAndDrop(task: task, child: body);
  }
}

/// Phone read mode: the title as text, larger, selectable.
class _ReadTitle extends StatelessWidget {
  const _ReadTitle({required this.task});

  final Task task;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TickBox(task: task, factor: 1.2),
        SizedBox(width: context.space(1)),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(top: context.space(2)),
            child: SelectableText(
              task.title.isEmpty ? '(Chưa có tên)' : task.title,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: task.isClosed ? colors.closed : colors.ink,
                decoration: task.isClosed && task.status != TaskStatus.success
                    ? TextDecoration.lineThrough
                    : null,
                decorationColor: colors.closed,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// When the Task was made and closed, and the autosave hint.
class _Footer extends StatelessWidget {
  const _Footer({required this.task, this.editable = true});

  final Task task;
  final bool editable;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final style = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: colors.closed);
    String at(int ms) {
      final d = fromMs(ms);
      return '${formatTime(d)} ${formatDate(d)}';
    }

    final facts = [
      'Tạo lúc ${at(task.createdAt)}',
      if (task.isClosed && task.statusAt != null)
        '${statusLabel(task.status)} lúc ${at(task.statusAt!)}',
    ];
    // One quiet line: when it was made / closed, and that it saves itself.
    return Padding(
      padding: EdgeInsets.only(top: z.space(6)),
      child: Row(
        children: [
          Expanded(child: Text(facts.join(' · '), style: style)),
          if (editable)
            Tooltip(
              message: 'Tự động lưu',
              child: Icon(
                Icons.cloud_done_outlined,
                size: z.iconXs,
                color: colors.closed,
              ),
            ),
        ],
      ),
    );
  }
}

/// Ctrl+V pastes a link or an image; files dropped from the computer are
/// added as images.
class _PasteAndDrop extends ConsumerWidget {
  const _PasteAndDrop({required this.task, required this.child});

  final Task task;
  final Widget child;

  bool get _desktop =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  Future<void> _paste(BuildContext context, WidgetRef ref) async {
    // Inside a text field Ctrl+V is ordinary paste.
    if (isTyping()) return;
    Uint8List? image;
    try {
      image = await Pasteboard.image;
    } on Object {
      // No image support here: a copied link still works.
    }
    if (image != null && context.mounted) {
      await addImageBytes(context, ref, task.id, image);
      return;
    }
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (text != null && looksLikeUrl(text) && context.mounted) {
      await addLinkWithTitle(
        ref.read(repositoryProvider),
        task.id,
        text.trim(),
        fetch: ref.read(linkTitleFetcherProvider),
      );
      if (context.mounted) showMessage(context, 'Đã thêm link');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!_desktop) return child;
    // Ctrl+V outside text fields adds the copied image or link; inside a
    // field the key is left alone so the field pastes as usual.
    return ShortcutsOutsideText(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyV, control: true): () =>
            _paste(context, ref),
        const SingleActivator(LogicalKeyboardKey.keyV, meta: true): () =>
            _paste(context, ref),
      },
      child: Focus(
        child: Builder(
          // A click on the pane (not in a field) puts the keyboard focus
          // here, so the Ctrl+V above reaches it.
          builder: (context) => Listener(
            onPointerDown: (_) {
              final node = Focus.of(context);
              if (!node.hasFocus) node.requestFocus();
            },
            child: DropTarget(
              onDragDone: (detail) async {
                for (final f in detail.files) {
                  final bytes = await f.readAsBytes();
                  if (!context.mounted) return;
                  await addImageBytes(context, ref, task.id, bytes);
                }
              },
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class _TaskMenu extends ConsumerWidget {
  const _TaskMenu({required this.taskId, this.popOnDelete = false});

  final String taskId;
  final bool popOnDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PopupMenuButton<String>(
    tooltip: 'Thêm',
    icon: const Icon(Icons.more_vert),
    onSelected: (v) async {
      if (v == 'dup') {
        final id = await ref.read(repositoryProvider).duplicateTask(taskId);
        if (id != null) {
          ref.read(selectedTaskProvider.notifier).set(id);
          if (context.mounted) showMessage(context, 'Đã nhân đôi Task');
        }
      } else if (v == 'deadline') {
        final task = await ref.read(repositoryProvider).getTask(taskId);
        if (task != null && context.mounted) {
          await changeDeadline(context, ref, [task]);
        }
      } else if (v == 'del') {
        await deleteWithUndo(context, ref, [taskId]);
        if (popOnDelete && context.mounted) Navigator.pop(context);
      }
    },
    itemBuilder: (_) => const [
      // Moving a Task is deliberate: here, not on a button or a swipe.
      PopupMenuItem(value: 'deadline', child: Text('Dời ngày…')),
      PopupMenuItem(value: 'dup', child: Text('Nhân đôi')),
      PopupMenuItem(value: 'del', child: Text('Xóa')),
    ],
  );
}

class _TitleField extends ConsumerStatefulWidget {
  const _TitleField({required this.task});

  final Task task;

  @override
  ConsumerState<_TitleField> createState() => _TitleFieldState();
}

class _TitleFieldState extends ConsumerState<_TitleField> {
  late final _controller = TextEditingController(text: widget.task.title);
  final _focus = FocusNode();
  Timer? _debounce;

  /// Kept so the last edit can still be saved in dispose(), where `ref`
  /// may no longer be used.
  late Repository _repo = ref.read(repositoryProvider);

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _save();
    });
  }

  @override
  void didUpdateWidget(_TitleField old) {
    super.didUpdateWidget(old);
    // Another Task, or a change pulled from the other device.
    if (old.task.id != widget.task.id ||
        (!_focus.hasFocus && _controller.text != widget.task.title)) {
      _debounce?.cancel();
      _controller.text = widget.task.title;
    }
  }

  void _save() {
    _debounce?.cancel();
    final text = _controller.text.trim();
    if (text.isNotEmpty && text != widget.task.title) {
      _repo.setTitle(widget.task.id, text);
    }
  }

  @override
  void dispose() {
    _save();
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _repo = ref.watch(repositoryProvider);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TickBox(task: widget.task, factor: 1.1),
        SizedBox(width: context.space(1)),
        Expanded(
          child: TextField(
            controller: _controller,
            focusNode: _focus,
            maxLines: null,
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            decoration: InputDecoration(
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              hintText: 'Tên Task',
              isDense: true,
              contentPadding: EdgeInsets.symmetric(vertical: context.space(2)),
            ),
            onChanged: (_) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 600), _save);
            },
            onSubmitted: (_) => _save(),
          ),
        ),
      ],
    );
  }
}

class _MetaChips extends ConsumerWidget {
  const _MetaChips({required this.task, this.editable = true});

  final Task task;

  /// Read mode: the Project chip is information, not a picker.
  final bool editable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final now = ref.watch(nowProvider);
    final projects = ref.watch(projectMapProvider);
    final groups = ref.watch(groupMapProvider);
    final color = projectColorOf(task, projects, groups);
    final moves = ref.watch(extrasProvider).value?[task.id]?.moves ?? 0;
    final overdue = task.isOverdue(now);
    final z = context.sizes;
    final text = Theme.of(context).textTheme;
    // How far the Deadline is, in words.
    final day = task.deadlineDay;
    final String? relative = task.isClosed || day == null
        ? null
        : overdue
        ? (task.daysLate(now) > 0
              ? 'Trễ ${task.daysLate(now)} ngày'
              : 'Quá giờ')
        : isSameDay(day, now)
        ? 'Hôm nay'
        : daysBetween(now, day) == 1
        ? 'Ngày mai'
        : 'Còn ${daysBetween(now, day)} ngày';
    return Wrap(
      spacing: z.space(2),
      runSpacing: z.space(2),
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        InfoChip(
          // Relative time inside the chip: one thing to read, not two.
          label: relative == null
              ? formatDeadline(task.deadlineDate, task.deadlineTime)
              : '${formatDeadline(task.deadlineDate, task.deadlineTime)}'
                    ' · $relative',
          foreground: task.deadlineDate == null
              ? colors.inkMuted
              : overdue
              ? colors.overdue
              : AppColors.of(context).primaryText,
          background: task.deadlineDate == null
              ? null
              : overdue
              ? colors.overdueSoft
              : colors.primarySoft,
          onTap: () => changeDeadline(context, ref, [task]),
        ),
        InfoChip(
          leading: ProjectDot(color == null ? colors.closed : Color(color)),
          label:
              projectLabelOf(task, projects, groups) ?? 'Không thuộc Project',
          onTap: !editable
              ? null
              : () async {
                  final picked = await pickProjectGroup(
                    context,
                    ref,
                    projectId: task.projectId,
                    groupId: effectiveGroupId(task, groups),
                  );
                  if (picked != null && context.mounted) {
                    await withUndo(
                      context,
                      ref,
                      'Đã đổi Project',
                      () => ref
                          .read(repositoryProvider)
                          .setProjectGroup(
                            [task.id],
                            picked.projectId,
                            picked.groupId,
                          ),
                    );
                  }
                },
        ),
        if (moves > 0)
          InkWell(
            borderRadius: BorderRadius.circular(z.radiusSm),
            onTap: () => _showHistory(context, ref),
            child: Padding(
              padding: EdgeInsets.all(z.space(1)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.history, size: z.iconXs, color: colors.inkMuted),
                  SizedBox(width: z.space(1)),
                  Text(
                    'Đã dời $moves lần',
                    style: text.bodyMedium?.copyWith(
                      color: moves >= 3 ? colors.overdue : colors.inkMuted,
                      decoration: TextDecoration.underline,
                      decorationColor: colors.line,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  void _showHistory(BuildContext context, WidgetRef ref) {
    showAdaptiveSheet<void>(
      context,
      (context) => Consumer(
        builder: (context, ref, _) {
          final history = ref.watch(historyProvider(task.id)).value ?? [];
          return SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: sheetPadding(context),
              children: [
                SheetTitle(
                  'Lịch sử dời',
                  subtitle: history.length >= 3
                      ? 'Task này đã bị dời ${history.length} lần'
                      : null,
                ),
                for (final h in history)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.event_repeat),
                    // Arrow as an icon: not every font has the glyph.
                    title: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: formatHistoryDeadline(h.oldDeadline)),
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: context.space(2),
                              ),
                              child: Icon(
                                Icons.arrow_forward,
                                size: context.sizes.iconXs,
                              ),
                            ),
                          ),
                          TextSpan(text: formatHistoryDeadline(h.newDeadline)),
                        ],
                      ),
                    ),
                    subtitle: Text(
                      'Lúc ${formatTime(fromMs(h.changedAt))} '
                      '${formatDate(fromMs(h.changedAt))}',
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// ------------------------------------------------------------ links, images

class _LinksAndImages extends ConsumerWidget {
  const _LinksAndImages({required this.task, this.editable = true});

  final Task task;

  /// Read mode hides every "add" control and empty sections.
  final bool editable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final links = ref.watch(linksProvider(task.id)).value ?? const [];
    final images = ref.watch(imagesProvider(task.id)).value ?? const [];
    final accent = Theme.of(context).colorScheme.primary;

    if (!editable) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (links.isNotEmpty) ...[
            SectionLabel('Hyperlink', inset: false, count: links.length),
            for (final l in links) _LinkCard(link: l, readOnly: true),
          ],
          if (images.isNotEmpty) ...[
            SectionLabel('Image', inset: false, count: images.length),
            _ImageStrip(taskId: task.id, images: images, readOnly: true),
          ],
        ],
      );
    }

    // Both empty: one line instead of two empty sections.
    if (links.isEmpty && images.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(top: context.space(4)),
        child: Row(
          children: [
            TextButton.icon(
              onPressed: () => editLink(context, ref, task.id),
              icon: const Icon(Icons.add),
              label: const Text('Link'),
            ),
            TextButton.icon(
              onPressed: () => pickImages(context, ref, task.id),
              icon: const Icon(Icons.add),
              label: const Text('Ảnh'),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionLabel(
          'Hyperlink',
          inset: false,
          count: links.isEmpty ? null : links.length,
        ),
        if (links.length < 2)
          for (final l in links) _LinkCard(link: l)
        else
          // Drag the handle to reorder; the order syncs to the other device.
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            padding: EdgeInsets.zero,
            onReorderItem: (from, to) {
              final ids = [for (final l in links) l.id];
              ids.insert(to, ids.removeAt(from));
              ref.read(repositoryProvider).reorderLinks(ids);
            },
            children: [
              for (var i = 0; i < links.length; i++)
                Row(
                  key: ValueKey(links[i].id),
                  children: [
                    ReorderableDragStartListener(
                      index: i,
                      child: Tooltip(
                        message: 'Kéo để đổi thứ tự',
                        child: Padding(
                          padding: EdgeInsets.only(right: context.space(1)),
                          child: Icon(
                            Icons.drag_indicator,
                            size: context.sizes.iconSm,
                            color: AppColors.of(context).closed,
                          ),
                        ),
                      ),
                    ),
                    Expanded(child: _LinkCard(link: links[i])),
                  ],
                ),
            ],
          ),
        TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: accent),
          onPressed: () => editLink(context, ref, task.id),
          icon: const Icon(Icons.add),
          label: const Text('Thêm link'),
        ),
        SectionLabel(
          'Image',
          inset: false,
          count: images.isEmpty ? null : images.length,
        ),
        _ImageStrip(taskId: task.id, images: images),
      ],
    );
  }
}

String _host(String url) {
  final uri = Uri.tryParse(url.startsWith('http') ? url : 'https://$url');
  return uri?.host.replaceFirst('www.', '') ?? url;
}

Uri _uri(String url) =>
    Uri.parse(url.startsWith('http') ? url : 'https://$url');

class _LinkCard extends ConsumerWidget {
  const _LinkCard({required this.link, this.readOnly = false});

  final TaskLink link;

  /// Read mode: an "open" arrow instead of the edit menu button; holding
  /// the card still offers Copy.
  final bool readOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final text = Theme.of(context).textTheme;
    final uri = Uri.tryParse(link.url);
    final short = uri == null
        ? link.url
        : '${_host(link.url)}${uri.path == '/' ? '' : uri.path}';

    Future<void> menu(Offset at) async {
      final v = await showMenu<String>(
        context: context,
        position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, 0),
        items: const [
          PopupMenuItem(value: 'edit', child: Text('Sửa')),
          PopupMenuItem(value: 'copy', child: Text('Copy')),
          PopupMenuItem(value: 'del', child: Text('Xóa')),
        ],
      );
      if (!context.mounted) return;
      switch (v) {
        case 'edit':
          await editLink(context, ref, link.taskId, link: link);
        case 'copy':
          await Clipboard.setData(ClipboardData(text: link.url));
          if (context.mounted) showMessage(context, 'Đã copy link');
        case 'del':
          await withUndo(
            context,
            ref,
            'Đã xóa link',
            () => ref.read(repositoryProvider).deleteLink(link.id),
          );
      }
    }

    return Padding(
      padding: EdgeInsets.only(bottom: z.space(2)),
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(z.radiusLg),
          side: BorderSide(color: colors.line),
        ),
        child: GestureDetector(
          onLongPressStart: (d) => menu(d.globalPosition),
          onSecondaryTapDown: (d) => menu(d.globalPosition),
          child: InkWell(
            borderRadius: BorderRadius.circular(z.radiusLg),
            onTap: () =>
                launchUrl(_uri(link.url), mode: LaunchMode.externalApplication),
            child: Padding(
              padding: EdgeInsets.all(z.space(2.5)),
              child: Row(
                children: [
                  Container(
                    width: z.touch * 0.75,
                    height: z.touch * 0.75,
                    decoration: BoxDecoration(
                      color: colors.surfaceMuted,
                      borderRadius: BorderRadius.circular(z.radiusMd),
                    ),
                    child: Icon(
                      Icons.link,
                      size: z.iconSm,
                      color: colors.inkMuted,
                    ),
                  ),
                  SizedBox(width: z.space(3)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          link.title ?? _host(link.url),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          short,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(
                            color: colors.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (readOnly)
                    Padding(
                      padding: EdgeInsets.all(z.space(3)),
                      child: Icon(
                        Icons.open_in_new,
                        size: z.iconSm,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    )
                  else
                    // Visible way to the menu, besides holding the card.
                    IconButton(
                      tooltip: 'Sửa, Copy, Xóa',
                      iconSize: z.iconSm,
                      color: colors.inkMuted,
                      icon: const Icon(Icons.more_horiz),
                      onPressed: () {
                        final box = context.findRenderObject() as RenderBox;
                        menu(box.localToGlobal(box.size.topRight(Offset.zero)));
                      },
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

/// Adds or edits a link. A URL on the clipboard is suggested.
Future<void> editLink(
  BuildContext context,
  WidgetRef ref,
  String taskId, {
  TaskLink? link,
}) async {
  var suggestion = '';
  if (link == null) {
    final clip = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (looksLikeUrl(clip)) suggestion = clip.trim();
  }
  if (!context.mounted) return;
  final url = TextEditingController(text: link?.url ?? suggestion);
  final title = TextEditingController(text: link?.title ?? '');
  final saved = await showAdaptiveSheet<bool>(
    context,
    (context) => SafeArea(
      child: Padding(
        padding: sheetPadding(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitle(
              link == null ? 'Thêm link' : 'Sửa link',
              subtitle: suggestion.isNotEmpty
                  ? 'Đã điền sẵn link trong Clipboard'
                  : null,
            ),
            TextField(
              controller: url,
              autofocus: true,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'URL',
                border: OutlineInputBorder(),
              ),
            ),
            SizedBox(height: context.space(2.5)),
            TextField(
              controller: title,
              decoration: const InputDecoration(
                labelText: 'Title (tùy chọn)',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => Navigator.pop(context, true),
            ),
            SizedBox(height: context.space(3)),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Lưu'),
            ),
          ],
        ),
      ),
    ),
  );
  if (saved != true || url.text.trim().isEmpty) return;
  final repo = ref.read(repositoryProvider);
  if (link == null) {
    await addLinkWithTitle(
      repo,
      taskId,
      url.text,
      title: title.text,
      fetch: ref.read(linkTitleFetcherProvider),
    );
  } else {
    await repo.updateLink(link.id, url.text, title.text);
  }
}

/// Compresses and stores an image for [taskId].
Future<void> addImageBytes(
  BuildContext context,
  WidgetRef ref,
  String taskId,
  Uint8List bytes,
) async {
  final id = const Uuid().v4();
  final stored = await ImageStore.save(id, bytes);
  if (stored == null) {
    if (context.mounted) showMessage(context, 'File không phải ảnh');
    return;
  }
  await ref
      .read(repositoryProvider)
      .addImage(
        taskId,
        id: id,
        localPath: stored.path,
        width: stored.width,
        height: stored.height,
      );
}

/// Camera or gallery on Android/iOS, file picker on Desktop; returns raw bytes.
Future<List<Uint8List>> pickImageBytes(BuildContext context) async {
  final files = <XFile>[];
  if (Platform.isAndroid || Platform.isIOS) {
    final source = await showAdaptiveSheet<ImageSource>(
      context,
      (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Camera'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Thư viện'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return const [];
    final picker = ImagePicker();
    if (source == ImageSource.camera) {
      final f = await picker.pickImage(source: source);
      if (f != null) files.add(f);
    } else {
      files.addAll(await picker.pickMultiImage());
    }
  } else {
    files.addAll(
      await openFiles(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Ảnh',
            extensions: ['jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp'],
          ),
        ],
      ),
    );
  }
  final out = <Uint8List>[];
  for (final f in files) {
    out.add(await f.readAsBytes());
  }
  return out;
}

/// Camera or gallery on Android, file picker on Windows.
Future<void> pickImages(
  BuildContext context,
  WidgetRef ref,
  String taskId,
) async {
  final list = await pickImageBytes(context);
  for (final bytes in list) {
    if (!context.mounted) return;
    await addImageBytes(context, ref, taskId, bytes);
  }
}

class _ImageStrip extends ConsumerWidget {
  Future<void> _imageMenu(
    BuildContext context,
    WidgetRef ref,
    int i,
    Offset at,
  ) async {
    final picked = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, at.dy),
      items: [
        const PopupMenuItem(value: 'download', child: Text('Tải xuống')),
        if (i > 0) ...[
          const PopupMenuItem(value: 'first', child: Text('Đưa lên đầu')),
          const PopupMenuItem(value: 'left', child: Text('Sang trái')),
        ],
        if (i < images.length - 1)
          const PopupMenuItem(value: 'right', child: Text('Sang phải')),
        const PopupMenuItem(value: 'delete', child: Text('Xóa ảnh')),
      ],
    );
    if (picked == null || !context.mounted) return;
    if (picked == 'download') {
      await downloadTaskImage(
        context,
        ref,
        images[i],
        index: images.length > 1 ? i + 1 : null,
      );
      return;
    }
    final repo = ref.read(repositoryProvider);
    if (picked == 'delete') {
      await withUndo(
        context,
        ref,
        'Đã xóa ảnh',
        () => repo.deleteImage(images[i].id),
        group: 'image-delete',
        items: 1,
        grouped: (n) => 'Đã xóa $n ảnh',
      );
      return;
    }
    final ids = [for (final img in images) img.id];
    final moved = ids.removeAt(i);
    ids.insert(switch (picked) {
      'first' => 0,
      'left' => i - 1,
      _ => i + 1,
    }, moved);
    await repo.reorderImages(ids);
  }

  const _ImageStrip({
    required this.taskId,
    required this.images,
    this.readOnly = false,
  });

  final String taskId;
  final List<TaskImage> images;

  /// Read mode: larger thumbnails, no add tile, no delete on hold.
  final bool readOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final size = context.sizes.thumbnail * (readOnly ? 1.25 : 1);
    return Wrap(
      spacing: context.space(2.5),
      runSpacing: context.space(2.5),
      children: [
        for (var i = 0; i < images.length; i++)
          GestureDetector(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ImageViewer(images: images, initial: i),
              ),
            ),
            // Hold (or right-click): move the picture or delete it.
            onLongPressStart: readOnly
                ? null
                : (d) => _imageMenu(context, ref, i, d.globalPosition),
            onSecondaryTapDown: readOnly
                ? null
                : (d) => _imageMenu(context, ref, i, d.globalPosition),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(context.sizes.radiusLg),
              child: SizedBox(
                width: size,
                height: size,
                child: LocalImage(image: images[i], fit: BoxFit.cover),
              ),
            ),
          ),
        if (!readOnly)
          InkWell(
            borderRadius: BorderRadius.circular(context.sizes.radiusLg),
            onTap: () => pickImages(context, ref, taskId),
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(context.sizes.radiusLg),
                border: Border.all(
                  color: colors.line,
                  width: context.sizes.hairline * 1.2,
                ),
              ),
              child: Icon(Icons.add, color: colors.inkMuted),
            ),
          ),
      ],
    );
  }
}

/// Shows the device copy of an image, downloading it from Drive if needed.
class LocalImage extends ConsumerStatefulWidget {
  const LocalImage({super.key, required this.image, this.fit});

  final TaskImage image;
  final BoxFit? fit;

  @override
  ConsumerState<LocalImage> createState() => _LocalImageState();
}

class _LocalImageState extends ConsumerState<LocalImage> {
  // Started once per image, not on every rebuild (each start could be a
  // Drive download).
  Future<String?>? _file;

  Future<String?> _load() =>
      _file ??= ref.read(syncProvider.notifier).ensureImage(widget.image);

  @override
  void didUpdateWidget(LocalImage old) {
    super.didUpdateWidget(old);
    if (old.image.id != widget.image.id) _file = null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final local = widget.image.localPath;
    if (local != null && File(local).existsSync()) {
      return Image.file(File(local), fit: widget.fit);
    }
    return FutureBuilder<String?>(
      future: _load(),
      builder: (context, snap) {
        if (snap.data != null) {
          return Image.file(File(snap.data!), fit: widget.fit);
        }
        return ColoredBox(
          color: colors.surfaceMuted,
          child: Icon(
            snap.connectionState == ConnectionState.done
                ? Icons.cloud_off_outlined
                : Icons.image_outlined,
            color: colors.closed,
          ),
        );
      },
    );
  }
}

/// Saves a copy of [image] where the user can find it (gallery on Android,
/// a picked place on desktop), fetching it from Drive first if needed.
Future<void> downloadTaskImage(
  BuildContext context,
  WidgetRef ref,
  TaskImage image, {
  int? index,
}) async {
  final path = await ref.read(syncProvider.notifier).ensureImage(image);
  if (!context.mounted) return;
  if (path == null) {
    showMessage(context, 'Ảnh chưa tải về máy, hãy kiểm tra kết nối');
    return;
  }
  final result = await downloadImage(
    path,
    downloadName(ref.read(clockProvider)(), index),
  );
  if (result is DownloadCancelled || !context.mounted) return;
  showMessage(context, result.message);
}

/// Full screen, swipe between images; "Tải xuống" saves the one shown.
class ImageViewer extends ConsumerStatefulWidget {
  const ImageViewer({super.key, required this.images, required this.initial});

  final List<TaskImage> images;
  final int initial;

  @override
  ConsumerState<ImageViewer> createState() => _ImageViewerState();
}

class _ImageViewerState extends ConsumerState<ImageViewer> {
  late final _pages = PageController(initialPage: widget.initial);
  late int _page = widget.initial;
  bool _saving = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _download() async {
    setState(() => _saving = true);
    try {
      await downloadTaskImage(
        context,
        ref,
        widget.images[_page],
        index: widget.images.length > 1 ? _page + 1 : null,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: widget.images.length > 1
          ? Text('${_page + 1}/${widget.images.length}')
          : null,
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: _saving ? null : _download,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.download_outlined),
            label: const Text('Tải xuống'),
          ),
        ),
      ],
    ),
    body: PageView.builder(
      controller: _pages,
      itemCount: widget.images.length,
      onPageChanged: (i) => setState(() => _page = i),
      itemBuilder: (_, i) => InteractiveViewer(
        maxScale: 5,
        child: Center(child: LocalImage(image: widget.images[i])),
      ),
    ),
  );
}

// ------------------------------------------------------------ note

/// Note editor: always ready to type, with font size and alignment only.
/// Stored as Quill Delta JSON; URLs become links as you type.
class NoteEditor extends ConsumerStatefulWidget {
  const NoteEditor({
    super.key,
    required this.task,
    this.readOnly = false,
    this.scrollController,
  });

  final Task task;

  /// The page's scroll controller. The editor itself does not scroll, so
  /// without it the caret could stay hidden under the keyboard.
  final ScrollController? scrollController;

  /// Read mode: no toolbar, no cursor; links still open.
  final bool readOnly;

  @override
  ConsumerState<NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends ConsumerState<NoteEditor> {
  late quill.QuillController _controller;
  final _focus = FocusNode();
  final _scroll = ScrollController();
  StreamSubscription<quill.DocChange>? _changes;
  Timer? _debounce;
  late String _saved;

  /// Kept so the last edit can still be saved in dispose(), where `ref`
  /// may no longer be used.
  late Repository _repo = ref.read(repositoryProvider);

  @override
  void initState() {
    super.initState();
    _load(widget.task);
    _focus.addListener(() => setState(() {}));
  }

  static quill.Document _document(String note) {
    if (note.trimLeft().startsWith('[')) {
      try {
        return quill.Document.fromJson(jsonDecode(note) as List);
      } on Object {
        // Fall through: keep the text as typed.
      }
    }
    final doc = quill.Document();
    if (note.isNotEmpty) doc.insert(0, note);
    return doc;
  }

  void _load(Task task) {
    _changes?.cancel();
    _saved = task.note;
    _controller = quill.QuillController(
      document: _document(task.note),
      selection: const TextSelection.collapsed(offset: 0),
      readOnly: widget.readOnly,
    );
    _changes = _controller.document.changes.listen((change) {
      if (change.source != quill.ChangeSource.local) return;
      _autoLink();
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 700), _save);
    });
  }

  @override
  void didUpdateWidget(NoteEditor old) {
    super.didUpdateWidget(old);
    if (old.task.id != widget.task.id) {
      _save(old.task.id);
      final previous = _controller;
      _load(widget.task);
      WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    } else if (!_focus.hasFocus && widget.task.note != _saved) {
      // Pulled from the other device while not editing here.
      final previous = _controller;
      _load(widget.task);
      WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    }
  }

  void _save([String? taskId]) {
    _debounce?.cancel();
    final json = jsonEncode(_controller.document.toDelta().toJson());
    if (json == _saved) return;
    // The stored JSON is what must fit a Sheet cell, not the visible text.
    if (json.length > noteMaxLength) return;
    final plain = noteToPlainText(json);
    _saved = json;
    _repo.setNote(taskId ?? widget.task.id, json, plain);
  }

  /// Turns the word just typed into a link when it looks like a URL.
  void _autoLink() {
    final sel = _controller.selection;
    if (!sel.isCollapsed || sel.baseOffset < 2) return;
    final text = _controller.document.toPlainText();
    final end = sel.baseOffset - 1; // the space or newline just typed
    if (end < 0 || end >= text.length || text[end].trim().isNotEmpty) return;
    var start = end;
    while (start > 0 && text[start - 1].trim().isNotEmpty) {
      start--;
    }
    final word = text.substring(start, end);
    if (!looksLikeUrl(word)) return;
    final style = _controller.document.collectStyle(start, word.length);
    if (style.attributes.containsKey(quill.Attribute.link.key)) return;
    _controller.formatText(
      start,
      word.length,
      quill.LinkAttribute(word.startsWith('http') ? word : 'https://$word'),
    );
  }

  @override
  void dispose() {
    _save();
    _changes?.cancel();
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _repo = ref.watch(repositoryProvider);
    final colors = AppColors.of(context);
    final storedLength = jsonEncode(
      _controller.document.toDelta().toJson(),
    ).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.readOnly) ...[
          _NoteToolbar(controller: _controller),
          SizedBox(height: context.space(2)),
        ],
        Container(
          constraints: BoxConstraints(
            minHeight: widget.readOnly ? 0 : context.sizes.noteMinHeight,
          ),
          padding: EdgeInsets.all(context.space(3.5)),
          decoration: BoxDecoration(
            color: colors.surfaceMuted,
            borderRadius: BorderRadius.circular(context.sizes.radiusLg),
            border: Border.all(
              color: _focus.hasFocus
                  ? Theme.of(context).colorScheme.primary
                  : colors.line,
            ),
          ),
          child: quill.QuillEditor(
            controller: _controller,
            focusNode: _focus,
            scrollController: widget.scrollController ?? _scroll,
            config: quill.QuillEditorConfig(
              scrollable: false,
              placeholder: 'Ghi chú...',
              onLaunchUrl: (url) =>
                  launchUrl(_uri(url), mode: LaunchMode.externalApplication),
            ),
          ),
        ),
        if (!widget.readOnly && storedLength > noteWarnLength)
          Padding(
            padding: EdgeInsets.only(top: context.space(1.5)),
            child: Text(
              storedLength > noteMaxLength
                  ? 'Note quá dài để đồng bộ (${storedLength ~/ 1000}k / '
                        '${noteMaxLength ~/ 1000}k ký tự kể cả định dạng): '
                        'phần mới chưa được lưu. Hãy rút gọn hoặc tách Task.'
                  : 'Note sắp chạm giới hạn (${storedLength ~/ 1000}k / '
                        '${noteMaxLength ~/ 1000}k ký tự kể cả định dạng)',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.overdue),
            ),
          ),
      ],
    );
  }
}

class _NoteToolbar extends StatelessWidget {
  const _NoteToolbar({required this.controller});

  final quill.QuillController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final style = controller.getSelectionStyle().attributes;
        final z = context.sizes;
        final size = style[quill.Attribute.size.key]?.value as String?;
        final align = style[quill.Attribute.align.key]?.value as String?;
        Widget button(
          String tooltip,
          Widget icon,
          bool selected,
          quill.Attribute<dynamic> attribute,
        ) => _ToolButton(
          tooltip: tooltip,
          selected: selected,
          onTap: () => controller.formatSelection(attribute),
          child: icon,
        );
        return Wrap(
          spacing: z.space(1),
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            button(
              'Chữ nhỏ',
              Text('A', style: TextStyle(fontSize: z.textSm * 0.9)),
              size == 'small',
              const quill.SizeAttribute('small'),
            ),
            button(
              'Chữ vừa',
              Text('A', style: TextStyle(fontSize: z.textMd)),
              size == null,
              const quill.SizeAttribute(null),
            ),
            button(
              'Chữ lớn',
              Text('A', style: TextStyle(fontSize: z.textLg * 1.1)),
              size == 'large',
              const quill.SizeAttribute('large'),
            ),
            SizedBox(width: z.space(2.5)),
            button(
              'Căn trái',
              Icon(Icons.format_align_left, size: z.iconSm),
              align == null || align == 'left',
              quill.Attribute.leftAlignment,
            ),
            button(
              'Căn giữa',
              Icon(Icons.format_align_center, size: z.iconSm),
              align == 'center',
              quill.Attribute.centerAlignment,
            ),
            button(
              'Căn phải',
              Icon(Icons.format_align_right, size: z.iconSm),
              align == 'right',
              quill.Attribute.rightAlignment,
            ),
          ],
        );
      },
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.tooltip,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  final String tooltip;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: selected ? colors.ink : colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(context.sizes.radiusMd),
          side: BorderSide(color: colors.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(context.sizes.radiusMd),
          // Keep the editor's selection while pressing the button.
          canRequestFocus: false,
          onTap: onTap,
          child: SizedBox(
            width: context.sizes.toolButton,
            height: context.sizes.toolButton * 0.94,
            child: Center(
              child: IconTheme(
                data: IconThemeData(
                  color: selected ? colors.surface : colors.ink,
                ),
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: selected ? colors.surface : colors.ink,
                  ),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
