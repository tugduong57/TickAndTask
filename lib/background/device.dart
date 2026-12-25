/// Work that happens outside the UI on Android: periodic sync, buttons on
/// notifications, ticks on the home screen widget.
///
/// Each entry point runs in its own isolate: it opens the signed-in
/// account's database, does its job, then reschedules notifications and
/// refreshes the widget so both match the data.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart' hide TaskStatus;

import '../data/accounts.dart';
import '../data/db/database.dart';
import '../data/repository.dart';
import '../data/settings.dart';
import '../reminders/reminders.dart';
import '../sync/google_auth.dart';
import '../sync/google_gateway.dart';
import '../sync/sync_engine.dart';
import '../sync/sync_errors.dart';
import '../sync/sync_log.dart';
import '../core/dates.dart';
import '../core/format.dart';
import '../domain/quick_parse.dart';
import '../domain/task_rules.dart';
import '../widget/calendar_widget.dart';
import '../widget/today_widget.dart';

const syncTaskName = 'tick_and_task.sync';
const immediateSyncTaskName = 'tick_and_task.sync_now';

abstract final class Device {
  static bool _workmanagerInitialized = false;

  static Future<void> _ensureWorkmanager() async {
    if (_workmanagerInitialized) return;
    await Workmanager().initialize(backgroundDispatcher);
    _workmanagerInitialized = true;
  }

  /// Opens the current account's database for the duration of [body].
  static Future<T> withDatabase<T>(
    Future<T> Function(AppDatabase db, AppSettings settings) body,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final db = AppDatabase.named(Accounts.dbName(Accounts.current(prefs)));
    try {
      return await body(db, AppSettings.load(prefs));
    } finally {
      await db.close();
    }
  }

