import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/sizes.dart';
import '../../app/theme.dart';
import '../../core/dates.dart';
import '../../core/format.dart';
import '../../data/db/database.dart';
import '../../domain/messages.dart';
import '../../domain/quick_parse.dart';
import '../../domain/task_rules.dart';
import '../../services/link_title.dart';
import '../../state/providers.dart';
import '../common/undo.dart';
import '../common/widgets.dart';
import '../deadline/deadline_sheet.dart';
import 'messages_section.dart';

final _chatUrlRegex = RegExp(r'(https?://\S+)', caseSensitive: false);

/// Extracts the first URL in [text], if any.
String? extractFirstUrl(String text) {
  final raw = _chatUrlRegex.firstMatch(text)?.group(0);
  if (raw == null) return null;
  return _trimTrailingPunctuation(raw);
}

String _trimTrailingPunctuation(String url) =>
    url.replaceFirst(RegExp(r'[.,;:!?)\]]+$'), '');

/// How a message typed in the Messenger composer is sent.
enum BubbleSendAs {
  /// Instant self-chat note in the Task's Messenger stream.
  chat,

  /// A scheduled message of this Task, delivered on the chosen day.
  message,

  /// A new Task with the chosen day as Deadline.
  task,
}

/// What the composer will do with the typed text.
@immutable
class BubbleDraft {
  const BubbleDraft({
    required this.text,
    required this.date,
    required this.time,
    this.projectId,
    this.groupId,
    this.parsedAny = false,
    this.error,
  });

  final String text;
  final String? date;
  final String? time;
  final String? projectId;
  final String? groupId;
  final bool parsedAny;

  /// Why it cannot be sent yet, in words for the user.
  final String? error;
}

/// Works out the draft from what was typed and picked. Nhập nhanh ("mai
/// 9h", "t6", "#công ty") sets the day and time unless the user picked
/// them with the chip ([manual]). A scheduled message needs a day and a time
/// after [now]; an instant chat note only needs non-empty text; a Task may
/// have no day.
BubbleDraft resolveBubbleDraft({
  required String input,
  required BubbleSendAs sendAs,
  required String? date,
  required String? time,
  required bool manual,
  required DateTime now,
  required int defaultMinutes,
  Map<String, String> projects = const {},
  Map<String, ({String projectId, String name})> groups = const {},
}) {
  if (sendAs == BubbleSendAs.chat) {
    final text = input.trim();
    return BubbleDraft(
      text: text,
      date: null,
      time: null,
      error: text.isEmpty ? 'Nhập nội dung ghi chú chat' : null,
    );
  }
  final parsed = parseQuick(
    input.trim(),
    now,
    projects: projects,
    groups: groups,
  );
  final text = parsed.found ? parsed.title.trim() : input.trim();
  final d = manual ? date : (parsed.date ?? date);
  var t = manual ? time : (parsed.time ?? time);
  if (sendAs == BubbleSendAs.message) {
    t ??= timeKey(defaultMinutes ~/ 60, defaultMinutes % 60);
  }
  String? error;
  if (text.isEmpty) {
    error = sendAs == BubbleSendAs.message
        ? 'Nhập nội dung tin nhắn'
        : 'Nhập tên Task';
  } else if (sendAs == BubbleSendAs.message) {
    if (d == null) {
      error = 'Chọn ngày gửi tin nhắn';
    } else {
      final (h, m) = parseTimeKey(t!);
      final day = parseDateKey(d);
      if (!DateTime(day.year, day.month, day.day, h, m).isAfter(now)) {
        error = 'Chọn thời điểm sau bây giờ';
      }
    }
  }
  return BubbleDraft(
    text: text,
    date: d,
    time: t,
    projectId: parsed.projectId,
    groupId: parsed.groupId,
    parsedAny:
        parsed.date != null ||
        parsed.time != null ||
        parsed.projectId != null ||
        parsed.groupId != null,
    error: error,
  );
}

/// Classification of an item in the Task's Messenger timeline.
enum _ChatItemKind {
  /// Scheduled message whose time has arrived (shown on the left with Task avatar).
  incomingReminder,

  /// Instant self-chat note sent by the user (shown on the right in primary blue).
  outgoingChat,

  /// Scheduled message still in the future (shown in the collapsible "Sắp gửi" section).
  outgoingPending,

  /// System / action log entry (centered pill in chronological order).
  activityLog,
}

class _ChatItem {
  const _ChatItem({
    required this.message,
    required this.at,
    required this.kind,
  });

  final TaskMessage message;
  final DateTime at;
  final _ChatItemKind kind;
}

/// Messenger-style conversation view for a single [Task]:
/// - Interactive pinned message banner at the top (tap to jump & highlight,
///   list all when multiple are pinned, unpin with Undo);
/// - Chronological chat stream with date headers, incoming Task reminder
///   bubbles on the left, grouped self-chat bubbles on the right, inline
///   compact timestamps, tappable URLs, swipe-to-act, and centered activity
///   log pills;
/// - Collapsible "Sắp gửi" section cleanly separated from activity logs;
/// - Floating scroll-to-bottom button when scrolled up;
/// - Ultra-compact multi-mode composer with live Quick Parse preview and
///   quick attachment menu (Ảnh, Link, Ghim, Hẹn theo Deadline).
class TaskChatSection extends ConsumerStatefulWidget {
  const TaskChatSection({
    super.key,
    required this.task,
    this.initialSendAs = BubbleSendAs.chat,
    this.afterChange,
    this.headerActions,
    this.extraLogLines = const [],
    this.onAttachImage,
    this.onAttachLink,
  });

  final Task task;
  final BubbleSendAs initialSendAs;
  final Future<void> Function()? afterChange;
  final Widget? headerActions;
  final List<(String text, DateTime at, IconData? icon)> extraLogLines;
  final Future<void> Function()? onAttachImage;
  final Future<void> Function()? onAttachLink;

  @override
  ConsumerState<TaskChatSection> createState() => _TaskChatSectionState();
}

class _TaskChatSectionState extends ConsumerState<TaskChatSection> {
  final _localLogs = <(String, DateTime, IconData?)>[];

