import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tick_and_task/background/device.dart';
import 'package:tick_and_task/data/db/database.dart';
import 'package:tick_and_task/data/repository.dart';
import 'package:tick_and_task/reminders/reminders.dart';
import 'package:tick_and_task/state/providers.dart';
import 'package:tick_and_task/sync/google_auth.dart';
import 'package:tick_and_task/sync/sync_controller.dart';
import 'package:tick_and_task/sync/sync_log.dart';

import '../helpers.dart';

/// Google that answers restore() with [result] (or throws [error]).
class _FakeAuth implements GoogleAuth {
  _FakeAuth({this.error});

  final Object? error;
  String? askedFor;

  @override
  bool get isConfigured => true;

  @override
  Future<GoogleAccount?> restore({String? email}) async {
    askedFor = email;
    if (error != null) throw error!;
    return null;
  }

  @override
  Future<GoogleAccount> signIn() => throw UnimplementedError();

  @override
  Future<void> signOut() async {}
}

Future<ProviderContainer> _container(_FakeAuth auth, {String? account}) async {
  SharedPreferences.setMockInitialValues({'account': ?account});
  final prefs = await SharedPreferences.getInstance();
  final db = memoryDb();
  final c = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      databaseOpenerProvider.overrideWithValue((_) => db),
      googleAuthProvider.overrideWithValue(auth),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 50));

void main() {
  test(
    'Opening the app with a remembered account shows it as connecting',
    () async {
      final auth = _FakeAuth();
      final c = await _container(auth, account: 'me@gmail.com');
      final first = c.read(syncProvider);
      expect(first.phase, SyncPhase.connecting);
      expect(first.email, 'me@gmail.com');
      await _settle();
      expect(auth.askedFor, 'me@gmail.com');
    },
  );

  test('Google refusing keeps the account and asks to sign in again', () async {
    final c = await _container(_FakeAuth(), account: 'me@gmail.com');
    c.read(syncProvider);
    await _settle();
    final s = c.read(syncProvider);
    expect(s.phase, SyncPhase.needsSignIn);
    expect(s.email, 'me@gmail.com');
    // Still the account's database, not the offline one.
    expect(c.read(accountProvider), 'me@gmail.com');
  });

  test('No network while restoring is an error, not a sign-out', () async {
    final c = await _container(
      _FakeAuth(error: const SocketException('offline')),
      account: 'me@gmail.com',
    );
    c.read(syncProvider);
    await _settle();
    final s = c.read(syncProvider);
    expect(s.phase, SyncPhase.error);
    expect(s.email, 'me@gmail.com');
    expect(s.message, contains('Không kết nối được'));
    expect(c.read(accountProvider), 'me@gmail.com');
  });

  test('Never signed in stays signed out', () async {
    final c = await _container(_FakeAuth());
    expect(c.read(syncProvider).phase, SyncPhase.signedOut);
    await _settle();
    expect(c.read(syncProvider).phase, SyncPhase.signedOut);
  });

  test('Sync log keeps the newest entries first, up to the limit', () async {
    final db = memoryDb();
    addTearDown(db.close);
    for (var i = 0; i < SyncLog.keep + 5; i++) {
      await SyncLog.add(
        db,
        SyncLogEntry(DateTime(2026, 11, 1, 8, i), 'nền', i.isEven, 'lần $i'),
      );
    }
    final log = SyncLog.decode(await db.readValue(SyncLog.key));
    expect(log, hasLength(SyncLog.keep));
    expect(log.first.text, 'lần ${SyncLog.keep + 4}');
    expect(log.first.source, 'nền');
  });

  test('Device.applyAction marks Task and writes persistent activity log', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final repo = Repository(db, clock: () => DateTime(2026, 11, 12, 10));
    final taskId = await repo.createTask(
      title: 'Kiểm tra đồng bộ ngầm',
      deadlineDate: '2026-11-12',
      deadlineTime: '17:00',
    );

    final fixedNow = DateTime(2026, 11, 12, 10);
    await Device.applyAction(db, taskId, actionTomorrow, now: fixedNow);
    final moved = await repo.getTask(taskId);
    expect(moved!.deadlineDate, '2026-11-13');
    expect(moved.dirty, isTrue);

    await Device.applyAction(db, taskId, actionSuccess, now: fixedNow);
    final done = await repo.getTask(taskId);
    expect(done!.status, TaskStatus.success);

    final msgs = await repo.watchMessages(taskId).first;
    expect(msgs, hasLength(2));
    expect(msgs.every((m) => m.mode == MessageMode.log && m.dirty), isTrue);
    expect(msgs.map((m) => m.body), contains('Đã đánh dấu Success'));
  });
}
