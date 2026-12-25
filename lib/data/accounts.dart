import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'db/database.dart';

/// Each Google account has its own database file, plus one for use without
/// signing in, so switching accounts never mixes data.
abstract final class Accounts {
  static const _currentKey = 'account';
  static const localDbName = 'tick_and_task_local';

  static String? current(SharedPreferences prefs) =>
      prefs.getString(_currentKey);

  static Future<void> setCurrent(SharedPreferences prefs, String? email) =>
      email == null
      ? prefs.remove(_currentKey)
      : prefs.setString(_currentKey, email);

  /// File name for [email]; hashed so the address is not in the file name.
  static String dbName(String? email) {
    if (email == null) return localDbName;
    final hash = sha1.convert(utf8.encode(email.trim().toLowerCase()));
    return 'tick_and_task_${hash.toString().substring(0, 12)}';
  }

  static Future<int> countTasks(AppDatabase db) async {
    final row = await db
        .customSelect(
          'SELECT COUNT(*) AS n FROM tasks WHERE deleted_at IS NULL',
        )
        .getSingle();
    return row.read<int>('n');
  }

  /// Copies every record of [from] into [to] as new local changes, so they
  /// are pushed on the next sync. Used when someone signs in after working
  /// offline.
  static Future<void> copyAll(AppDatabase from, AppDatabase to) async {
    final tasks = await from.select(from.tasks).get();
    final projects = await from.select(from.projects).get();
    final links = await from.select(from.taskLinks).get();
    final images = await from.select(from.taskImages).get();
    final history = await from.select(from.deadlineChanges).get();
    final groups = await from.select(from.taskGroups).get();
    final messages = await from.select(from.taskMessages).get();
    final dayNotes = await from.select(from.dayNotes).get();
    await to.batch((b) {
      b.insertAll(to.projects, [
        for (final r in projects) r.copyWith(dirty: true),
      ], mode: InsertMode.insertOrIgnore);
      b.insertAll(to.taskGroups, [
        for (final r in groups) r.copyWith(dirty: true),
      ], mode: InsertMode.insertOrIgnore);
      b.insertAll(to.taskMessages, [
        for (final r in messages) r.copyWith(dirty: true),
      ], mode: InsertMode.insertOrIgnore);
      b.insertAll(to.dayNotes, [
        for (final r in dayNotes) r.copyWith(dirty: true),
      ], mode: InsertMode.insertOrIgnore);
      b.insertAll(to.tasks, [
        for (final r in tasks) r.copyWith(dirty: true),
      ], mode: InsertMode.insertOrIgnore);
      b.insertAll(to.taskLinks, [
        for (final r in links) r.copyWith(dirty: true),
      ], mode: InsertMode.insertOrIgnore);
      b.insertAll(to.taskImages, [
        for (final r in images)
          r.copyWith(dirty: true, driveFileId: const Value(null)),
      ], mode: InsertMode.insertOrIgnore);
      b.insertAll(to.deadlineChanges, [
        for (final r in history) r.copyWith(dirty: true),
      ], mode: InsertMode.insertOrIgnore);
    });
  }
}