  @override
  Widget build(BuildContext context) {
    final z = context.sizes;
    final colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: TaskChatTimeline(
            task: widget.task,
            afterChange: widget.afterChange,
            extraLogLines: [...widget.extraLogLines, ..._localLogs],
          ),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(
            z.space(2.5),
            z.space(1),
            z.space(2.5),
            z.space(2),
          ),
          decoration: BoxDecoration(
            color: colors.surface,
            border: Border(top: BorderSide(color: colors.line)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ?widget.headerActions,
              if (widget.headerActions != null) SizedBox(height: z.space(1.5)),
              TaskChatComposer(
                task: widget.task,
                initialSendAs: widget.initialSendAs,
                afterChange: widget.afterChange,
                onAttachImage: widget.onAttachImage,
                onAttachLink: widget.onAttachLink,
                onTaskCreated: (text) => setState(
                  () => _localLogs.add((
                    text,
                    ref.read(clockProvider)(),
                    Icons.add_task,
                  )),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Scrollable Messenger timeline for [task], used both inside [BubblePage]
/// and inside [TaskDetailView].
class TaskChatTimeline extends ConsumerStatefulWidget {
  const TaskChatTimeline({
    super.key,
    required this.task,
    this.afterChange,
    this.extraLogLines = const [],
  });

  final Task task;
  final Future<void> Function()? afterChange;

  /// Ephemeral or extra log items to render at their timestamp.
  final List<(String text, DateTime at, IconData? icon)> extraLogLines;

  @override
  ConsumerState<TaskChatTimeline> createState() => _TaskChatTimelineState();
}

class _TaskChatTimelineState extends ConsumerState<TaskChatTimeline> {
  final _scrollController = ScrollController();
  final _messageKeys = <String, GlobalKey>{};
  bool _showScrollDown = false;
  bool _pendingExpanded = true;
  String? _highlightedId;
  Timer? _highlightTimer;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final show = _scrollController.offset > 120;
    if (show != _showScrollDown) {
      setState(() => _showScrollDown = show);
    }
  }

  void _scrollToBottom() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  GlobalKey _keyFor(String id) =>
      _messageKeys.putIfAbsent(id, () => GlobalKey());

  Future<void> _jumpToMessage(String id) async {
    final key = _messageKeys[id];
    final ctx = key?.currentContext;
    if (ctx != null) {
      await Scrollable.ensureVisible(
        ctx,
        alignment: 0.45,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
    if (!mounted) return;
    _highlightTimer?.cancel();
    setState(() => _highlightedId = id);
    _highlightTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _highlightedId = null);
    });
  }

  Future<void> _openPinnedSheet(List<TaskMessage> pinned) async {
    await showAdaptiveSheet<void>(
      context,
      (sheetContext) {
        final colors = AppColors.of(sheetContext);
        final z = sheetContext.sizes;
        final repo = ref.read(repositoryProvider);
        return SafeArea(
          child: SingleChildScrollView(
            padding: sheetPadding(sheetContext),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SheetTitle(
                  'Tin nhắn đã ghim (${pinned.length})',
                  subtitle: 'Chạm để nhảy đến tin gốc',
                ),
                for (final m in pinned)
                  Padding(
                    padding: EdgeInsets.only(bottom: z.space(1.5)),
                    child: Material(
                      color: colors.surfaceMuted,
                      borderRadius: BorderRadius.circular(z.radiusLg),
                      child: ListTile(
                        leading: Icon(
                          Icons.push_pin,
                          size: z.iconSm,
                          color: colors.primaryText,
                        ),
                        title: Text(
                          m.body,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          formatDeadline(
                            dateKey(fromMs(m.at ?? m.updatedAt)),
                            timeKey(
                              fromMs(m.at ?? m.updatedAt).hour,
                              fromMs(m.at ?? m.updatedAt).minute,
                            ),
                            withYear: false,
                          ),
                        ),
                        trailing: IconButton(
                          tooltip: 'Bỏ ghim',
                          icon: const Icon(Icons.close),
                          onPressed: () async {
                            Navigator.pop(sheetContext);
                            await withUndo(
                              context,
                              ref,
                              'Đã bỏ ghim tin nhắn',
                              () => repo.togglePinMessage(m.id, false),
                            );
                            await widget.afterChange?.call();
                          },
                        ),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          unawaited(_jumpToMessage(m.id));
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
      maxWidthUnits: 120,
    );
  }

  @override
  Widget build(BuildContext context) {
    final task = widget.task;
    final messages = ref.watch(messagesProvider(task.id)).value ?? const [];
    final settings = ref.watch(settingsProvider);
    final now = ref.watch(nowProvider);
    final projects = ref.watch(projectMapProvider);
    final groups = ref.watch(groupMapProvider);
    final avatarArgb = projectColorOf(task, projects, groups);
    final z = context.sizes;
    final colors = AppColors.of(context);

    final pinned = [
      for (final m in messages)
        if (m.deletedAt == null && m.isPinned) m,
    ]..sort((a, b) => (b.at ?? b.updatedAt).compareTo(a.at ?? a.updatedAt));

    final timeline = <_ChatItem>[];
    final pending = <_ChatItem>[];
    final seenLogTexts = <String>{};

    for (final m in messages) {
      if (m.deletedAt != null) continue;
      final at = messageTime(m, task, settings.reminderMinutes);
      if (at == null) continue;
      if (m.isChat) {
        timeline.add(
          _ChatItem(message: m, at: at, kind: _ChatItemKind.outgoingChat),
        );
      } else if (m.isLog) {
        seenLogTexts.add(m.body);
        timeline.add(
          _ChatItem(message: m, at: at, kind: _ChatItemKind.activityLog),
        );
      } else if (!at.isAfter(now)) {
        timeline.add(
          _ChatItem(message: m, at: at, kind: _ChatItemKind.incomingReminder),
        );
      } else {
        pending.add(
          _ChatItem(message: m, at: at, kind: _ChatItemKind.outgoingPending),
        );
      }
    }

    // Add ephemeral extra logs if not yet persisted to DB stream.
    final extraEntries = <(String text, DateTime at, IconData? icon)>[
      for (final entry in widget.extraLogLines)
        if (seenLogTexts.add(entry.$1)) entry,
    ]..sort((a, b) => a.$2.compareTo(b.$2));

    timeline.sort((a, b) => a.at.compareTo(b.at));
    pending.sort((a, b) => a.at.compareTo(b.at));

    // Prune stale keys.
    final liveIds = {for (final item in timeline) item.message.id};
    _messageKeys.removeWhere((k, _) => !liveIds.contains(k));

    final children = <Widget>[];
    if (timeline.isEmpty && extraEntries.isEmpty) {
      children.add(_DayLabel(now, now: now));
      children.add(
        _IncomingBubble(
          task: task,
          text: 'Chưa có tin nhắn nào. Hãy ghi chú nhanh bên dưới!',
          at: now,
          avatarArgb: avatarArgb,
          muted: true,
        ),
      );
    } else {
      DateTime? currentDay;
      for (var i = 0; i < timeline.length; i++) {
        final item = timeline[i];
        final day = dateOnly(item.at);
        if (currentDay == null || !isSameDay(currentDay, day)) {
          currentDay = day;
          children.add(_DayLabel(day, now: now));
        }
        final prev = i > 0 ? timeline[i - 1] : null;
        final next = i + 1 < timeline.length ? timeline[i + 1] : null;
        final groupedTop =
            prev != null &&
            prev.kind == item.kind &&
            item.kind != _ChatItemKind.activityLog &&
            isSameDay(prev.at, item.at) &&
            item.at.difference(prev.at).inMinutes.abs() <= 10;
        final groupedBottom =
            next != null &&
            next.kind == item.kind &&
            item.kind != _ChatItemKind.activityLog &&
            isSameDay(next.at, item.at) &&
            next.at.difference(item.at).inMinutes.abs() <= 10;
        final highlighted = _highlightedId == item.message.id;

        switch (item.kind) {
          case _ChatItemKind.incomingReminder:
            children.add(
              _BubbleEntrance(
                key: ValueKey('msg-${item.message.id}'),
                child: _SwipeMessageTile(
                  message: item.message,
                  task: task,
                  afterChange: widget.afterChange,
                  child: Container(
                    key: _keyFor(item.message.id),
                    child: _IncomingBubble(
                      task: task,
                      message: item.message,
                      text: item.message.body,
                      at: item.at,
                      avatarArgb: avatarArgb,
                      groupedTop: groupedTop,
                      groupedBottom: groupedBottom,
                      highlighted: highlighted,
                      afterChange: widget.afterChange,
                    ),
                  ),
                ),
              ),
            );
          case _ChatItemKind.outgoingChat:
            children.add(
              _BubbleEntrance(
                key: ValueKey('msg-${item.message.id}'),
                child: _SwipeMessageTile(
                  message: item.message,
                  task: task,
                  afterChange: widget.afterChange,
                  child: Container(
                    key: _keyFor(item.message.id),
                    child: _OutgoingChatBubble(
                      task: task,
                      message: item.message,
                      at: item.at,
                      groupedTop: groupedTop,
                      groupedBottom: groupedBottom,
                      highlighted: highlighted,
                      afterChange: widget.afterChange,
                    ),
                  ),
                ),
              ),
            );
          case _ChatItemKind.activityLog:
            children.add(
              _BubbleEntrance(
                key: ValueKey('log-${item.message.id}'),
                child: _ActivityLogPill(text: item.message.body, at: item.at),
              ),
            );
          case _ChatItemKind.outgoingPending:
            break;
        }
      }

      for (final (text, at, icon) in extraEntries) {
        final day = dateOnly(at);
        if (currentDay == null || !isSameDay(currentDay, day)) {
          currentDay = day;
          children.add(_DayLabel(day, now: now));
        }
        children.add(_ActivityLogPill(text: text, at: at, icon: icon));
      }
    }

    if (pending.isNotEmpty) {
      children.add(
        _PendingSection(
          task: task,
          items: pending,
          expanded: _pendingExpanded,
          onToggle: () => setState(() => _pendingExpanded = !_pendingExpanded),
          afterChange: widget.afterChange,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (pinned.isNotEmpty)
          _PinnedBanner(
            pinned: pinned,
            onTap: () => pinned.length > 1
                ? _openPinnedSheet(pinned)
                : _jumpToMessage(pinned.first.id),
            onUnpin: () async {
              final repo = ref.read(repositoryProvider);
              final target = pinned.first;
              await withUndo(
                context,
                ref,
                'Đã bỏ ghim tin nhắn',
                () => repo.togglePinMessage(target.id, false),
              );
              await widget.afterChange?.call();
            },
          ),
        Expanded(
          child: Stack(
            children: [
              ListView(
                controller: _scrollController,
                reverse: true,
                padding: EdgeInsets.fromLTRB(
                  z.space(3),
                  z.space(3),
                  z.space(3),
                  z.space(2),
                ),
                children: children.reversed.toList(),
              ),
              if (_showScrollDown)
                Positioned(
                  right: z.space(3),
                  bottom: z.space(2.5),
                  child: Material(
                    color: colors.surface,
                    elevation: 3,
                    shape: CircleBorder(
                      side: BorderSide(color: colors.line),
                    ),
                    child: IconButton(
                      tooltip: 'Xuống cuối đoạn chat',
                      icon: Icon(
                        Icons.keyboard_arrow_down,
                        color: colors.primaryText,
                      ),
                      onPressed: _scrollToBottom,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Subtle entrance fade + upward slide for newly added chat items.
class _BubbleEntrance extends StatelessWidget {
  const _BubbleEntrance({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 220),
    curve: Curves.easeOutCubic,
    child: child,
    builder: (context, t, c) => Opacity(
      opacity: t,
      child: Transform.translate(
        offset: Offset(0, (1 - t) * 10),
        child: c,
      ),
    ),
  );
}

/// Swipe-to-act wrapper (right: Tách thành Task mới, left: Hẹn nhắc lại).
class _SwipeMessageTile extends ConsumerStatefulWidget {
  const _SwipeMessageTile({
    required this.message,
    required this.task,
    required this.child,
    this.afterChange,
  });

  final TaskMessage message;
  final Task task;
  final Widget child;
  final Future<void> Function()? afterChange;

  @override
  ConsumerState<_SwipeMessageTile> createState() => _SwipeMessageTileState();
}

class _SwipeMessageTileState extends ConsumerState<_SwipeMessageTile> {
  static const _threshold = 64.0;
  double _dx = 0;
  bool _crossed = false;

  Future<void> _triggerAction() async {
    final dx = _dx;
    setState(() {
      _dx = 0;
      _crossed = false;
    });
    if (dx >= _threshold) {
      final repo = ref.read(repositoryProvider);
      await repo.createTask(
        title: widget.message.body,
        deadlineDate: widget.task.deadlineDate,
        deadlineTime: widget.task.deadlineTime,
        projectId: widget.task.projectId,
        groupId: widget.task.groupId,
      );
      await repo.addLogMessage(
        widget.task.id,
        'Đã tách thành Task: ${widget.message.body}',
      );
      await widget.afterChange?.call();
      if (mounted) {
        showMessage(context, 'Đã tạo Task mới từ tin nhắn');
      }
    } else if (dx <= -_threshold) {
      if (!mounted) return;
      await editMessage(
        context,
        ref,
        widget.task,
        initialBody: widget.message.body,
      );
      await widget.afterChange?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final progress = (_dx.abs() / _threshold).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: (details) {
        final next = (_dx + details.delta.dx).clamp(-84.0, 84.0);
        final nowCrossed = next.abs() >= _threshold;
        if (nowCrossed && !_crossed) {
          unawaited(HapticFeedback.lightImpact());
        }
        setState(() {
          _dx = next;
          _crossed = nowCrossed;
        });
      },
      onHorizontalDragEnd: (_) => unawaited(_triggerAction()),
      onHorizontalDragCancel: () => setState(() {
        _dx = 0;
        _crossed = false;
      }),
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (_dx > 6)
            Positioned(
              left: z.space(1),
              child: Opacity(
                opacity: progress,
                child: Icon(
                  Icons.add_task,
                  size: z.iconMd,
                  color: _crossed ? colors.primary : colors.inkMuted,
                ),
              ),
            ),
          if (_dx < -6)
            Positioned(
              right: z.space(1),
              child: Opacity(
                opacity: progress,
                child: Icon(
                  Icons.schedule_send_outlined,
                  size: z.iconMd,
                  color: _crossed ? colors.primary : colors.inkMuted,
                ),
              ),
            ),
          AnimatedContainer(
            duration: _dx == 0
                ? const Duration(milliseconds: 180)
                : Duration.zero,
            curve: Curves.easeOutCubic,
            transform: Matrix4.translationValues(_dx, 0, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

/// Renders [text] with directly tappable URL links.
class _LinkifiedText extends StatefulWidget {
  const _LinkifiedText({
    required this.text,
    required this.style,
    required this.linkColor,
  });

  final String text;
  final TextStyle style;
  final Color linkColor;

  @override
  State<_LinkifiedText> createState() => _LinkifiedTextState();
}

class _LinkifiedTextState extends State<_LinkifiedText> {
  final _recognizers = <TapGestureRecognizer>[];

  @override
  void dispose() {
    _clearRecognizers();
    super.dispose();
  }

  void _clearRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  Widget build(BuildContext context) {
    _clearRecognizers();
    final matches = _chatUrlRegex.allMatches(widget.text).toList();
    if (matches.isEmpty) {
      return Text(widget.text, style: widget.style);
    }
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in matches) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: widget.text.substring(cursor, match.start)));
      }
      final raw = match.group(0)!;
      final clean = _trimTrailingPunctuation(raw);
      final trailing = raw.substring(clean.length);
      final recognizer = TapGestureRecognizer()
        ..onTap = () {
          final uri = Uri.tryParse(clean);
          if (uri != null) {
            unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
          }
        };
      _recognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: clean,
          recognizer: recognizer,
          style: widget.style.copyWith(
            color: widget.linkColor,
            decoration: TextDecoration.underline,
            decorationColor: widget.linkColor,
          ),
        ),
      );
      if (trailing.isNotEmpty) {
        spans.add(TextSpan(text: trailing));
      }
      cursor = match.end;
    }
    if (cursor < widget.text.length) {
      spans.add(TextSpan(text: widget.text.substring(cursor)));
    }
    return Text.rich(TextSpan(style: widget.style, children: spans));
  }
}

class _PinnedBanner extends StatelessWidget {
  const _PinnedBanner({
    required this.pinned,
    required this.onTap,
    required this.onUnpin,
  });

  final List<TaskMessage> pinned;
  final VoidCallback onTap;
  final VoidCallback onUnpin;

  @override
  Widget build(BuildContext context) {
    final z = context.sizes;
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final first = pinned.first;
    final count = pinned.length;
    return Material(
      color: colors.primarySoft,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: colors.line),
              left: BorderSide(color: colors.primary, width: z.space(0.75)),
            ),
          ),
          padding: EdgeInsets.fromLTRB(
            z.space(3),
            z.space(1),
            z.space(0.5),
            z.space(1),
          ),
          child: Row(
            children: [
              Icon(
                Icons.push_pin,
                size: z.iconSm,
                color: colors.primaryText,
              ),
              SizedBox(width: z.space(2)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      count > 1
                          ? 'Tin nhắn đã ghim ($count)'
                          : 'Tin nhắn đã ghim',
                      style: text.labelSmall?.copyWith(
                        color: colors.primaryText,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      first.body,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(color: colors.ink),
                    ),
                  ],
                ),
              ),
              if (count > 1)
                Icon(
                  Icons.unfold_more,
                  size: z.iconSm,
                  color: colors.primaryText,
                ),
              IconButton(
                tooltip: 'Bỏ ghim',
                iconSize: z.iconSm,
                color: colors.primaryText,
                icon: const Icon(Icons.close),
                onPressed: onUnpin,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DayLabel extends StatelessWidget {
  const _DayLabel(this.day, {required this.now});

  final DateTime day;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final label = isSameDay(day, now)
        ? 'Hôm nay'
        : isSameDay(day, addDays(dateOnly(now), -1))
        ? 'Hôm qua'
        : formatLongDay(day);
    return Padding(
      padding: EdgeInsets.only(
        top: context.space(1.5),
        bottom: context.space(2.5),
      ),
      child: Center(
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: context.space(3),
            vertical: context.space(0.75),
          ),
          decoration: BoxDecoration(
            color: AppColors.of(context).surfaceMuted,
            borderRadius: BorderRadius.circular(context.sizes.radiusXl),
          ),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: AppColors.of(context).inkMuted,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _IncomingBubble extends ConsumerWidget {
  const _IncomingBubble({
    required this.task,
    required this.text,
    required this.at,
    this.message,
    this.avatarArgb,
    this.groupedTop = false,
    this.groupedBottom = false,
    this.highlighted = false,
    this.muted = false,
    this.afterChange,
  });

  final Task task;
  final TaskMessage? message;
  final String text;
  final DateTime at;
  final int? avatarArgb;
  final bool groupedTop;
  final bool groupedBottom;
  final bool highlighted;
  final bool muted;
  final Future<void> Function()? afterChange;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final r = Radius.circular(z.radiusLg * 1.2);
    final sm = Radius.circular(z.radiusSm);
    final borderRadius = BorderRadius.only(
      topLeft: groupedTop ? sm : r,
      topRight: r,
      bottomLeft: groupedBottom ? sm : r,
      bottomRight: r,
    );
    final fg = muted ? colors.inkMuted : colors.ink;
    final avatarColor = avatarArgb == null ? colors.primary : Color(avatarArgb!);

    return Padding(
      padding: EdgeInsets.only(
        bottom: groupedBottom ? z.space(0.75) : z.space(2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!groupedBottom)
            Container(
              width: z.iconLg * 1.1,
              height: z.iconLg * 1.1,
              decoration: BoxDecoration(
                color: avatarColor,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.notifications_active_outlined,
                size: z.iconSm * 0.9,
                color: Colors.white,
              ),
            )
          else
            SizedBox(width: z.iconLg * 1.1),
          SizedBox(width: z.space(1.75)),
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: z.chatLineMaxWidth),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 280),
                decoration: BoxDecoration(
                  borderRadius: borderRadius,
                  color: highlighted ? colors.accentSoft : colors.surface,
                  border: Border.all(
                    color: highlighted ? colors.accent : colors.line,
                    width: highlighted ? 1.5 : z.hairline,
                  ),
                ),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: borderRadius,
                  child: InkWell(
                    borderRadius: borderRadius,
                    onTap: message == null
                        ? null
                        : () => _showMessageActions(
                            context,
                            ref,
                            task,
                            message!,
                            afterChange: afterChange,
                          ),
                    onLongPress: message == null
                        ? null
                        : () => _showMessageActions(
                            context,
                            ref,
                            task,
                            message!,
                            afterChange: afterChange,
                          ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: z.space(3),
                        vertical: z.space(2),
                      ),
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.end,
                        spacing: z.space(2),
                        runSpacing: z.space(0.5),
                        children: [
                          _LinkifiedText(
                            text: text,
                            linkColor: colors.primaryText,
                            style:
                                (Theme.of(context).textTheme.bodyMedium ??
                                        const TextStyle())
                                    .copyWith(
                                      color: fg,
                                      fontStyle: muted
                                          ? FontStyle.italic
                                          : null,
                                    ),
                          ),
                          if (!groupedBottom && !muted)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.alarm,
                                  size: z.iconXs * 0.9,
                                  color: colors.inkMuted,
                                ),
                                SizedBox(width: z.space(0.75)),
                                Text(
                                  formatTime(at),
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(color: colors.inkMuted),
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
        ],
      ),
    );
  }
}

class _OutgoingChatBubble extends ConsumerWidget {
  const _OutgoingChatBubble({
    required this.task,
    required this.message,
    required this.at,
    this.groupedTop = false,
    this.groupedBottom = false,
    this.highlighted = false,
    this.afterChange,
  });

  final Task task;
  final TaskMessage message;
  final DateTime at;
  final bool groupedTop;
  final bool groupedBottom;
  final bool highlighted;
  final Future<void> Function()? afterChange;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final r = Radius.circular(z.radiusLg * 1.2);
    final sm = Radius.circular(z.radiusSm);
    final borderRadius = BorderRadius.only(
      topLeft: r,
      bottomLeft: r,
      topRight: groupedTop ? sm : r,
      bottomRight: groupedBottom ? sm : r,
    );
    final showMeta = !groupedBottom || message.isPinned;

    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: z.chatLineMaxWidth),
        child: Padding(
          padding: EdgeInsets.only(
            bottom: groupedBottom ? z.space(0.75) : z.space(2),
          ),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 280),
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              color: colors.primary,
              border: highlighted
                  ? Border.all(color: colors.accent, width: 2.5)
                  : null,
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: borderRadius,
              child: InkWell(
                borderRadius: borderRadius,
                onTap: () => _showMessageActions(
                  context,
                  ref,
                  task,
                  message,
                  afterChange: afterChange,
                ),
                onLongPress: () => _showMessageActions(
                  context,
                  ref,
                  task,
                  message,
                  afterChange: afterChange,
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: z.space(3),
                    vertical: z.space(2),
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    spacing: z.space(2),
                    runSpacing: z.space(0.5),
                    children: [
                      _LinkifiedText(
                        text: message.body,
                        linkColor: colors.onPrimary,
                        style:
                            (Theme.of(context).textTheme.bodyMedium ??
                                    const TextStyle())
                                .copyWith(color: colors.onPrimary),
                      ),
                      if (showMeta)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (message.isPinned) ...[
                              Icon(
                                Icons.push_pin,
                                size: z.iconXs * 0.9,
                                color: colors.onPrimary,
                              ),
                              SizedBox(width: z.space(0.75)),
                            ],
                            Text(
                              formatTime(at),
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(color: colors.onPrimary),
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
    );
  }
}

/// Collapsible section clearly separating future scheduled messages from the
/// chronological chat & activity log history.
class _PendingSection extends StatelessWidget {
  const _PendingSection({
    required this.task,
    required this.items,
    required this.expanded,
    required this.onToggle,
    this.afterChange,
  });

  final Task task;
  final List<_ChatItem> items;
  final bool expanded;
  final VoidCallback onToggle;
  final Future<void> Function()? afterChange;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    return Padding(
      padding: EdgeInsets.only(top: z.space(1.5), bottom: z.space(1)),
      child: Container(
        decoration: BoxDecoration(
          color: colors.surfaceMuted,
          borderRadius: BorderRadius.circular(z.radiusLg),
          border: Border.all(color: colors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(z.radiusLg),
                onTap: onToggle,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: z.hit),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: z.space(3)),
                    child: Row(
                      children: [
                        Icon(
                          Icons.schedule_send_outlined,
                          size: z.iconSm,
                          color: colors.primaryText,
                        ),
                        SizedBox(width: z.space(1.5)),
                        Expanded(
                          child: Text(
                            'Sắp gửi (${items.length})',
                            style: Theme.of(context).textTheme.labelLarge
                                ?.copyWith(
                                  color: colors.primaryText,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                        Icon(
                          expanded
                              ? Icons.keyboard_arrow_up
                              : Icons.keyboard_arrow_down,
                          color: colors.primaryText,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            AnimatedCrossFade(
              duration: const Duration(milliseconds: 200),
              crossFadeState: expanded
                  ? CrossFadeState.showFirst
                  : CrossFadeState.showSecond,
              firstChild: Padding(
                padding: EdgeInsets.fromLTRB(
                  z.space(2),
                  0,
                  z.space(2),
                  z.space(1.5),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final item in items)
                      _PendingScheduledBubble(
                        task: task,
                        message: item.message,
                        at: item.at,
                        afterChange: afterChange,
                      ),
                  ],
                ),
              ),
              secondChild: const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

class _PendingScheduledBubble extends ConsumerWidget {
  const _PendingScheduledBubble({
    required this.task,
    required this.message,
    required this.at,
    this.afterChange,
  });

  final Task task;
  final TaskMessage message;
  final DateTime at;
  final Future<void> Function()? afterChange;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final r = Radius.circular(z.radiusMd * 1.25);
    return Padding(
      padding: EdgeInsets.only(bottom: z.space(1.5)),
      child: Material(
        color: colors.primarySoft,
        borderRadius: BorderRadius.all(r),
        child: InkWell(
          borderRadius: BorderRadius.all(r),
          onTap: () => _showMessageActions(
            context,
            ref,
            task,
            message,
            afterChange: afterChange,
          ),
          onLongPress: () => _showMessageActions(
            context,
            ref,
            task,
            message,
            afterChange: afterChange,
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: z.space(3),
              vertical: z.space(2),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message.body,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: colors.ink),
                ),
                SizedBox(height: z.space(0.75)),
                Row(
                  children: [
                    Icon(
                      Icons.schedule,
                      size: z.iconXs * 0.95,
                      color: colors.primaryText,
                    ),
                    SizedBox(width: z.space(1)),
                    Expanded(
                      child: Text(
                        'Sẽ gửi ${formatDeadline(dateKey(at), timeKey(at.hour, at.minute), withYear: false)}',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colors.primaryText,
                          fontWeight: FontWeight.w600,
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
    );
  }
}

class _ActivityLogPill extends StatelessWidget {
  const _ActivityLogPill({
    required this.text,
    required this.at,
    this.icon,
  });

  final String text;
  final DateTime at;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    return Padding(
      padding: EdgeInsets.only(bottom: z.space(2)),
      child: Center(
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: z.space(2.5),
            vertical: z.space(1),
          ),
          decoration: BoxDecoration(
            color: colors.surfaceMuted,
            borderRadius: BorderRadius.circular(z.radiusXl),
            border: Border.all(color: colors.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon ?? Icons.history,
                size: z.iconXs,
                color: colors.inkMuted,
              ),
              SizedBox(width: z.space(1.25)),
              Flexible(
                child: Text(
                  '$text · ${formatTime(at)}',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: colors.inkMuted,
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

/// Messenger-style quick action bar + Tick and Task context actions when
/// tapping or long-pressing a bubble.
Future<void> _showMessageActions(
  BuildContext context,
  WidgetRef ref,
  Task task,
  TaskMessage message, {
  Future<void> Function()? afterChange,
}) => showAdaptiveSheet<void>(
  context,
  (sheetContext) {
    final repo = ref.read(repositoryProvider);
    final colors = AppColors.of(sheetContext);
    final z = sheetContext.sizes;
    final url = extractFirstUrl(message.body);
    return SafeArea(
      child: SingleChildScrollView(
        padding: sheetPadding(sheetContext),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitle(
              message.isChat ? 'Tùy chọn ghi chú chat' : 'Tùy chọn tin nhắn hẹn',
              subtitle: message.body,
            ),
            // Compact circular quick-action row (copy, pin, edit, delete).
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _QuickSheetAction(
                  icon: Icons.copy_outlined,
                  label: 'Sao chép',
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    await Clipboard.setData(ClipboardData(text: message.body));
                    if (context.mounted) {
                      showMessage(context, 'Đã sao chép');
                    }
                  },
                ),
                if (message.isChat)
                  _QuickSheetAction(
                    icon: message.isPinned
                        ? Icons.push_pin_outlined
                        : Icons.push_pin,
                    label: message.isPinned ? 'Bỏ ghim' : 'Ghim',
                    onTap: () async {
                      Navigator.pop(sheetContext);
                      await withUndo(
                        context,
                        ref,
                        message.isPinned
                            ? 'Đã bỏ ghim tin nhắn'
                            : 'Đã ghim tin nhắn',
                        () => repo.togglePinMessage(
                          message.id,
                          !message.isPinned,
                        ),
                      );
                      await afterChange?.call();
                    },
                  ),
                if (message.isChat)
                  _QuickSheetAction(
                    icon: Icons.edit_outlined,
                    label: 'Sửa',
                    onTap: () async {
                      Navigator.pop(sheetContext);
                      await _editChatBodyDialog(
                        context,
                        ref,
                        message,
                        afterChange: afterChange,
                      );
                    },
                  ),
                _QuickSheetAction(
                  icon: Icons.delete_outline,
                  label: 'Xóa',
                  color: colors.overdue,
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    await withUndo(
                      context,
                      ref,
                      'Đã xóa tin nhắn',
                      () => repo.deleteMessage(message.id),
                    );
                    await afterChange?.call();
                  },
                ),
              ],
            ),
            SizedBox(height: z.space(2)),
            const Divider(),
            if (url != null) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.open_in_new),
                title: const Text('Mở đường dẫn'),
                subtitle: Text(
                  url,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await launchUrl(
                    Uri.parse(url),
                    mode: LaunchMode.externalApplication,
                  );
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.add_link),
                title: const Text('Lưu vào Link của Task'),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await addLinkWithTitle(
                    repo,
                    task.id,
                    url,
                    fetch: ref.read(linkTitleFetcherProvider),
                  );
                  await repo.addLogMessage(task.id, 'Đã lưu link vào Task');
                  await afterChange?.call();
                  if (context.mounted) {
                    showMessage(context, 'Đã lưu vào Link của Task');
                  }
                },
              ),
            ],
            if (message.isScheduledKind)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.send_rounded),
                title: const Text('Chuyển vào đoạn chat ngay'),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await repo.sendScheduledMessageNow(
                    message.id,
                    at: ref.read(clockProvider)(),
                  );
                  await afterChange?.call();
                },
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule_send_outlined),
              title: Text(
                message.isChat ? 'Hẹn nhắc lại nội dung này…' : 'Sửa giờ hẹn…',
              ),
              onTap: () async {
                Navigator.pop(sheetContext);
                if (message.isChat) {
                  await editMessage(
                    context,
                    ref,
                    task,
                    initialBody: message.body,
                  );
                } else {
                  await editMessage(context, ref, task, message: message);
                }
                await afterChange?.call();
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.add_task),
              title: const Text('Tách thành Task mới'),
              onTap: () async {
                Navigator.pop(sheetContext);
                await repo.createTask(
                  title: message.body,
                  deadlineDate: task.deadlineDate,
                  deadlineTime: task.deadlineTime,
                  projectId: task.projectId,
                  groupId: task.groupId,
                );
                await repo.addLogMessage(
                  task.id,
                  'Đã tách thành Task: ${message.body}',
                );
                await afterChange?.call();
                if (context.mounted) {
                  showMessage(context, 'Đã tạo Task mới từ tin nhắn');
                }
              },
            ),
          ],
        ),
      ),
    );
  },
  maxWidthUnits: 120,
);

class _QuickSheetAction extends StatelessWidget {
  const _QuickSheetAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    final fg = color ?? colors.ink;
    return InkWell(
      borderRadius: BorderRadius.circular(z.radiusLg),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: z.hit * 1.3, minHeight: z.hit),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: z.space(2),
            vertical: z.space(1.5),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: z.touch * 0.9,
                height: z.touch * 0.9,
                decoration: BoxDecoration(
                  color: color == null
                      ? colors.surfaceMuted
                      : colors.overdueSoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: z.iconMd, color: fg),
              ),
              SizedBox(height: z.space(1)),
              Text(
                label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _editChatBodyDialog(
  BuildContext context,
  WidgetRef ref,
  TaskMessage message, {
  Future<void> Function()? afterChange,
}) async {
  final saved = await showDialog<String>(
    context: context,
    builder: (_) => _EditChatBodyDialog(initialText: message.body),
  );
  if (saved != null && saved.isNotEmpty) {
    await ref.read(repositoryProvider).updateMessage(
      message.id,
      body: saved,
      mode: MessageMode.chat,
      offsetMinutes: message.offsetMinutes,
      at: message.at == null ? null : fromMs(message.at!),
    );
    await afterChange?.call();
  }
}

class _EditChatBodyDialog extends StatefulWidget {
  const _EditChatBodyDialog({required this.initialText});

  final String initialText;

  @override
  State<_EditChatBodyDialog> createState() => _EditChatBodyDialogState();
}

class _EditChatBodyDialogState extends State<_EditChatBodyDialog> {
  late final _controller = TextEditingController(text: widget.initialText);

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canSave = _controller.text.trim().isNotEmpty;
    return AlertDialog(
      title: const Text('Sửa ghi chú chat'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        minLines: 1,
        maxLines: 5,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(hintText: 'Nội dung ghi chú'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: canSave
              ? () => Navigator.pop(context, _controller.text.trim())
              : null,
          child: const Text('Lưu'),
        ),
      ],
    );
  }
}

/// Ultra-compact Messenger-style composer at the bottom of a Task's chat view
/// or floating bubble.
class TaskChatComposer extends ConsumerStatefulWidget {
  const TaskChatComposer({
    super.key,
    required this.task,
    this.initialSendAs = BubbleSendAs.chat,
    this.afterChange,
    this.onTaskCreated,
    this.onAttachImage,
    this.onAttachLink,
  });

  final Task task;
  final BubbleSendAs initialSendAs;
  final Future<void> Function()? afterChange;
  final ValueChanged<String>? onTaskCreated;
  final Future<void> Function()? onAttachImage;
  final Future<void> Function()? onAttachLink;

  @override
  ConsumerState<TaskChatComposer> createState() => _TaskChatComposerState();
}

class _TaskChatComposerState extends ConsumerState<TaskChatComposer> {
  final _text = TextEditingController();
  late final FocusNode _focusNode = FocusNode(onKeyEvent: _handleKeyEvent);
  late BubbleSendAs _sendAs = widget.initialSendAs;

  /// Tomorrow until the user picks a day with the chip.
  String? _date;
  String? _time;
  bool _manual = false;
  bool _pinChat = false;
  String? _error;

  bool get _isDesktop =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS);

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (!_isDesktop || event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    final isEnter =
        event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (isEnter && !HardwareKeyboard.instance.isShiftPressed) {
      unawaited(_send());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void initState() {
    super.initState();
    _date = dateKey(addDays(dateOnly(ref.read(clockProvider)()), 1));
    _text.addListener(() => setState(() => _error = null));
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _text.dispose();
    super.dispose();
  }

  BubbleDraft _draft([BubbleSendAs? overrideMode]) => resolveBubbleDraft(
    input: _text.text,
    sendAs: overrideMode ?? _sendAs,
    date: _date,
    time: _time,
    manual: _manual,
    now: ref.read(clockProvider)(),
    defaultMinutes: ref.read(settingsProvider).reminderMinutes,
    projects: {
      for (final p in ref.read(projectsProvider).value ?? const <Project>[])
        p.id: p.name,
    },
    groups: {
      for (final g
          in ref.read(groupsProvider).value ?? const <ProjectGroup>[])
        g.id: (projectId: g.projectId, name: g.name),
    },
  );

  Future<void> _pickDay() async {
    final mode = _sendAs == BubbleSendAs.chat
        ? BubbleSendAs.message
        : _sendAs;
    final d = _draft(mode);
    final choice = await showAdaptiveSheet<DeadlineChoice>(
      context,
      (_) => DeadlineSheet(
        subtitle: mode == BubbleSendAs.message
            ? 'Ngày gửi tin nhắn'
            : 'Deadline của Task mới',
        date: d.date,
        time: d.time,
      ),
    );
    if (choice == null) return;
    setState(() {
      if (_sendAs == BubbleSendAs.chat) {
        _sendAs = BubbleSendAs.message;
      }
      _date = choice.date;
      _time = choice.time;
      _manual = true;
      _error = null;
    });
  }

  Future<void> _openPlusMenu() async {
    await showAdaptiveSheet<void>(
      context,
      (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: sheetPadding(sheetContext),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetTitle('Thao tác & Đính kèm'),
              if (_sendAs == BubbleSendAs.chat)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    _pinChat ? Icons.push_pin : Icons.push_pin_outlined,
                  ),
                  title: Text(
                    _pinChat
                        ? 'Bỏ ghim tự động khi gửi'
                        : 'Ghim ghi chú này khi gửi',
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    setState(() => _pinChat = !_pinChat);
                  },
                ),
              if (widget.onAttachImage != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.image_outlined),
                  title: const Text('Đính kèm ảnh vào Task'),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    await widget.onAttachImage!();
                    await widget.afterChange?.call();
                  },
                ),
              if (widget.onAttachLink != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.add_link),
                  title: const Text('Thêm Link vào Task'),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    await widget.onAttachLink!();
                    await widget.afterChange?.call();
                  },
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.schedule_send_outlined),
                title: const Text('Hẹn tin nhắn theo Deadline…'),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await editMessage(
                    context,
                    ref,
                    widget.task,
                    initialBody: _text.text.trim().isEmpty
                        ? null
                        : _text.text.trim(),
                  );
                  await widget.afterChange?.call();
                },
              ),
            ],
          ),
        ),
      ),
      maxWidthUnits: 120,
    );
  }

  Future<void> _send([BubbleSendAs? modeOverride]) async {
    final activeMode = modeOverride ?? _sendAs;
    final d = _draft(activeMode);
    if (d.error != null) {
      setState(() => _error = d.error);
      return;
    }
    final repo = ref.read(repositoryProvider);
    final now = ref.read(clockProvider)();
    if (activeMode == BubbleSendAs.chat) {
      await repo.addChatMessage(
        widget.task.id,
        d.text,
        pinned: _pinChat,
        at: now,
      );
      _pinChat = false;
    } else if (activeMode == BubbleSendAs.message) {
      final day = parseDateKey(d.date!);
      final (h, m) = parseTimeKey(d.time!);
      await repo.addMessage(
        widget.task.id,
        body: d.text,
        mode: MessageMode.at,
        at: DateTime(day.year, day.month, day.day, h, m),
      );
    } else {
      final logLine =
          'Đã tạo Task: ${d.text} · '
          '${formatDeadline(d.date, d.time, withYear: false)}';
      widget.onTaskCreated?.call(logLine);
      await repo.createTask(
        title: d.text,
        deadlineDate: d.date,
        deadlineTime: d.time,
        projectId: d.projectId ?? widget.task.projectId,
        groupId: d.projectId != null ? d.groupId : widget.task.groupId,
      );
      await repo.addLogMessage(widget.task.id, logLine, at: now);
    }
    _text.clear();
    setState(() {
      _error = null;
      _manual = false;
    });
    await widget.afterChange?.call();
  }

  @override
  Widget build(BuildContext context) {
    final z = context.sizes;
    final colors = AppColors.of(context);
    final projects = ref.watch(projectMapProvider);
    final groups = ref.watch(groupMapProvider);
    final showScheduleChip = _sendAs != BubbleSendAs.chat;
    final schedDraft = showScheduleChip ? _draft() : null;
    final when = schedDraft?.date == null
        ? 'Không hạn'
        : formatDeadline(schedDraft!.date, schedDraft.time, withYear: false);
    final parsedProject = schedDraft?.projectId == null
        ? null
        : projects[schedDraft!.projectId]?.name;
    final parsedGroup = schedDraft?.groupId == null
        ? null
        : groups[schedDraft!.groupId]?.name;
    final showLivePreview =
        showScheduleChip &&
        _text.text.trim().isNotEmpty &&
        (schedDraft!.parsedAny ||
            parsedProject != null ||
            parsedGroup != null);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Slim mode switcher row (Chat · Hẹn tin · Task mới) with 48dp hit targets.
        Row(
          children: [
            _ComposerModePill(
              label: 'Chat',
              selected: _sendAs == BubbleSendAs.chat,
              onTap: () => setState(() {
                _sendAs = BubbleSendAs.chat;
                _error = null;
              }),
            ),
            SizedBox(width: z.space(1)),
            _ComposerModePill(
              label: 'Hẹn tin',
              selected: _sendAs == BubbleSendAs.message,
              onTap: () => setState(() {
                _sendAs = BubbleSendAs.message;
                _error = null;
              }),
            ),
            SizedBox(width: z.space(1)),
            _ComposerModePill(
              label: 'Task mới',
              selected: _sendAs == BubbleSendAs.task,
              onTap: () => setState(() {
                _sendAs = BubbleSendAs.task;
                _error = null;
              }),
            ),
          ],
        ),
        // Contextual chips: hidden in Chat mode unless pinning is active!
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topLeft,
          child: showScheduleChip
              ? Padding(
                  padding: EdgeInsets.only(bottom: z.space(1.25)),
                  child: Wrap(
                    spacing: z.space(1.5),
                    runSpacing: z.space(1),
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      InfoChip(
                        leading: Icon(Icons.event, size: z.iconXs),
                        label: when,
                        tooltip: _sendAs == BubbleSendAs.task
                            ? 'Chọn Deadline'
                            : 'Chọn ngày giờ gửi',
                        onTap: _pickDay,
                      ),
                      if (showLivePreview && parsedProject != null)
                        _MiniPreviewTag(
                          icon: Icons.folder_outlined,
                          label: parsedGroup != null
                              ? '$parsedProject › $parsedGroup'
                              : parsedProject,
                        ),
                      if (showLivePreview && schedDraft.text.isNotEmpty)
                        _MiniPreviewTag(
                          icon: Icons.auto_awesome,
                          label: schedDraft.text,
                        ),
                    ],
                  ),
                )
              : _pinChat
              ? Padding(
                  padding: EdgeInsets.only(bottom: z.space(1.25)),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: InfoChip(
                      leading: Icon(
                        Icons.push_pin,
                        size: z.iconXs,
                        color: colors.primaryText,
                      ),
                      label: 'Ghim khi gửi · ×',
                      background: colors.primarySoft,
                      foreground: colors.primaryText,
                      tooltip: 'Bỏ ghim khi gửi',
                      onTap: () => setState(() => _pinChat = false),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        if (_error != null)
          Padding(
            padding: EdgeInsets.only(
              left: z.space(12),
              bottom: z.space(0.75),
            ),
            child: Text(
              _error!,
              style: Theme.of(
                context,
              ).textTheme.labelSmall?.copyWith(color: colors.overdue),
            ),
          ),
        // Single rounded Messenger-style input row.
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            IconButton(
              tooltip: 'Thêm đính kèm',
              onPressed: _openPlusMenu,
              icon: Icon(
                Icons.add_circle_outline,
                color: colors.primaryText,
                size: z.iconLg,
              ),
            ),
            Expanded(
              child: TextField(
                controller: _text,
                focusNode: _focusNode,
                minLines: 1,
                maxLines: 4,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: colors.surfaceMuted,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: z.space(3.5),
                    vertical: z.space(2.5),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(z.radiusXl),
                    borderSide: BorderSide(color: colors.line),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(z.radiusXl),
                    borderSide: BorderSide(color: colors.line),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(z.radiusXl),
                    borderSide: BorderSide(color: colors.primary, width: 1.5),
                  ),
                  hintText: switch (_sendAs) {
                    BubbleSendAs.chat => 'Nhắn ghi chú nhanh…',
                    BubbleSendAs.message => 'Vd: mai 9h gọi lại…',
                    BubbleSendAs.task => 'Vd: Gửi báo giá t6…',
                  },
                ),
              ),
            ),
            SizedBox(width: z.space(1)),
            IconButton(
              tooltip: switch (_sendAs) {
                BubbleSendAs.chat => 'Gửi chat',
                BubbleSendAs.message => 'Hẹn gửi',
                BubbleSendAs.task => 'Tạo Task',
              },
              style: IconButton.styleFrom(
                backgroundColor: colors.primary,
                foregroundColor: colors.onPrimary,
              ),
              icon: Icon(
                switch (_sendAs) {
                  BubbleSendAs.chat => Icons.send_rounded,
                  BubbleSendAs.message => Icons.schedule_send,
                  BubbleSendAs.task => Icons.add_task,
                },
                size: z.iconMd,
              ),
              onPressed: _send,
            ),
          ],
        ),
      ],
    );
  }
}

class _ComposerModePill extends StatelessWidget {
  const _ComposerModePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(z.radiusXl),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: z.hit),
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: EdgeInsets.symmetric(
                  horizontal: z.space(2.5),
                  vertical: z.space(1.25),
                ),
                decoration: BoxDecoration(
                  color: selected ? colors.primarySoft : Colors.transparent,
                  borderRadius: BorderRadius.circular(z.radiusXl),
                ),
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: selected ? colors.primaryText : colors.inkMuted,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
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

class _MiniPreviewTag extends StatelessWidget {
  const _MiniPreviewTag({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final z = context.sizes;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: z.space(2),
        vertical: z.space(0.75),
      ),
      decoration: BoxDecoration(
        color: colors.primarySoft,
        borderRadius: BorderRadius.circular(z.radiusXl),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: z.iconXs, color: colors.primaryText),
          SizedBox(width: z.space(1)),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: colors.primaryText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