  /// Reschedules notifications and redraws the widget from [db].
  static Future<void> refresh(
    AppDatabase db,
    AppSettings settings, {
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    final repo = Repository(db);
    final tasks = await repo.watchTasks().first;
    final projects = {
      for (final p in await repo.watchProjects().first) p.id: p,
    };
    final groups = {for (final g in await repo.watchGroups().first) g.id: g};
    final messages = await repo.watchAllMessages().first;
    await Reminders.schedule(
      planReminders(
        tasks,
        settings,
        at,
        projects: projects,
        groups: groups,
        messages: messages,
      ),
      bubbles: await Reminders.bubblesAvailable(settings),
    );
    await TodayWidget.update(
      buildWidgetContent(tasks, at, projects: projects, groups: groups),
      jsonPayload: buildTodayWidgetJson(
        tasks,
        at,
        projects: projects,
        groups: groups,
      ),
    );
    await refreshCalendar(db, settings, now: at, tasks: tasks);
  }

  /// Refreshes local widgets/reminders immediately, then syncs in the
  /// background with Google Sheets (and refreshes again if remote changes
  /// arrived). Schedules a network-connected one-off sync if currently offline.
  static Future<void> refreshAndSync(
    AppDatabase db,
    AppSettings settings, {
    DateTime? now,
    String source = 'nền',
  }) async {
    await refresh(db, settings, now: now);
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final email = Accounts.current(prefs);
    if (email == null) return;
    try {
      final synced = await syncQuietly(db, email: email, source: source);
      if (synced) {
        await refresh(db, settings);
      } else {
        await scheduleImmediateSync();
      }
    } on Object catch (e) {
      debugPrint('Background sync ($source) failed: $e');
      await SyncLog.add(
        db,
        SyncLogEntry(DateTime.now(), source, false, describeSyncError(e)),
      );
      await scheduleImmediateSync();
    }
  }

  /// Redraws the "Lịch" widget only: after moving its month or picking a
  /// day, nothing else changed.
  static Future<void> refreshCalendar(
    AppDatabase db,
    AppSettings settings, {
    DateTime? now,
    List<Task>? tasks,
    CalendarWidgetState? state,
  }) async {
    if (!CalendarWidget.supported) return;
    final at = now ?? DateTime.now();
    final repo = Repository(db);
    await CalendarWidget.refresh(
      tasks: tasks ?? await repo.watchTasks().first,
      notes: {for (final n in await repo.watchDayNotes().first) n.id: n},
      now: at,
      mondayFirst: settings.mondayFirst,
      projects: {for (final p in await repo.watchProjects().first) p.id: p},
      groups: {for (final g in await repo.watchGroups().first) g.id: g},
      state: state,
    );
  }

  /// Success / Dời 1 giờ / Dời sang mai from a notification or the widget.
  static Future<void> applyAction(
    AppDatabase db,
    String taskId,
    String actionId, {
    DateTime? now,
  }) async {
    final current = now ?? DateTime.now();
    final repo = Repository(db, clock: () => current);
    final task = await repo.getTask(taskId);
    if (task == null) return;
    if (actionId == actionSuccess) {
      await repo.setStatus([taskId], TaskStatus.success);
      await repo.addLogMessage(taskId, 'Đã đánh dấu Success');
      return;
    }
    final moved = movedDeadline(task, actionId, current);
    if (moved != null) {
      await repo.changeDeadline([taskId], moved.$1, moved.$2);
      await repo.addLogMessage(
        taskId,
        'Dời đến ${formatDeadline(moved.$1, moved.$2, withYear: false)}',
      );
    }
  }

  /// Signs in silently and syncs; does nothing when signed out or offline.
  static Future<bool> syncQuietly(
    AppDatabase db, {
    String? email,
    String source = 'nền',
  }) async {
    final auth = GoogleAuth();
    if (!auth.isConfigured || email == null) return false;
    final account = await auth.restore(email: email);
    if (account == null) {
      await SyncLog.add(
        db,
        SyncLogEntry(DateTime.now(), source, false, 'Google cần đăng nhập lại'),
      );
      return false;
    }
    final client = await account.client();
    try {
      final gateway = await GoogleSheetGateway.open(
        client,
        knownId: await db.readValue('spreadsheetId'),
      );
      await db.writeValue('spreadsheetId', gateway.spreadsheetId);
      final report = await SyncEngine(db, gateway).run();
      await SyncLog.add(
        db,
        SyncLogEntry(DateTime.now(), source, true, report.summary),
      );
      final nowIso = DateTime.now().toUtc().toIso8601String();
      await db.writeValue('lastSyncAt', nowIso);
      await db.writeValue('lastBackgroundSyncAt', nowIso);
      return true;
    } finally {
      client.close();
    }
  }

  /// Schedules a one-off background sync that runs as soon as the device has
  /// network connectivity.
  static Future<void> scheduleImmediateSync() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _ensureWorkmanager();
      await Workmanager().registerOneOffTask(
        immediateSyncTaskName,
        syncTaskName,
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingWorkPolicy.replace,
      );
    } on Object catch (e) {
      debugPrint('Failed to schedule immediate sync: $e');
    }
  }

  /// Periodic background sync with a network, as Android allows.
  static Future<void> scheduleBackgroundSync({int? minutes}) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _ensureWorkmanager();
      var intervalMinutes = minutes;
      if (intervalMinutes == null) {
        final prefs = await SharedPreferences.getInstance();
        intervalMinutes = AppSettings.load(prefs).backgroundSyncMinutes;
      }
      final clamped = intervalMinutes.clamp(15, 180);
      await Workmanager().registerPeriodicTask(
        syncTaskName,
        syncTaskName,
        frequency: Duration(minutes: clamped),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      );
    } on Object catch (e) {
      debugPrint('Failed to schedule periodic background sync: $e');
    }
  }
}

/// Notification button pressed while the app is closed.
@pragma('vm:entry-point')
Future<void> onNotificationBackground(NotificationResponse r) async {
  WidgetsFlutterBinding.ensureInitialized();
  final taskId = r.payload, action = r.actionId;
  if (taskId == null || action == null || taskId == digestPayload) return;
  await Reminders.initForBackground();
  await Device.withDatabase((db, settings) async {
    await Device.applyAction(db, taskId, action);
    await Device.refreshAndSync(db, settings, source: 'thông báo');
  });
}

