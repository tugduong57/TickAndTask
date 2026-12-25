import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../background/device.dart';
import '../data/accounts.dart';
import '../data/db/database.dart';
import '../services/image_store.dart';
import '../state/providers.dart';
import 'google_auth.dart';
import 'google_gateway.dart';
import 'sheet_gateway.dart';
import 'sync_engine.dart';
import 'sync_errors.dart';
import 'sync_log.dart';

enum SyncPhase {
  notConfigured,
  signedOut,

  /// Remembered account, getting a token from Google (app just opened).
  connecting,

  /// Remembered account, but Google wants the user to sign in again.
  needsSignIn,
  idle,
  syncing,
  error,
}

@immutable
class SyncStatus {
  const SyncStatus(
    this.phase, {
    this.email,
    this.lastSyncAt,
    this.message,
    this.spreadsheetId,
  });

  final SyncPhase phase;
  final String? email;
  final DateTime? lastSyncAt;
  final String? message;
  final String? spreadsheetId;

  bool get signedIn => email != null;

  SyncStatus copyWith({
    SyncPhase? phase,
    DateTime? lastSyncAt,
    String? message,
    String? spreadsheetId,
  }) => SyncStatus(
    phase ?? this.phase,
    email: email,
    lastSyncAt: lastSyncAt ?? this.lastSyncAt,
    message: message,
    spreadsheetId: spreadsheetId ?? this.spreadsheetId,
  );
}

/// Result of a sign-in, before the database is switched.
class PendingSignIn {
  PendingSignIn(this.account, this.offlineTasks);

  final GoogleAccount account;

  /// Tasks made while signed out that could be moved into this account.
  final int offlineTasks;
}

final googleAuthProvider = Provider<GoogleAuth>((ref) => GoogleAuth());

/// When to sync, per the design:
/// - when the app opens or comes back to the foreground,
/// - a few seconds after the last edit,
/// - every 5 minutes while open,
/// - on "Đồng bộ ngay".
/// Failures retry with exponential backoff up to 15 minutes.
class SyncController extends Notifier<SyncStatus> {
  static const debounce = Duration(seconds: 4);
  static const interval = Duration(minutes: 5);
  static const _lastSyncKey = 'lastSyncAt';
  static const _spreadsheetKey = 'spreadsheetId';

  GoogleAccount? _account;
  (GoogleSheetGateway, http.Client, DateTime)? _gateway;
  Timer? _debounceTimer;
  Timer? _periodic;
  Timer? _retry;
  int _failures = 0;
  bool _running = false;

  /// What the last sync in this session did, for "Đã cập nhật".
  SyncReport? lastReport;
  bool _again = false;

  @override
  SyncStatus build() {
    final auth = ref.watch(googleAuthProvider);
    ref.onDispose(() {
      _debounceTimer?.cancel();
      _periodic?.cancel();
      _retry?.cancel();
      _gateway?.$2.close();
    });
    ref.listen(dirtyCountProvider, (_, next) {
      if ((next.value ?? 0) > 0) _schedule();
    });
    if (!auth.isConfigured) return const SyncStatus(SyncPhase.notConfigured);
    final known = ref.read(accountProvider);
    Future.microtask(_restore);
    return known == null
        ? const SyncStatus(SyncPhase.signedOut)
        : SyncStatus(SyncPhase.connecting, email: known);
  }

  AppDatabase get _db => ref.read(databaseProvider);

  bool _restoring = false;

  /// Gets the remembered account back without UI. When Google refuses,
  /// the account and its data stay; the user is asked to sign in again
  /// rather than being dropped into the offline database.
  Future<void> _restore() async {
    if (_restoring) return;
    _restoring = true;
    final known = ref.read(accountProvider);
    try {
      final account = await ref.read(googleAuthProvider).restore(email: known);
      if (account != null) {
        _restoring = false;
        await _activate(account);
        return;
      }
      state = known == null
          ? const SyncStatus(SyncPhase.signedOut)
          : SyncStatus(
              SyncPhase.needsSignIn,
              email: known,
              lastSyncAt: await _lastSync(),
              message: 'Google cần bạn đăng nhập lại.',
            );
    } on Object catch (e) {
      debugPrint('Google restore failed: $e');
      if (known == null) {
        state = const SyncStatus(SyncPhase.signedOut);
      } else {
        // Probably offline: try again later, keep showing the account.
        state = SyncStatus(
          SyncPhase.error,
          email: known,
          lastSyncAt: await _lastSync(),
          message: describeSyncError(e),
        );
        _retry?.cancel();
        _retry = Timer(const Duration(seconds: 30), _restore);
      }
    } finally {
      _restoring = false;
    }
  }

  Future<DateTime?> _lastSync() async {
    final last = await _db.readValue(_lastSyncKey);
    return last == null ? null : DateTime.parse(last).toLocal();
  }

  Future<void> _activate(GoogleAccount account) async {
    _account = account;
    _periodic?.cancel();
    _periodic = Timer.periodic(interval, (_) => syncNow());
    if (ref.read(accountProvider) != account.email) {
      await ref.read(accountProvider.notifier).set(account.email);
    }
    state = SyncStatus(
      SyncPhase.idle,
      email: account.email,
      lastSyncAt: await _lastSync(),
      spreadsheetId: await _db.readValue(_spreadsheetKey),
    );
    await syncNow();
  }

