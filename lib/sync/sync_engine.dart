import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';

import '../data/db/database.dart';
import 'sheet_gateway.dart';
import 'sheet_schema.dart';

/// What one sync run did, for the status line and for tests.
class SyncReport {
  int pulled = 0;
  int pushed = 0;
  int uploadedImages = 0;
  int purged = 0;
  final Set<String> changedTabs = {};

  /// Rows too long for one Sheet cell, left dirty: (tab, id).
  final List<(String, String)> tooLong = [];

  /// Short Vietnamese summary for the sync log.
  String get summary {
    if (pulled == 0 && pushed == 0 && uploadedImages == 0) {
      return 'Không có thay đổi';
    }
    return [
      if (pulled > 0) 'nhận $pulled',
      if (pushed > 0) 'gửi $pushed',
      if (uploadedImages > 0) 'tải lên $uploadedImages ảnh',
    ].join(' · ');
  }

  @override
  String toString() =>
      'pulled $pulled, pushed $pushed, images $uploadedImages, '
      'tabs $changedTabs';
}

/// Two-way sync between the local database and the Sheet.
///
/// Revision + delta:
/// 1. Read the Meta tab (1 request). A tab whose revision equals what this
///    device last pulled is skipped entirely.
/// 2. For changed tabs, read only the `id` and `rev` columns (1 request),
///    then only the rows with a newer revision (1 request).
/// 3. Merge row by row: the later `updatedAt` wins. When the local row is
///    newer it is marked dirty so it is pushed back.
/// 4. Push dirty rows: new records appended (1 request per tab), changed
///    records and the new Meta revisions in one batch update.
///
/// A sync with nothing changed on either side costs a single read.
class SyncEngine {
  SyncEngine(this.db, this.gateway);

  final AppDatabase db;
  final SheetGateway gateway;

  TableInfo _tableInfo(SyncTable t) =>
      db.allTables.firstWhere((info) => info.actualTableName == t.sql);

  Map<String, int> get _widths => {
    for (final t in syncTables) t.sheet: t.width,
  };

  /// A Sheet cell holds at most 50 000 characters.
  static const cellLimit = 50000;

  /// Deleted images leave Drive and the device after this long.
  static const imageRetention = Duration(days: 30);

  /// Deleted rows are cleared from the Sheet and the database after this
  /// long. Both devices use the same span, so neither needs the other's.
  static const rowRetention = Duration(days: 90);

  Future<SyncReport> run({DateTime? now}) async {
    final report = SyncReport();
    final remoteRevs = await gateway.readRevisions();
    await _pull(remoteRevs, report);
    await _uploadImages(report);
    await _push(remoteRevs, report);
    await _purge(now ?? DateTime.now(), report);
    return report;
  }

  // ------------------------------------------------------------------ purge

  /// Once a day: removes images deleted [imageRetention] ago from Drive and
  /// the device, and clears rows deleted [rowRetention] ago. Sheet rows are
  /// blanked rather than removed, so row numbers on both devices stay valid.
  Future<void> _purge(DateTime now, SyncReport report) async {
    final last = await db.readValue('lastPurgeAt');
    if (last != null &&
        now.difference(DateTime.parse(last)) < const Duration(days: 1)) {
      return;
    }
    final imageCutoff = now.subtract(imageRetention).toUtc();
    final oldImages =
        await (db.select(db.taskImages)..where(
              (i) =>
                  i.deletedAt.isSmallerThanValue(
                    imageCutoff.millisecondsSinceEpoch,
                  ) &
                  (i.driveFileId.isNotNull() | i.localPath.isNotNull()),
            ))
            .get();
    for (final image in oldImages) {
      if (image.driveFileId != null) {
        await gateway.deleteImage(image.driveFileId!);
      }
      final path = image.localPath;
      if (path != null && File(path).existsSync()) File(path).deleteSync();
      // Local only: the row is already deleted for both devices.
      await (db.update(
        db.taskImages,
      )..where((i) => i.id.equals(image.id))).write(
        const TaskImagesCompanion(
          driveFileId: Value(null),
          localPath: Value(null),
        ),
      );
      report.purged++;
    }

    final rowCutoff = now.subtract(rowRetention).toUtc().millisecondsSinceEpoch;
    final clear = <String, List<int>>{};
    for (final t in syncTables) {
      final old = await db
          .customSelect(
            'SELECT id FROM ${t.sql} WHERE deleted_at < ? AND dirty = 0',
            variables: [Variable.withInt(rowCutoff)],
          )
          .get();
      if (old.isEmpty) continue;
      final ids = [for (final r in old) r.read<String>('id')];
      final rows = await (db.select(
        db.syncRows,
      )..where((r) => r.syncTable.equals(t.sheet) & r.id.isIn(ids))).get();
      if (rows.isNotEmpty) clear[t.sheet] = [for (final r in rows) r.rowNumber];
      await db.customUpdate(
        'DELETE FROM ${t.sql} WHERE id IN (${List.filled(ids.length, '?').join(',')})',
        variables: [for (final id in ids) Variable.withString(id)],
        updates: {_tableInfo(t)},
      );
      await (db.delete(
        db.syncRows,
      )..where((r) => r.syncTable.equals(t.sheet) & r.id.isIn(ids))).go();
      report.purged += ids.length;
    }
    if (clear.isNotEmpty) await gateway.clearRows(clear, _widths);
    await db.writeValue('lastPurgeAt', now.toIso8601String());
  }