/// Computes the next [CalendarWidgetState] for a widget interaction [uri].
///
/// When [uri] carries `_local=1`, the Android widget provider has already
/// updated `cal_state` synchronously on tap, so [current] already holds the
/// target month/date and must not be shifted a second time.
CalendarWidgetState resolveCalendarWidgetState(
  CalendarWidgetState current,
  Uri uri,
  DateTime now,
) {
  final q = uri.queryParameters;
  if (q['_local'] == '1' || uri.host == 'calrefresh') {
    return current;
  }
  final day = DateTime.tryParse(q['date'] ?? '');
  return switch (uri.host) {
    'calmonth' => current.shift(int.tryParse(q['shift'] ?? '') ?? 0, now),
    'calday' when day != null => current.pick(day, now),
    _ => CalendarWidgetState.today(now),
  };
}

/// Taps on the home screen widgets, run without opening the app:
///
/// - `tick?id=` ticks a Task, or opens it again when already closed;
/// - `setstatus?id=&status=` sets open/success/failed/pass;
/// - `reschedule?id=&mode=` moves deadline (`tomorrow`, `week`, `clear`);
/// - `calmonth?shift=`, `calday?date=`, `caltoday`, `calrefresh` update the
///   "Lịch" widget; `calrefresh?sync=1` also runs background sync;
/// - `addtask?date=&title=` adds a Task (from the quick add window);
/// - `daynote?date=&body=&color=` writes a Note ngày, `daynotedel?date=`
///   removes it.
@pragma('vm:entry-point')
Future<void> onWidgetInteraction(Uri? uri) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (uri == null) return;
  final q = uri.queryParameters;
  final now = DateTime.now();
  switch (uri.host) {
    case 'calmonth' || 'calday' || 'caltoday' || 'calrefresh':
      // If Kotlin already hydrated and partially updated this tap from cache,
      // skip a redundant redraw so HyperOS never bounces/flickers.
      if (q['_local'] == '1' &&
          q['_hydrated'] == '1' &&
          uri.host != 'calrefresh') {
        return;
      }
      final current = await CalendarWidget.readState(now);
      final next = resolveCalendarWidgetState(current, uri, now);
      if (q['_local'] != '1' && uri.host != 'calrefresh') {
        await CalendarWidget.saveState(next);
      }
      final wantSync = uri.host == 'calrefresh' && q['sync'] == '1';
      await Device.withDatabase((db, settings) async {
        if (wantSync) {
          await Device.refreshAndSync(db, settings, now: now, source: 'widget');
        } else {
          await Device.refreshCalendar(db, settings, now: now, state: next);
        }
      });
      return;
    case 'tick':
      final id = q['id'];
      if (id == null || id.isEmpty) return;
      await Reminders.initForBackground();
      await Device.withDatabase((db, settings) async {
        final task = await Repository(db).getTask(id);
        if (task == null) return;
        if (task.isClosed) {
          await Repository(db).setStatus([id], TaskStatus.open);
          await Repository(db).addLogMessage(id, 'Đã mở lại Task');
        } else {
          await Device.applyAction(db, id, actionSuccess);
        }
        await Device.refreshAndSync(db, settings, source: 'widget');
      });
      return;
    case 'setstatus':
      final id = q['id'];
      final raw = q['status'];
      if (id == null || id.isEmpty || raw == null) return;
      final status = TaskStatus.values
          .where((s) => s.name == raw)
          .firstOrNull;
      if (status == null) return;
      await Reminders.initForBackground();
      await Device.withDatabase((db, settings) async {
        final repo = Repository(db, clock: () => now);
        final task = await repo.getTask(id);
        if (task == null) return;
        await repo.setStatus([id], status);
        final label = switch (status) {
          TaskStatus.open => 'Đã mở lại Task',
          TaskStatus.success => 'Đã đánh dấu Success',
          TaskStatus.failed => 'Đã đánh dấu Failed',
          TaskStatus.pass => 'Đã đánh dấu Pass',
        };
        await repo.addLogMessage(id, label);
        await Device.refreshAndSync(db, settings, source: 'widget');
      });
      return;
    case 'reschedule':
      final id = q['id'];
      final mode = q['mode'];
      if (id == null || id.isEmpty || mode == null) return;
      await Reminders.initForBackground();
      await Device.withDatabase((db, settings) async {
        final repo = Repository(db, clock: () => now);
        final task = await repo.getTask(id);
        if (task == null) return;
        final next = resolveWidgetReschedule(task, mode, now);
        if (next == null) return;
        await repo.changeDeadline([id], next.$1, next.$2);
        final logText = next.$1 == null
            ? 'Đã xóa hạn'
            : 'Dời đến ${formatDeadline(next.$1, next.$2, withYear: false)}';
        await repo.addLogMessage(id, logText);
        await Device.refreshAndSync(db, settings, source: 'widget');
      });
      return;
    case 'addtask' || 'daynote' || 'daynotedel':
      final date = q['date'];
      if (date == null || DateTime.tryParse(date) == null) return;
      await Reminders.initForBackground();
      await Device.withDatabase((db, settings) async {
        final repo = Repository(db);
        if (uri.host == 'addtask') {
          final text = (q['title'] ?? '').trim();
          if (text.isEmpty) return;
          // "Họp 9h" on a picked day: the time is taken, the day kept
          // unless the text names another one.
          final parsed = parseQuick(text, parseDateKey(date));
          await repo.createTask(
            title: parsed.title.isEmpty ? text : parsed.title,
            deadlineDate: parsed.date ?? date,
            deadlineTime: parsed.time,
          );
        } else if (uri.host == 'daynote') {
          final color = int.tryParse(q['color'] ?? '');
          final old = await repo.getDayNote(date);
          await repo.setDayNote(
            date,
            q['body'] ?? '',
            color ?? old?.color ?? defaultDayNoteArgb,
          );
        } else {
          await repo.deleteDayNote(date);
        }
        await Device.refreshAndSync(db, settings, source: 'widget');
      });
      return;
  }
}

