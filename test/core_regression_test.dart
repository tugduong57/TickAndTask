import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/data/accounts.dart';
import 'package:tick_and_task/data/backup.dart';
import 'package:tick_and_task/data/db/database.dart';
import 'package:tick_and_task/data/repository.dart';
import 'package:tick_and_task/features/projects/projects_pane.dart';
import 'package:tick_and_task/state/providers.dart' hide Value;
import 'package:tick_and_task/sync/sheet_schema.dart';
import 'package:tick_and_task/sync/sync_engine.dart';

import 'app_harness.dart';
import 'helpers.dart';
import 'sync/fake_sheet.dart';

void main() {
  testWidgets(
    'Repeatedly cycling navigation tabs keeps phone NavigationBar intact',
    (tester) async {
      final app = await pumpApp(tester, size: const Size(400, 860));
      expect(AppTab.values.length, 5);
      final nav = find.byType(NavigationBar);
      const sequence = [
        'Hôm nay',
        'Lịch',
        'Task',
        'Project',
        'Hôm nay',
        'Lịch',
        'Task',
        'Project',
      ];
      for (final label in sequence) {
        await tester.tap(find.descendant(of: nav, matching: find.text(label)));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(app.container.read(tabProvider), AppTab.projects);
      expect(find.byType(ProjectsPane), findsOneWidget);
      await unmount(tester, app);
    },
  );

  testWidgets(
    'Repeatedly cycling navigation tabs keeps desktop NavigationRail intact',
    (tester) async {
      final app = await pumpApp(tester, size: const Size(1400, 860));
      final rail = find.byType(NavigationRail);
      const sequence = [
        'Hôm nay',
        'Lịch',
        'Task',
        'Project',
        'Hôm nay',
        'Lịch',
        'Task',
        'Project',
      ];
      for (final label in sequence) {
        await tester.tap(find.descendant(of: rail, matching: find.text(label)));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(app.container.read(tabProvider), AppTab.projects);
      expect(find.byType(ProjectsPane), findsOneWidget);
      await unmount(tester, app);
    },
  );

  test('Sync schema and fresh SQLite database match all core tables', () async {
    const expectedSheets = [
      'Projects',
      'Groups',
      'Tasks',
      'Links',
      'Images',
      'DeadlineHistory',
      'Messages',
      'DayNotes',
    ];
    expect(syncTables.map((t) => t.sheet).toList(), expectedSheets);

    final meta = initialMeta();
    expect(meta.length, 10);
    expect(meta[0], ['key', 'value']);
    expect(meta[1], ['schemaVersion', schemaVersion]);
    for (final t in syncTables) {
      expect(meta[t.metaRow - 1], ['rev:${t.sheet}', 0]);
    }

    final db = memoryDb();
    addTearDown(db.close);
    final versionRow = await db.customSelect('PRAGMA user_version').getSingle();
    expect(versionRow.read<int>('user_version'), 6);

    final tables = {
      for (final r in await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            "AND name NOT LIKE 'sqlite_%'",
          )
          .get())
        r.read<String>('name'),
    };
    expect(tables, {
      'tasks',
      'projects',
      'task_groups',
      'task_links',
      'task_images',
      'deadline_changes',
      'task_messages',
      'day_notes',
      'sync_states',
      'sync_rows',
      'key_values',
    });

    final indexes = {
      for (final r in await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'index' "
            "AND name NOT LIKE 'sqlite_%'",
          )
          .get())
        r.read<String>('name'),
    };
    expect(indexes, {
      'tasks_deadline',
      'links_task',
      'images_task',
      'history_task',
      'messages_task',
      'groups_project',
      'tasks_group',
    });

    for (final t in syncTables) {
      final cols = {
        for (final r in await db.customSelect('PRAGMA table_info(${t.sql})').get())
          r.read<String>('name'),
      };
      for (final c in t.columns) {
        expect(cols, contains(c.sql), reason: '${t.sql}.${c.sql}');
      }
    }
  });

  test('Database upgrades cleanly from v1 to v6 and preserves tasks', () async {
    final db = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute('''
            CREATE TABLE projects (
              id TEXT NOT NULL PRIMARY KEY,
              name TEXT NOT NULL,
              color INTEGER NOT NULL,
              archived_at INTEGER NULL,
              updated_at INTEGER NOT NULL,
              deleted_at INTEGER NULL,
              dirty INTEGER NOT NULL DEFAULT 1
            );
            CREATE TABLE tasks (
              id TEXT NOT NULL PRIMARY KEY,
              title TEXT NOT NULL,
              project_id TEXT NULL,
              deadline_date TEXT NULL,
              deadline_time TEXT NULL,
              status TEXT NOT NULL DEFAULT 'open',
              status_at INTEGER NULL,
              note TEXT NOT NULL DEFAULT '',
              note_text TEXT NOT NULL DEFAULT '',
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL,
              deleted_at INTEGER NULL,
              dirty INTEGER NOT NULL DEFAULT 1
            );
            CREATE TABLE task_links (
              id TEXT NOT NULL PRIMARY KEY,
              task_id TEXT NOT NULL,
              url TEXT NOT NULL,
              title TEXT NULL,
              sort_order INTEGER NOT NULL DEFAULT 0,
              updated_at INTEGER NOT NULL,
              deleted_at INTEGER NULL,
              dirty INTEGER NOT NULL DEFAULT 1
            );
            CREATE TABLE task_images (
              id TEXT NOT NULL PRIMARY KEY,
              task_id TEXT NOT NULL,
              drive_file_id TEXT NULL,
              local_path TEXT NULL,
              width INTEGER NOT NULL DEFAULT 0,
              height INTEGER NOT NULL DEFAULT 0,
              sort_order INTEGER NOT NULL DEFAULT 0,
              updated_at INTEGER NOT NULL,
              deleted_at INTEGER NULL,
              dirty INTEGER NOT NULL DEFAULT 1
            );
            CREATE TABLE deadline_changes (
              id TEXT NOT NULL PRIMARY KEY,
              task_id TEXT NOT NULL,
              old_deadline TEXT NULL,
              new_deadline TEXT NULL,
              changed_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL,
              deleted_at INTEGER NULL,
              dirty INTEGER NOT NULL DEFAULT 1
            );
            CREATE TABLE sync_states (
              sync_table TEXT NOT NULL PRIMARY KEY,
              pulled_rev INTEGER NOT NULL DEFAULT 0
            );
            CREATE TABLE sync_rows (
              sync_table TEXT NOT NULL,
              id TEXT NOT NULL,
              row_number INTEGER NOT NULL,
              PRIMARY KEY (sync_table, id)
            );
            CREATE TABLE key_values (
              key TEXT NOT NULL PRIMARY KEY,
              value TEXT NOT NULL
            );
            INSERT INTO tasks (id, title, created_at, updated_at)
            VALUES ('legacy-t1', 'Legacy v1 task', 1000, 1000);
            PRAGMA user_version = 1;
          ''');
        },
      ),
    );
    addTearDown(db.close);

    final repo = Repository(db, clock: () => DateTime(2026, 12, 25, 9, 0));
    final existing = await repo.getTask('legacy-t1');
    expect(existing, isNotNull);
    expect(existing!.title, 'Legacy v1 task');
    expect(existing.groupId, isNull);

    await repo.setDayNote('2026-12-25', 'Upgraded note', 0xFF1565C0);
    expect((await repo.watchDayNotes().first).single.body, 'Upgraded note');

    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), 6);
  });

  test(
    'Backup round-trips all 8 tables, ignores unknown keys, and rejects malformed tables',
    () async {
      final clock = FakeClock(DateTime(2026, 12, 25, 10, 0));
      final a = memoryDb(), b = memoryDb();
      addTearDown(a.close);
      addTearDown(b.close);
      final repoA = Repository(a, clock: clock.call);

      final projId = await repoA.createProject('Công ty', 0xFF1565C0);
      final grpId = await repoA.createGroup(projId, 'Báo cáo', 0xFFE35000);
      final taskId = await repoA.createTask(
        title: 'Hoàn thiện phát hành',
        projectId: projId,
        groupId: grpId,
        deadlineDate: '2026-12-26',
        deadlineTime: '17:00',
      );
      await repoA.setNote(taskId, '[{"insert":"Kiểm tra checklist\\n"}]', 'Kiểm tra checklist');
      await repoA.addLink(taskId, 'https://example.com', title: 'Example');
      await repoA.addImage(
        taskId,
        id: 'img-1',
        localPath: '/tmp/sample.jpg',
        width: 800,
        height: 600,
      );
      clock.advance(const Duration(minutes: 5));
      await repoA.changeDeadline([taskId], '2026-12-27', '18:00');
      await repoA.addMessage(
        taskId,
        body: 'Nhắn nhóm kiểm tra',
        mode: MessageMode.chat,
      );
      await repoA.setDayNote('2026-12-26', 'Ngày phát hành', 0xFF2E7D32);

      // Soft-deleted tombstone should also round-trip.
      final deletedId = await repoA.createTask(title: 'Task đã xóa');
      await repoA.deleteTasks([deletedId]);

      final exported = await Backup.export(a, clock.now);
      final decoded = jsonDecode(exported) as Map<String, Object?>;
      final tables = decoded['tables']! as Map<String, Object?>;
      expect(tables.keys.toSet(), {
        'Projects',
        'Groups',
        'Tasks',
        'Links',
        'Images',
        'DeadlineHistory',
        'Messages',
        'DayNotes',
      });

      // Unknown extra table keys in JSON are safely ignored.
      tables['UnknownExtraTab'] = [
        {'id': 'x1', 'payload': 'ignored'},
      ];
      final applied = await Backup.import(b, jsonEncode(decoded));
      expect(applied, greaterThanOrEqualTo(9));

      final repoB = Repository(b, clock: clock.call);
      expect((await repoB.watchProjects().first).single.id, projId);
      expect((await repoB.watchGroups().first).single.id, grpId);
      expect((await repoB.watchTasks().first).single.id, taskId);
      expect((await repoB.getTask(deletedId))!.deletedAt, isNotNull);
      expect((await repoB.watchLinks(taskId).first).single.url, 'https://example.com');
      expect((await repoB.watchImages(taskId).first).single.width, 800);
      expect((await repoB.watchHistory(taskId).first).single.newDeadline, '2026-12-27 18:00');
      expect((await repoB.watchMessages(taskId).first).single.body, 'Nhắn nhóm kiểm tra');
      expect((await repoB.watchDayNotes().first).single.body, 'Ngày phát hành');

      // Malformed backup shapes throw FormatException cleanly.
      for (final bad in [
        '{"format":"tick_and_task.backup"}',
        '{"format":"tick_and_task.backup","tables":[]}',
        '{"format":"tick_and_task.backup","tables":{"Tasks":"not-a-list"}}',
        '{"format":"tick_and_task.backup","tables":{"Tasks":["not-a-map"]}}',
      ]) {
        await expectLater(
          () => Backup.import(b, bad),
          throwsA(isA<FormatException>()),
        );
      }
    },
  );

  test(
    'Accounts.copyAll copies all 8 tables dirty, clears driveFileId, and isolates sync metadata',
    () async {
      final now = DateTime(2026, 12, 25, 11, 0);
      final from = memoryDb(), to = memoryDb();
      addTearDown(from.close);
      addTearDown(to.close);
      final repoFrom = Repository(from, clock: () => now);

      final projId = await repoFrom.createProject('Cá nhân', 0xFF1565C0);
      final grpId = await repoFrom.createGroup(projId, 'Học tập', 0xFF2E7D32);
      final taskId = await repoFrom.createTask(
        title: 'Đọc tài liệu Flutter',
        projectId: projId,
        groupId: grpId,
        deadlineDate: '2026-12-26',
      );
      await repoFrom.addLink(taskId, 'https://flutter.dev');
      final imgId = await repoFrom.addImage(
        taskId,
        id: 'img-2',
        localPath: '/tmp/flutter.jpg',
        width: 400,
        height: 300,
      );
      await (from.update(from.taskImages)..where((i) => i.id.equals(imgId)))
          .write(const TaskImagesCompanion(driveFileId: Value('old-drive-id')));
      await repoFrom.changeDeadline([taskId], '2026-12-28', null);
      await repoFrom.addMessage(taskId, body: 'Ghi chú', mode: MessageMode.chat);
      await repoFrom.setDayNote('2026-12-26', 'Ôn tập', 0xFFE35000);

      // Mark source rows clean and seed local sync metadata that must not copy.
      for (final t in syncTables) {
        await from.customStatement('UPDATE ${t.sql} SET dirty = 0');
      }
      await from.writeValue('spreadsheetId', 'sheet-123');
      await from
          .into(from.syncStates)
          .insert(const SyncState(syncTable: 'Tasks', pulledRev: 4));

      await Accounts.copyAll(from, to);

      final repoTo = Repository(to, clock: () => now);
      expect(await repoTo.watchDirtyCount().first, greaterThanOrEqualTo(8));
      final copiedImg = (await repoTo.watchImages(taskId).first).single;
      expect(copiedImg.driveFileId, isNull);
      expect(copiedImg.localPath, '/tmp/flutter.jpg');
      expect(await to.readValue('spreadsheetId'), isNull);
      expect(await to.select(to.syncStates).get(), isEmpty);
    },
  );

  test(
    'SyncEngine syncs DayNotes and DeadlineHistory 2-way and ignores unknown remote tabs',
    () async {
      final sheet = FakeSheet();
      sheet.revs['UnknownRemoteTab'] = 7;

      final clock = FakeClock(DateTime(2026, 12, 25, 12, 0));
      final dbA = memoryDb(), dbB = memoryDb();
      addTearDown(dbA.close);
      addTearDown(dbB.close);
      final repoA = Repository(dbA, clock: clock.call);
      final repoB = Repository(dbB, clock: clock.call);
      final engineA = SyncEngine(dbA, sheet);
      final engineB = SyncEngine(dbB, sheet);

      final taskId = await repoA.createTask(
        title: 'Đồng bộ lịch sử',
        deadlineDate: '2026-12-26',
      );
      clock.advance(const Duration(minutes: 10));
      await repoA.changeDeadline([taskId], '2026-12-29', '10:30');
      await repoA.setDayNote('2026-12-29', 'Họp cuối năm', 0xFF1565C0);

      await engineA.run(now: clock.now);
      await engineB.run(now: clock.now);

      expect(
        (await repoB.watchHistory(taskId).first).single.newDeadline,
        '2026-12-29 10:30',
      );
      expect(
        (await repoB.watchDayNotes().first).single.body,
        'Họp cuối năm',
      );

      // No changes on either side: still costs only 1 read despite unknown tab in Meta.
      final before = sheet.requests;
      await engineB.run(now: clock.now);
      expect(sheet.requests - before, 1);
    },
  );
}