  // ------------------------------------------------------------------ pull

  Future<Map<String, int>> _pulledRevs() async {
    final rows = await db.select(db.syncStates).get();
    return {for (final r in rows) r.syncTable: r.pulledRev};
  }

  Future<void> _pull(Map<String, int> remoteRevs, SyncReport report) async {
    final pulled = await _pulledRevs();
    final changed = [
      for (final t in syncTables)
        if ((remoteRevs[t.sheet] ?? 0) > (pulled[t.sheet] ?? 0)) t,
    ];
    if (changed.isEmpty) return;
    report.changedTabs.addAll(changed.map((t) => t.sheet));

    final index = await gateway.readIndex({
      for (final t in changed) t.sheet: t.revColumn,
    });

    final wanted = <String, List<int>>{};
    for (final t in changed) {
      final entries = index[t.sheet] ?? const [];
      await _saveRowNumbers(t, entries);
      final since = pulled[t.sheet] ?? 0;
      final newer = [
        for (final e in entries)
          if (e.rev > since) e,
      ];
      // Only our own last push since then: nothing to read.
      final own = await _ownPush(t.sheet);
      if (own != null &&
          newer.every((e) => e.rev == own.$1 && own.$2.contains(e.id))) {
        continue;
      }
      wanted[t.sheet] = [for (final e in newer) e.row];
    }
    wanted.removeWhere((_, rows) => rows.isEmpty);

    final data = wanted.isEmpty
        ? const <String, Map<int, List<Object?>>>{}
        : await gateway.readRows(wanted, _widths);

    await db.transaction(() async {
      for (final t in changed) {
        final rows = data[t.sheet]?.values ?? const <List<Object?>>[];
        report.pulled += await _merge(t, rows.toList());
        await db
            .into(db.syncStates)
            .insertOnConflictUpdate(
              SyncState(syncTable: t.sheet, pulledRev: remoteRevs[t.sheet]!),
            );
      }
    });
  }

  Future<void> _saveRowNumbers(SyncTable t, List<IndexEntry> entries) =>
      db.batch((b) {
        b.deleteWhere(db.syncRows, (r) => r.syncTable.equals(t.sheet));
        b.insertAll(db.syncRows, [
          for (final e in entries)
            SyncRow(syncTable: t.sheet, id: e.id, rowNumber: e.row),
        ], mode: InsertMode.insertOrReplace);
      });

  /// Applies remote rows; returns how many changed the local database.
  Future<int> _merge(SyncTable t, List<List<Object?>> rows) async {
    if (rows.isEmpty) return 0;
    final remote = <String, Map<String, Object?>>{};
    for (final cells in rows) {
      if (cells.isEmpty) continue;
      final values = t.decodeSheetRow(cells);
      final id = values['id'] as String;
      if (id.isEmpty) continue;
      // The same id twice means an interrupted push appended it twice;
      // keep the newer copy.
      final seen = remote[id];
      if (seen == null ||
          (values['updated_at'] as int) > (seen['updated_at'] as int)) {
        remote[id] = values;
      }
    }

    final local = <String, int>{};
    final ids = remote.keys.toList();
    for (var i = 0; i < ids.length; i += 500) {
      final chunk = ids.sublist(i, i + 500 > ids.length ? ids.length : i + 500);
      final found = await db
          .customSelect(
            'SELECT id, updated_at FROM ${t.sql} '
            'WHERE id IN (${List.filled(chunk.length, '?').join(',')})',
            variables: [for (final id in chunk) Variable.withString(id)],
          )
          .get();
      for (final r in found) {
        local[r.read<String>('id')] = r.read<int>('updated_at');
      }
    }

    final info = _tableInfo(t);
    var applied = 0;
    for (final entry in remote.entries) {
      final values = entry.value;
      final remoteAt = values['updated_at'] as int;
      final localAt = local[entry.key];
      if (localAt == null || remoteAt > localAt) {
        await _upsert(t, info, values);
        applied++;
      } else if (remoteAt < localAt) {
        // Ours is newer: make sure it goes back up.
        await db.customUpdate(
          'UPDATE ${t.sql} SET dirty = 1 WHERE id = ?',
          variables: [Variable.withString(entry.key)],
          updates: {info},
        );
      }
    }
    return applied;
  }

  Future<void> _upsert(
    SyncTable t,
    TableInfo info,
    Map<String, Object?> values,
  ) {
    final all = {...values, ...?t.derive?.call(values), 'dirty': 0};
    final cols = all.keys.toList();
    final updates = [
      for (final c in cols)
        if (c != 'id') '$c = excluded.$c',
    ];
    return db.customUpdate(
      'INSERT INTO ${t.sql} (${cols.join(', ')}) '
      'VALUES (${List.filled(cols.length, '?').join(', ')}) '
      'ON CONFLICT(id) DO UPDATE SET ${updates.join(', ')}',
      variables: [for (final c in cols) _variable(all[c])],
      updates: {info},
    );
  }

