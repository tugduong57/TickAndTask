import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'tables.dart';

export 'tables.dart';

part 'database.g.dart';

@DriftDatabase(
  tables: [
    Tasks,
    Projects,
    TaskGroups,
    TaskLinks,
    TaskImages,
    DeadlineChanges,
    TaskMessages,
    DayNotes,
    SyncStates,
    SyncRows,
    KeyValues,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  /// Opens `<name>.sqlite` in the app support directory.
  factory AppDatabase.named(String name) => AppDatabase(
    driftDatabase(
      name: name,
      native: const DriftNativeOptions(shareAcrossIsolates: true),
    ),
  );

  /// Schema versions 5-6 are retained as no-op upgrades to stay compatible
  /// with existing local SQLite databases without triggering downgrades.
  @override
  int get schemaVersion => 6;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(taskMessages);
        await customStatement(
          'CREATE INDEX IF NOT EXISTS messages_task ON task_messages (task_id)',
        );
      }
      if (from < 3) {
        await m.createTable(taskGroups);
        await m.addColumn(tasks, tasks.groupId);
        await _groupIndexes();
      }
      if (from < 4) {
        await m.createTable(dayNotes);
      }
    },
    onCreate: (m) async {
      await m.createAll();
      await customStatement(
        'CREATE INDEX IF NOT EXISTS tasks_deadline ON tasks (deadline_date)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS links_task ON task_links (task_id)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS images_task ON task_images (task_id)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS history_task ON deadline_changes (task_id)',
      );
      await customStatement(
        'CREATE INDEX IF NOT EXISTS messages_task ON task_messages (task_id)',
      );
      await _groupIndexes();
    },
  );

  Future<void> _groupIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS groups_project ON task_groups (project_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS tasks_group ON tasks (group_id)',
    );
  }

  Future<String?> readValue(String key) async {
    final row = await (select(
      keyValues,
    )..where((t) => t.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> writeValue(String key, String? value) async {
    if (value == null) {
      await (delete(keyValues)..where((t) => t.key.equals(key))).go();
    } else {
      await into(
        keyValues,
      ).insertOnConflictUpdate(KeyValue(key: key, value: value));
    }
  }

  Stream<String?> watchValue(String key) =>
      (select(keyValues)..where((t) => t.key.equals(key)))
          .watchSingleOrNull()
          .map((row) => row?.value);
}
