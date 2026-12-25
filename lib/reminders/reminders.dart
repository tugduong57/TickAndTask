import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'package:tick_bubble/tick_bubble.dart';

import '../app/sizes.dart';
import '../core/dates.dart';
import '../core/format.dart';
import '../data/db/database.dart';
import '../data/settings.dart';
import '../domain/messages.dart';
import '../domain/task_rules.dart';

enum ReminderKind {
  /// "Còn 1 ngày" / "Đến hạn".
  deadline,

  /// A scheduled message written on the Task.
  message,

  /// Bản tin sáng.
  digest,
}

/// One notification to schedule.
@immutable
class PlannedReminder {
  const PlannedReminder(
    this.id,
    this.taskId,
    this.at,
    this.title,
    this.body, {
    this.kind = ReminderKind.deadline,
    this.timed = false,
    this.taskTitle = '',
    this.detail = '',
    this.color,
  });

  final int id;

  /// Task to open; [digestPayload] for Bản tin sáng.
  final String taskId;
  final DateTime at;
  final String title;
  final String body;
  final ReminderKind kind;

  /// The Task has a time, so "Dời 1 giờ" makes sense.
  final bool timed;

  /// Messages only, for the chat bubble: the Task, its Deadline line, and
  /// optional Project/Group ARGB color.
  final String taskTitle;
  final String detail;
  final int? color;
}

const digestPayload = 'today';

