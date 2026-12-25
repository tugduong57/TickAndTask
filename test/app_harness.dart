import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tick_and_task/app/app.dart';
import 'package:tick_and_task/data/db/database.dart';
import 'package:tick_and_task/data/demo_data.dart';
import 'package:tick_and_task/data/repository.dart';
import 'package:tick_and_task/features/bubble/bubble_page.dart';
import 'package:tick_and_task/features/settings/settings_page.dart';
import 'package:tick_bubble/tick_bubble.dart';
import 'package:tick_and_task/state/providers.dart';
import 'package:tick_and_task/sync/google_auth.dart';
import 'package:tick_and_task/sync/sync_controller.dart';

import 'helpers.dart';

/// Google sign-in that is not configured, as in a build without OAuth ids.
class NoGoogleAuth implements GoogleAuth {
  @override
  bool get isConfigured => false;

  @override
  Future<GoogleAccount?> restore({String? email}) async => null;

  @override
  Future<GoogleAccount> signIn() => throw UnimplementedError();

  @override
  Future<void> signOut() async {}
}

/// Thứ Năm 12/11/2026 09:41, as in the mockups.
final mockupNow = DateTime(2026, 11, 12, 9, 41);

class AppHarness {
  AppHarness(this.container, this.db, this.repo, this.reportId);

  final ProviderContainer container;
  final AppDatabase db;
  final Repository repo;
  final String? reportId;
}

/// Pumps the whole app at [size] on an in-memory database.
Future<AppHarness> pumpApp(
  WidgetTester tester, {
  required Size size,
  bool seed = true,
  DateTime Function()? clock,
  AppDatabase Function(String)? openDb,
  ThemeMode themeMode = ThemeMode.light,
  List<(String, int, int)> images = const [],

  /// Extra settings JSON fields, e.g. `{"uiSize":"large"}`.
  String settings = '{}',
  void Function(ProviderContainer)? setup,

  /// Shown instead of the real sync state (which is signed out here).
  SyncStatus? sync,

  /// Additional Riverpod provider overrides for tests.
  List<Override> overrides = const [],
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);

  final effectiveClock = clock ?? () => mockupNow;
  final opener = openDb ?? (_) => memoryDb();
  final extra = settings.trim().substring(1, settings.trim().length - 1);
  SharedPreferences.setMockInitialValues({
    'settings':
        '{"themeMode":"${themeMode.name}","onboarded":true'
        '${extra.isEmpty ? '' : ',$extra'}}',
  });
  final prefs = await SharedPreferences.getInstance();
  final db = opener('test');
  final repo = Repository(db, clock: effectiveClock);
  String? reportId;
  if (seed) {
    reportId = await tester.runAsync(
      () => seedDemoData(repo, effectiveClock(), images: images),
    );
  }

  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      databaseOpenerProvider.overrideWithValue((_) => db),
      clockProvider.overrideWithValue(effectiveClock),
      googleAuthProvider.overrideWithValue(NoGoogleAuth()),
      linkTitleFetcherProvider.overrideWithValue((_) async => null),
      bubblePreferenceProvider.overrideWith(
        (ref) async => BubblePreference.all,
      ),
      if (sync != null) syncProvider.overrideWith(() => FixedSync(sync)),
      ...overrides,
    ],
  );
  setup?.call(container);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const TickAndTaskApp(),
    ),
  );
  await tester.pumpAndSettle();
  return AppHarness(container, db, repo, reportId);
}

/// Unmounts the app and disposes its providers so their timers and streams
/// stop before the test ends.
Future<void> unmount(WidgetTester tester, AppHarness app) async {
  await tester.pumpWidget(const SizedBox());
  app.container.dispose();
  await tester.pump(const Duration(seconds: 1));
}

/// Pumps the chat bubble of [AppHarness.reportId] ("Nộp báo cáo tuần", due
/// 17:00 with a message at 14:00) at [now], on demo data.
Future<(AppHarness, List<String>)> pumpBubble(
  WidgetTester tester, {
  Size size = const Size(400, 600),
  DateTime? now,
  ThemeMode themeMode = ThemeMode.light,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final at = now ?? mockupNow.copyWith(hour: 14, minute: 5);
  SharedPreferences.setMockInitialValues({
    'settings': '{"themeMode":"${themeMode.name}","onboarded":true}',
  });
  final prefs = await SharedPreferences.getInstance();
  final db = memoryDb();
  final repo = Repository(db, clock: () => at);
  final reportId = await tester.runAsync(() => seedDemoData(repo, mockupNow));
  final closed = <String>[];
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      databaseOpenerProvider.overrideWithValue((_) => db),
      clockProvider.overrideWithValue(() => at),
      googleAuthProvider.overrideWithValue(NoGoogleAuth()),
      linkTitleFetcherProvider.overrideWithValue((_) async => null),
      bubbleActionsProvider.overrideWithValue(
        BubbleActions(
          afterChange: () async {},
          close: (id) async => closed.add(id),
          openApp: (id) async => closed.add('open:$id'),
        ),
      ),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: BubbleApp(taskId: reportId!),
    ),
  );
  await tester.pumpAndSettle();
  return (AppHarness(container, db, repo, reportId), closed);
}

/// Sync shown as [status], without Google; for screenshots of the
/// signed-in states.
class FixedSync extends SyncController {
  FixedSync(this.status);

  final SyncStatus status;

  @override
  SyncStatus build() => status;
}
