/// Scheduled messages: notes to self sent around a Task's Deadline.
library;

import '../core/dates.dart';
import '../core/format.dart';
import '../data/db/database.dart';
import 'task_rules.dart';

/// The moment "Deadline" means for messages: the Deadline time, or for a
/// Task without a time, [defaultMinutes] after midnight on its day (the
/// same hour reminders use).
DateTime? messageAnchor(Task t, int defaultMinutes) {
  final day = t.deadlineDay;
  if (day == null) return null;
  if (t.deadlineTime == null) {
    return DateTime(
      day.year,
      day.month,
      day.day,
    ).add(Duration(minutes: defaultMinutes));
  }
  final (h, m) = parseTimeKey(t.deadlineTime!);
  return DateTime(day.year, day.month, day.day, h, m);
}

extension TaskMessageRules on TaskMessage {
  bool get isChat => mode == MessageMode.chat;
  bool get isLog => mode == MessageMode.log;
  bool get isScheduledKind =>
      mode == MessageMode.deadline || mode == MessageMode.at;
  bool get isPinned => mode == MessageMode.chat && offsetMinutes > 0;
}

/// When [m] goes out (or when a chat/log message was recorded), or null when
/// it cannot (Deadline-relative message on a Task without Deadline).
DateTime? messageTime(TaskMessage m, Task t, int defaultMinutes) =>
    switch (m.mode) {
      MessageMode.at => m.at == null ? null : fromMs(m.at!),
      MessageMode.deadline => messageAnchor(
        t,
        defaultMinutes,
      )?.add(Duration(minutes: m.offsetMinutes)),
      MessageMode.chat || MessageMode.log => fromMs(m.at ?? m.updatedAt),
    };

/// 90 → "1 giờ 30 phút", 1440 → "1 ngày".
String formatDuration(int minutes) {
  final m = minutes.abs();
  final days = m ~/ 1440, hours = m % 1440 ~/ 60, mins = m % 60;
  return [
    if (days > 0) '$days ngày',
    if (hours > 0) '$hours giờ',
    if (mins > 0) '$mins phút',
  ].join(' ');
}

/// "Trước Deadline 2 giờ", "Lúc Deadline", "Lúc 09:00 13/11/2026".
String describeTiming(TaskMessage m) => switch (m.mode) {
  MessageMode.at when m.at != null =>
    'Lúc ${formatTime(fromMs(m.at!))} ${formatDate(fromMs(m.at!))}',
  MessageMode.at => 'Chưa chọn giờ',
  MessageMode.deadline when m.offsetMinutes == 0 => 'Lúc Deadline',
  MessageMode.deadline when m.offsetMinutes < 0 =>
    'Trước Deadline ${formatDuration(m.offsetMinutes)}',
  MessageMode.deadline => 'Sau Deadline ${formatDuration(m.offsetMinutes)}',
  MessageMode.chat =>
    'Chat · ${formatTime(fromMs(m.at ?? m.updatedAt))} ${formatDate(fromMs(m.at ?? m.updatedAt))}',
  MessageMode.log => formatTime(fromMs(m.at ?? m.updatedAt)),
};

/// One-tap timings in the message editor.
const messagePresets = <(String, int)>[
  ('Trước 1 ngày', -1440),
  ('Trước 3 giờ', -180),
  ('Trước 1 giờ', -60),
  ('Trước 15 phút', -15),
  ('Lúc Deadline', 0),
  ('Sau 1 giờ', 60),
  ('Sau 1 ngày', 1440),
];

/// State of a message for display.
enum MessageState {
  /// Will be sent at the shown time.
  scheduled,

  /// The time has passed (or instant chat/log message).
  sent,

  /// Task closed: not sent.
  skipped,

  /// Deadline-relative message on a Task without Deadline.
  noDeadline,
}

MessageState messageState(
  TaskMessage m,
  Task t,
  DateTime now,
  int defaultMinutes,
) {
  if (m.isChat || m.isLog) return MessageState.sent;
  final at = messageTime(m, t, defaultMinutes);
  if (at == null) return MessageState.noDeadline;
  if (!at.isAfter(now)) return MessageState.sent;
  if (t.isClosed) return MessageState.skipped;
  return MessageState.scheduled;
}
