import 'dart:convert';

import 'package:drift/drift.dart';

import '../sync/sheet_schema.dart';
import 'db/database.dart';

/// Backup outside the Sheet: every synced table as JSON, deleted rows
/// included so a restore also restores deletions.
abstract final class Backup {
  static const format = 'tick_and_task.backup';
  static const version = 1;

  static Future<String> export(AppDatabase db, DateTime now) async {
    final tables = <String, List<Map<String, Object?>>>{};
    for (final t in syncTables) {
      final rows = await db.customSelect('SELECT * FROM ${t.sql}').get();
      tables[t.sheet] = [
        for (final r in rows)
          {for (final c in t.columns) c.header: r.data[c.sql]},
      ];
    }
    return const JsonEncoder.withIndent(' ').convert({
      'format': format,
      'version': version,
      'exportedAt': now.toUtc().toIso8601String(),
      'tables': tables,
    });
  }

  /// Merges [json] into [db]: a row is taken when it is new or its
  /// updatedAt is later than the local one, and marked dirty so the next
  /// sync shares it. Returns how many rows were applied.
  static Future<int> import(AppDatabase db, String json) async {
    final data = jsonDecode(json);
    if (data is! Map || data['format'] != format) {
      throw const FormatException('Không phải file sao lưu của Tick and Task');
    }
    final tables = data['tables'];
    if (tables is! Map) {
      throw const FormatException('File sao lưu không hợp lệ (thiếu tables)');
    }
    var applied = 0;
    await db.transaction(() async {
      for (final t in syncTables) {
        final info = db.allTables.firstWhere((i) => i.actualTableName == t.sql);
        final rawRows = tables[t.sheet];
        if (rawRows == null) continue;
        if (rawRows is! List) {
          throw FormatException('Bảng ${t.sheet} trong file sao lưu không hợp lệ');
        }
        for (final raw in rawRows) {
          if (raw is! Map) {
            throw FormatException(
              'Dữ liệu bảng ${t.sheet} trong file sao lưu không hợp lệ',
            );
          }
          final baseValues = <String, Object?>{
            for (final c in t.columns)
              c.sql:
                  raw[c.header] ??
                  (c.nullable ? null : (c.kind == ColumnKind.text ? '' : 0)),
          };
          final values = <String, Object?>{
            ...baseValues,
            ...?t.derive?.call(baseValues),
            'dirty': 1,
          };
          final local = await db
              .customSelect(
                'SELECT updated_at FROM ${t.sql} WHERE id = ?',
                variables: [Variable.withString(values['id']! as String)],
              )
              .getSingleOrNull();
          if (local != null &&
              local.read<int>('updated_at') >= (values['updated_at']! as int)) {
            continue;
          }
          final cols = values.keys.toList();
          await db.customUpdate(
            'INSERT INTO ${t.sql} (${cols.join(', ')}) '
            'VALUES (${List.filled(cols.length, '?').join(', ')}) '
            'ON CONFLICT(id) DO UPDATE SET '
            '${[for (final c in cols)
              if (c != 'id') '$c = excluded.$c'].join(', ')}',
            variables: [
              for (final c in cols)
                switch (values[c]) {
                  null => const Variable(null),
                  final int i => Variable.withInt(i),
                  final String s => Variable.withString(s),
                  final v => Variable.withString('$v'),
                },
            ],
            updates: {info},
          );
          applied++;
        }
      }
    });
    return applied;
  }
}