  Variable _variable(Object? v) => switch (v) {
    null => const Variable(null),
    int i => Variable.withInt(i),
    String s => Variable.withString(s),
    _ => Variable.withString('$v'),
  };

  // ------------------------------------------------------------------ images

  /// Uploads images added on this device before their rows are pushed, so
  /// the other device always gets a usable driveFileId.
  Future<void> _uploadImages(SyncReport report) async {
    final pending =
        await (db.select(db.taskImages)..where(
              (i) =>
                  i.driveFileId.isNull() &
                  i.localPath.isNotNull() &
                  i.deletedAt.isNull(),
            ))
            .get();
    for (final image in pending) {
      if (!File(image.localPath!).existsSync()) continue;
      final fileId = await gateway.uploadImage(
        image.localPath!,
        '${image.id}.jpg',
      );
      // Not a user edit: keep updatedAt so the upload never wins a conflict.
      await (db.update(db.taskImages)..where((i) => i.id.equals(image.id)))
          .write(TaskImagesCompanion(driveFileId: Value(fileId)));
      report.uploadedImages++;
    }
  }

  // ------------------------------------------------------------------ push

  Future<void> _push(Map<String, int> remoteRevs, SyncReport report) async {
    final rowNumbers = <String, Map<String, int>>{};
    for (final r in await db.select(db.syncRows).get()) {
      (rowNumbers[r.syncTable] ??= {})[r.id] = r.rowNumber;
    }

    final updates = <String, Map<int, List<Object?>>>{};
    final appends = <String, List<List<Object?>>>{};
    final appendIds = <String, List<String>>{};
    final revisions = <String, int>{};
    // id -> updatedAt as pushed, so an edit made during the push stays dirty.
    final pushed = <SyncTable, Map<String, int>>{};

    for (final t in syncTables) {
      final rows = await db
          .customSelect(
            'SELECT * FROM ${t.sql} WHERE dirty = 1',
            readsFrom: {_tableInfo(t)},
          )
          .get();
      if (rows.isEmpty) continue;
      final rev = (remoteRevs[t.sheet] ?? 0) + 1;
      revisions[t.sheet] = rev;
      pushed[t] = {};
      for (final r in rows) {
        final data = r.data;
        final cells = t.encodeSheetRow(data, rev);
        final id = data['id'] as String;
        // The Sheet would refuse the whole batch; keep this row local and
        // say so, rather than failing every sync.
        if (cells.any((c) => c is String && c.length > cellLimit)) {
          report.tooLong.add((t.sheet, id));
          continue;
        }
        pushed[t]![id] = data['updated_at'] as int;
        final row = rowNumbers[t.sheet]?[id];
        if (row != null) {
          (updates[t.sheet] ??= {})[row] = cells;
        } else {
          (appends[t.sheet] ??= []).add(cells);
          (appendIds[t.sheet] ??= []).add(id);
        }
      }
    }
    revisions.removeWhere(
      (tab, _) => !updates.containsKey(tab) && !appends.containsKey(tab),
    );
    if (revisions.isEmpty) return;

    await gateway.write(
      SheetWrite(updates: updates, appends: appends, revisions: revisions),
      _widths,
      (tab, firstRow) async {
        // Saved right away: if the run fails before Meta is written, the
        // retry updates these rows instead of appending them again.
        final ids = appendIds[tab]!;
        await db.batch((b) {
          b.insertAll(db.syncRows, [
            for (var i = 0; i < ids.length; i++)
              SyncRow(syncTable: tab, id: ids[i], rowNumber: firstRow + i),
          ], mode: InsertMode.insertOrReplace);
        });
      },
    );

    await db.transaction(() async {
      for (final entry in pushed.entries) {
        final t = entry.key;
        for (final row in entry.value.entries) {
          await db.customUpdate(
            'UPDATE ${t.sql} SET dirty = 0 WHERE id = ? AND updated_at = ?',
            variables: [
              Variable.withString(row.key),
              Variable.withInt(row.value),
            ],
            updates: {_tableInfo(t)},
          );
        }
        report.pushed += entry.value.length;
      }
    });
    // pulledRev is left as it was: another device may have pushed the same
    // revision number at the same time, and the next pull must still see
    // its rows. What we pushed is remembered so the next pull can skip
    // reading rows that are only ours.
    for (final entry in pushed.entries) {
      final tab = entry.key.sheet;
      if (!revisions.containsKey(tab)) continue;
      await db.writeValue(
        'pushed:$tab',
        jsonEncode({'rev': revisions[tab], 'ids': entry.value.keys.toList()}),
      );
    }
  }

  Future<(int, Set<String>)?> _ownPush(String tab) async {
    final raw = await db.readValue('pushed:$tab');
    if (raw == null) return null;
    final v = jsonDecode(raw) as Map<String, Object?>;
    return (v['rev']! as int, {...(v['ids']! as List).cast<String>()});
  }
}