/// Computes the target `(deadlineDate, deadlineTime)` for a widget reschedule
/// action (`tomorrow`, `week`, or `clear`). Returns null if [mode] is unknown.
(String?, String?)? resolveWidgetReschedule(
  Task task,
  String mode,
  DateTime now,
) {
  final today = dateOnly(now);
  switch (mode) {
    case 'tomorrow':
      return (dateKey(addDays(today, 1)), task.deadlineTime);
    case 'week':
      final currentDay = task.deadlineDay;
      final base = currentDay != null && !currentDay.isBefore(today)
          ? currentDay
          : today;
      return (dateKey(addDays(base, 7)), task.deadlineTime);
    case 'clear':
      return (null, null);
    default:
      return null;
  }
}

/// Ring color of a Note ngày written where no color was picked; the same
/// purple as the app's first choice (`projectPalette[2]`).
const defaultDayNoteArgb = 0xFF8A4FD8;

/// Periodic or one-off background sync (workmanager).
@pragma('vm:entry-point')
void backgroundDispatcher() {
  Workmanager().executeTask((task, _) async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      await Reminders.initForBackground();
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final email = Accounts.current(prefs);
      await Device.withDatabase((db, settings) async {
        try {
          await Device.syncQuietly(db, email: email);
        } on Object catch (e) {
          debugPrint('Background sync failed: $e');
          await SyncLog.add(
            db,
            SyncLogEntry(DateTime.now(), 'nền', false, describeSyncError(e)),
          );
        }
        // Even offline, keep reminders and the widget current.
        await Device.refresh(db, settings);
      });
      return true;
    } on Object catch (e) {
      debugPrint('Background task failed: $e');
      return false;
    }
  });
}
