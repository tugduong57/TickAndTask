import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tick_bubble/tick_bubble.dart';

import 'app/app.dart';
import 'app/layout.dart';
import 'background/device.dart';
import 'data/db/database.dart';
import 'domain/quick_parse.dart';
import 'features/bubble/bubble_page.dart';
import 'features/detail/task_detail.dart';
import 'reminders/reminders.dart';
import 'services/window_state.dart';
import 'state/providers.dart';
import 'widget/today_widget.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  await WindowState.init(prefs);
  final container = ProviderContainer(
    overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
  );

  await Reminders.init(
    onOpen: (payload) => openFromOutside(container, payload),
    onAction: (taskId, action) async {
      final repo = container.read(repositoryProvider);
      final task = await repo.getTask(taskId);
      if (task == null) return;
      if (action == actionSuccess) {
        await repo.setStatus([taskId], TaskStatus.success);
      } else if (movedDeadline(task, action, DateTime.now()) case (
        final date,
        final time,
      )) {
        await repo.changeDeadline([taskId], date, time);
      }
    },
    onBackground: onNotificationBackground,
  );
  if (TodayWidget.supported) {
    await HomeWidget.registerInteractivityCallback(onWidgetInteraction);
    final launched = await HomeWidget.initiallyLaunchedFromHomeWidget();
    HomeWidget.widgetClicked.listen((uri) => _fromWidget(container, uri));
    if (launched != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _fromWidget(container, launched),
      );
    }
  }
  await Reminders.requestPermission();
  unawaited(Device.scheduleBackgroundSync());
  if (Reminders.supported) {
    // A bubble's "Mở app" while the app runs, or the Task it was launched for.
    final launched = await TickBubble.listen(
      (id) => openFromOutside(container, id),
    ).catchError((Object _) => null);
    if (launched != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => openFromOutside(container, launched),
      );
    }
    // "Chia sẻ" from another app opens Thêm Task, filled in.
    final shared = await TickBubble.listenShares(
      (text, subject) => _addShared(container, text, subject),
    ).catchError((Object _) => null);
    if (shared != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _addShared(container, shared.$1, shared.$2),
      );
    }
  }

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const TickAndTaskApp(),
    ),
  );
}

void _fromWidget(ProviderContainer container, Uri? uri) {
  if (uri == null) return;
  final date = DateTime.tryParse(uri.queryParameters['date'] ?? '');
  if (date != null && const {'day', 'add', 'note'}.contains(uri.host)) {
    openDayFromOutside(container, date, uri.host);
    return;
  }
  final id = uri.queryParameters['id'];
  openFromOutside(container, uri.host == 'task' && id != null ? id : 'today');
}

void _addShared(ProviderContainer container, String text, String? subject) {
  final parsed = parseShared(text, subject: subject);
  container.read(tabProvider.notifier).set(AppTab.today);
  container.read(pendingShareProvider.notifier).set(parsed);
}

/// Opens the calendar on [day], from the "Lịch" widget; [action] `add`
/// or `note` then opens Thêm Task or Note ngày for it.
void openDayFromOutside(
  ProviderContainer container,
  DateTime day,
  String action,
) {
  // Back to the first page, so the calendar is what shows.
  navigatorKey.currentState?.popUntil((r) => r.isFirst);
  container.read(tabProvider.notifier).set(AppTab.calendar);
  container.read(showNoDeadlineProvider.notifier).set(false);
  container.read(selectedDateProvider.notifier).set(day);
  final nav = navigatorKey.currentState;
  if (nav != null && nav.context.isCompact) {
    container.read(calendarCollapsedProvider.notifier).set(true);
  }
  container.read(pendingDayRequestProvider.notifier).set((
    action: action,
    day: day,
  ));
}

/// Opens Hôm nay, or a Task, from a notification or the widget.
void openFromOutside(ProviderContainer container, String payload) {
  container.read(tabProvider.notifier).set(AppTab.today);
  if (payload == digestPayload || payload == 'today') return;
  container.read(selectedTaskProvider.notifier).set(payload);
  final nav = navigatorKey.currentState;
  if (nav != null && nav.context.isCompact) {
    unawaited(
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => TaskDetailPage(taskId: payload),
        ),
      ),
    );
  }
}

/// Entry point of the chat bubble (BubbleActivity in packages/tick_bubble):
/// a small screen for one Task, opened from a scheduled message or popped out
/// from the app.
@pragma('vm:entry-point')
Future<void> bubbleMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  await Reminders.initForBackground();
  final route = PlatformDispatcher.instance.defaultRouteName;
  final taskId = Uri.decodeComponent(route.split('/').last);
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      bubbleActionsProvider.overrideWithValue(
        BubbleActions(
          afterChange: () => Device.withDatabase(
            (db, settings) =>
                Device.refreshAndSync(db, settings, source: 'bong bóng'),
          ),
          minimize: TickBubble.minimize,
          close: TickBubble.dismiss,
          openApp: TickBubble.openApp,
        ),
      ),
    ],
  );
  // Pull any remote updates in the background when the bubble opens.
  unawaited(
    Device.withDatabase(
      (db, settings) =>
          Device.refreshAndSync(db, settings, source: 'bong bóng'),
    ),
  );
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: BubbleApp(taskId: taskId),
    ),
  );
}

/// Named Dart entrypoint for [WidgetActionWorker] on Android so widget
/// background actions do not depend on cached AOT callback handles across app
/// updates and await completion cleanly.
@pragma('vm:entry-point')
Future<void> widgetBackgroundMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('tick_and_task/widget_bg');
  channel.setMethodCallHandler((call) async {
    if (call.method != 'handle') return null;
    final raw = call.arguments as String?;
    final uri = raw == null || raw.isEmpty ? null : Uri.tryParse(raw);
    await onWidgetInteraction(uri);
    return true;
  });
  await channel.invokeMethod<void>('ready');
}