  /// Step 1 of signing in: shows Google's consent screen.
  Future<PendingSignIn> signIn() async {
    final account = await ref.read(googleAuthProvider).signIn();
    final offline = ref.read(accountProvider) == null
        ? await Accounts.countTasks(_db)
        : 0;
    return PendingSignIn(account, offline);
  }

  /// Step 2: switches to the account's database, optionally bringing the
  /// offline Tasks along.
  Future<void> finishSignIn(
    PendingSignIn pending, {
    required bool importOffline,
  }) async {
    if (importOffline && pending.offlineTasks > 0) {
      final target = ref.read(databaseOpenerProvider)(
        Accounts.dbName(pending.account.email),
      );
      try {
        await Accounts.copyAll(_db, target);
      } finally {
        await target.close();
      }
    }
    _gateway?.$2.close();
    _gateway = null;
    await _activate(pending.account);
  }

  Future<void> signOut() async {
    await ref.read(googleAuthProvider).signOut();
    _account = null;
    _periodic?.cancel();
    _retry?.cancel();
    _debounceTimer?.cancel();
    _gateway?.$2.close();
    _gateway = null;
    await ref.read(accountProvider.notifier).set(null);
    state = const SyncStatus(SyncPhase.signedOut);
  }

  void _schedule() {
    if (_account == null) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounce, syncNow);
  }

  /// Whether there is a debounced or dirty local change waiting to be synced.
  bool get hasPendingSync =>
      (_debounceTimer?.isActive ?? false) ||
      ((ref.read(dirtyCountProvider).value ?? 0) > 0);

  /// Immediately flushes any pending debounced edits when the app goes to
  /// the background, and schedules a connected one-off WorkManager task as a
  /// fallback in case Android suspends the foreground isolate mid-flight.
  Future<void> flushPendingSync() async {
    if (_account == null) return;
    if (!hasPendingSync && !_running) return;
    _debounceTimer?.cancel();
    unawaited(Device.scheduleImmediateSync());
    await syncNow();
  }

  Future<GoogleSheetGateway> _openGateway() async {
    final cached = _gateway;
    // Android access tokens last an hour; rebuild the client well before.
    if (cached != null &&
        DateTime.now().difference(cached.$3) < const Duration(minutes: 40)) {
      return cached.$1;
    }
    cached?.$2.close();
    final client = await _account!.client();
    final gateway = await GoogleSheetGateway.open(
      client,
      knownId: await _db.readValue(_spreadsheetKey),
    );
    await _db.writeValue(_spreadsheetKey, gateway.spreadsheetId);
    _gateway = (gateway, client, DateTime.now());
    return gateway;
  }

  Future<void> syncNow() async {
    if (_account == null) {
      // Opened again after Google refused or the network was down.
      if (state.phase == SyncPhase.error) await _restore();
      return;
    }
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    _debounceTimer?.cancel();
    _retry?.cancel();
    state = state.copyWith(phase: SyncPhase.syncing);
    try {
      final gateway = await _openGateway();
      final report = await SyncEngine(_db, gateway).run();
      debugPrint('Sync: $report');
      final now = DateTime.now();
      lastReport = report;
      await SyncLog.add(_db, SyncLogEntry(now, 'app', true, report.summary));
      await _db.writeValue(_lastSyncKey, now.toUtc().toIso8601String());
      _failures = 0;
      state = state.copyWith(
        phase: SyncPhase.idle,
        lastSyncAt: now,
        spreadsheetId: gateway.spreadsheetId,
      );
    } on SyncAuthException catch (e) {
      _gateway = null;
      _account = null;
      _periodic?.cancel();
      state = state.copyWith(phase: SyncPhase.needsSignIn, message: e.message);
      await SyncLog.add(
        _db,
        SyncLogEntry(DateTime.now(), 'app', false, e.message),
      );
    } on Object catch (e) {
      await SyncLog.add(
        _db,
        SyncLogEntry(DateTime.now(), 'app', false, describeSyncError(e)),
      );
      _gateway = null;
      _failures++;
      final wait = Duration(
        seconds: math.min(15 * 60, 30 * math.pow(2, _failures - 1).toInt()),
      );
      _retry = Timer(wait, syncNow);
      state = state.copyWith(
        phase: SyncPhase.error,
        message: describeSyncError(e),
      );
    } finally {
      _running = false;
      if (_again) {
        _again = false;
        unawaited(syncNow());
      }
    }
  }

  /// Local copy of an image, downloading it from Drive when needed.
  /// Downloads in progress, so an image shown twice downloads once.
  final _downloads = <String, Future<String?>>{};

  Future<String?> ensureImage(TaskImage image) async {
    if (image.localPath != null && File(image.localPath!).existsSync()) {
      return image.localPath;
    }
    if (image.driveFileId == null || _account == null) return null;
    return _downloads[image.id] ??= () async {
      try {
        final path = await ImageStore.pathFor(image.id);
        await (await _openGateway()).downloadImage(image.driveFileId!, path);
        await ref.read(repositoryProvider).setImageLocalPath(image.id, path);
        return path;
      } finally {
        // The entry is this very future; nothing to wait for.
        unawaited(_downloads.remove(image.id));
      }
    }();
  }
}

final syncProvider = NotifierProvider<SyncController, SyncStatus>(
  SyncController.new,
);