/// Stable notification id from a string: FNV-1a, two slots per key.
int reminderId(String key, int slot) {
  var hash = 0x811c9dc5;
  for (final unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return (hash & 0x3fffffff) * 2 + slot;
}

/// Everything to schedule, earliest first:
/// - "Trước 1 ngày" and "Đúng hạn" for open Tasks with a Deadline; Tasks
///   without a time are reminded at the configured hour;
/// - each scheduled message of an open Task;
/// - Bản tin sáng for today and tomorrow, when there is something to say.
/// Closed and Không hạn Tasks are never reminded.
List<PlannedReminder> planReminders(
  List<Task> tasks,
  AppSettings settings,
  DateTime now, {
  Map<String, Project> projects = const {},
  Map<String, ProjectGroup> groups = const {},
  List<TaskMessage> messages = const [],
  Duration horizon = const Duration(days: 30),
  int limit = 200,
}) {
  final plan = <PlannedReminder>[];
  final end = now.add(horizon);
  bool inWindow(DateTime at) => at.isAfter(now) && at.isBefore(end);

  for (final t in tasks) {
    if (t.isClosed || t.deadlineDay == null || t.deletedAt != null) continue;
    final due = messageAnchor(t, settings.reminderMinutes)!;
    final project = projectLabelOf(t, projects, groups);
    String body(String when) => project == null ? when : '$when · $project';
    final timed = t.deadlineTime != null;
    if (settings.remindDayBefore) {
      final at = due.subtract(const Duration(days: 1));
      if (inWindow(at)) {
        plan.add(
          PlannedReminder(
            reminderId(t.id, 0),
            t.id,
            at,
            t.title,
            body('Còn 1 ngày'),
            timed: timed,
          ),
        );
      }
    }
    if (settings.remindOnTime && inWindow(due)) {
      plan.add(
        PlannedReminder(
          reminderId(t.id, 1),
          t.id,
          due,
          t.title,
          body(timed ? 'Đến hạn ${t.deadlineTime}' : 'Hạn hôm nay'),
          timed: timed,
        ),
      );
    }
  }

  final byId = {for (final t in tasks) t.id: t};
  for (final m in messages) {
    if (!m.isScheduledKind) continue;
    final t = byId[m.taskId];
    if (t == null || m.deletedAt != null || t.isClosed) continue;
    final at = messageTime(m, t, settings.reminderMinutes);
    if (at == null || !inWindow(at)) continue;
    plan.add(
      PlannedReminder(
        reminderId('msg:${m.id}', 0),
        t.id,
        at,
        m.body,
        '${t.title} · ${describeTiming(m)}',
        kind: ReminderKind.message,
        timed: t.deadlineTime != null,
        taskTitle: t.title,
        detail: [
          if (t.deadlineDate != null)
            'Deadline ${formatDeadline(t.deadlineDate, t.deadlineTime, withYear: false)}',
          ?projectLabelOf(t, projects, groups),
        ].join(' · '),
        color: projectColorOf(t, projects, groups),
      ),
    );
  }

  if (settings.digestEnabled) {
    for (var i = 0; i < 2; i++) {
      final day = addDays(dateOnly(now), i);
      final at = day.add(Duration(minutes: settings.digestMinutes));
      if (!inWindow(at)) continue;
      final key = dateKey(day);
      var dueToday = 0, overdue = 0;
      for (final t in tasks) {
        if (t.isClosed || t.deadlineDate == null || t.deletedAt != null) {
          continue;
        }
        final c = t.deadlineDate!.compareTo(key);
        if (c == 0) dueToday++;
        if (c < 0) overdue++;
      }
      if (dueToday == 0 && overdue == 0) continue;
      plan.add(
        PlannedReminder(
          // Fixed per day so tomorrow's replaces itself on every reschedule.
          reminderId('digest:$key', 0),
          digestPayload,
          at,
          'Hôm nay $dueToday việc'
              '${overdue > 0 ? ' · $overdue quá hạn' : ''}',
          'Mở Tick and Task để xem và tick',
          kind: ReminderKind.digest,
        ),
      );
    }
  }

  plan.sort((a, b) => a.at.compareTo(b.at));
  return plan.take(limit).toList();
}

const actionSuccess = 'success';
const actionTomorrow = 'tomorrow';
const actionHour = 'hour';

/// Called for Success / Dời buttons; set in main() and in background
/// isolates (see background.dart), which own the database.
typedef ActionHandler = Future<void> Function(String taskId, String actionId);

/// Notifications with Success and Mở buttons. Moving a Task is not a
/// notification button: it takes a few taps, in the app or the bubble menu
/// (Android only).
abstract final class Reminders {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static bool get supported => !kIsWeb && Platform.isAndroid;

  /// [onOpen] runs when a notification is tapped while the app is running;
  /// [onAction] when one of its buttons is pressed.
  static Future<void> init({
    void Function(String payload)? onOpen,
    required ActionHandler onAction,
    required DidReceiveBackgroundNotificationResponseCallback onBackground,
  }) async {
    if (!supported || _ready) return;
    await initTimeZone();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: (r) async {
        final payload = r.payload;
        if (payload == null) return;
        if (r.actionId == null || r.actionId!.isEmpty || r.actionId == 'open') {
          onOpen?.call(payload);
        } else {
          await onAction(payload, r.actionId!);
        }
      },
      onDidReceiveBackgroundNotificationResponse: onBackground,
    );
    _ready = true;
  }

  static Future<void> initTimeZone() async {
    tzdata.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } on Object {
      // Keep UTC if the zone is unknown; times are still absolute.
    }
  }

  /// For background isolates, which never show UI.
  static Future<void> initForBackground() async {
    if (!supported || _ready) return;
    await initTimeZone();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    _ready = true;
  }

  static Future<void> requestPermission() async {
    if (!supported) return;
    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
  }

  static NotificationDetails _details(PlannedReminder r) => switch (r.kind) {
    ReminderKind.digest => const NotificationDetails(
      android: AndroidNotificationDetails(
        'digest',
        'Bản tin sáng',
        channelDescription: 'Số việc hôm nay và quá hạn, mỗi sáng',
        importance: Importance.defaultImportance,
        category: AndroidNotificationCategory.reminder,
      ),
    ),
    ReminderKind.message => NotificationDetails(
      android: AndroidNotificationDetails(
        'messages',
        'Tin nhắn hẹn giờ',
        channelDescription: 'Tin nhắn bạn tự hẹn trong từng Task',
        importance: Importance.high,
        priority: Priority.high,
        category: AndroidNotificationCategory.message,
        styleInformation: BigTextStyleInformation(r.title),
        actions: const [
          AndroidNotificationAction(actionSuccess, 'Success'),
          AndroidNotificationAction('open', 'Mở', showsUserInterface: true),
        ],
      ),
    ),
    ReminderKind.deadline => NotificationDetails(
      android: AndroidNotificationDetails(
        'deadline',
        'Nhắc Deadline',
        channelDescription: 'Nhắc trước 1 ngày và đúng hạn',
        importance: Importance.high,
        priority: Priority.high,
        category: AndroidNotificationCategory.reminder,
        actions: [
          const AndroidNotificationAction(actionSuccess, 'Success'),
          const AndroidNotificationAction(
            'open',
            'Mở',
            showsUserInterface: true,
          ),
        ],
      ),
    ),
  };

  /// Whether scheduled messages go out as chat bubbles: the setting is on
  /// and Android allows the app to bubble (all, or picked conversations),
  /// or, on Xiaomi, the app draws its own (the conversation notification
  /// still goes out while the overlay permission is missing).
  static Future<bool> bubblesAvailable(AppSettings settings) async {
    if (!supported || !settings.bubbles) return false;
    try {
      final p = await TickBubble.preference();
      return switch (p) {
        BubblePreference.all ||
        BubblePreference.selected ||
        BubblePreference.overlay ||
        BubblePreference.needsOverlay => true,
        BubblePreference.none || BubblePreference.unsupported => false,
      };
    } on Object {
      return false;
    }
  }

  /// Replaces every scheduled reminder with [plan]. With [bubbles],
  /// messages are posted by the bubble alarms instead of this plugin.
  static Future<void> schedule(
    List<PlannedReminder> plan, {
    bool bubbles = false,
  }) async {
    if (!supported || !_ready) return;
    final (asBubbles, rest) = splitForBubbles(plan, bubbles: bubbles);
    try {
      await TickBubble.schedule([
        for (final r in asBubbles)
          BubbleMessage(
            id: r.id,
            at: r.at,
            taskId: r.taskId,
            text: r.title,
            taskTitle: r.taskTitle,
            detail: r.detail,
            height: const AppSizes(SizeParams()).bubbleHeight.round(),
            color: r.color,
          ),
      ]);
    } on Object catch (e) {
      debugPrint('Bubbles unavailable: $e');
      rest.addAll(asBubbles);
    }
    await _plugin.cancelAllPendingNotifications();
    for (final r in rest) {
      await _plugin.zonedSchedule(
        id: r.id,
        title: r.title,
        body: r.body,
        scheduledDate: tz.TZDateTime.from(r.at, tz.local),
        notificationDetails: _details(r),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: r.taskId,
      );
    }
  }
}

/// Splits [plan] into messages for bubbles and everything else.
(List<PlannedReminder>, List<PlannedReminder>) splitForBubbles(
  List<PlannedReminder> plan, {
  required bool bubbles,
}) {
  if (!bubbles) return (<PlannedReminder>[], [...plan]);
  return (
    [
      for (final r in plan)
        if (r.kind == ReminderKind.message) r,
    ],
    [
      for (final r in plan)
        if (r.kind != ReminderKind.message) r,
    ],
  );
}

/// New Deadline for a button: (date, time), or null when not applicable.
(String, String?)? movedDeadline(Task t, String actionId, DateTime now) {
  switch (actionId) {
    case actionTomorrow:
      return (dateKey(addDays(dateOnly(now), 1)), t.deadlineTime);
    case actionHour:
      // An hour after the later of now and the Deadline, so a reminder
      // tapped late still moves the Task into the future.
      final due = t.dueAt ?? now;
      final base = due.isAfter(now) ? due : now;
      final next = base.add(const Duration(hours: 1));
      return (dateKey(next), timeKey(next.hour, next.minute));
  }
  return null;
}
