import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/data/accounts.dart';
import 'package:tick_and_task/data/backup.dart';
import 'package:tick_and_task/data/db/database.dart';
import 'package:tick_and_task/data/repository.dart';
import 'package:tick_and_task/domain/task_rules.dart';

import '../helpers.dart';

void main() {
  late AppDatabase db;
  late Repository repo;
  late FakeClock clock;

  setUp(() {
    db = memoryDb();
    clock = FakeClock(DateTime(2026, 11, 12, 9, 41));
    repo = Repository(db, clock: clock.call);
  });

  tearDown(() => db.close());

  Future<Task> task(String id) async => (await repo.getTask(id))!;
  Future<Map<String, ProjectGroup>> groups() async => {
    for (final g in await repo.watchGroups().first) g.id: g,
  };

  test('Groups keep their own color and the order they were made', () async {
    final p = await repo.createProject('Công ty', 0xFF1E66D0);
    final a = await repo.createGroup(p, ' Báo cáo ', 0xFFD9571C);
    final b = await repo.createGroup(p, 'Họp', 0xFF0F9AA8);
    final list = await repo.watchGroups().first;
    expect([for (final g in list) g.name], ['Báo cáo', 'Họp']);
    expect(list.first.color, 0xFFD9571C);
    expect(list.first.dirty, isTrue);

    await repo.reorderGroups([b, a]);
    expect([for (final g in await repo.watchGroups().first) g.id], [b, a]);

    await repo.updateGroup(a, name: 'Báo cáo tuần', color: 0xFFC62828);
    final g = (await repo.getGroup(a))!;
    expect(g.name, 'Báo cáo tuần');
    expect(g.color, 0xFFC62828);
  });

  test('A Task in a Group shows its Group; deleting the Group keeps the '
      'Task in the Project, and Undo puts it back', () async {
    final p = await repo.createProject('Công ty', 0xFF1E66D0);
    final g = await repo.createGroup(p, 'Báo cáo', 0xFFD9571C);
    final id = await repo.createTask(title: 'A', projectId: p, groupId: g);
    expect((await task(id)).groupId, g);

    final undo = await repo.deleteGroup(g);
    expect(await groups(), isEmpty);
    expect((await task(id)).projectId, p);
    expect((await task(id)).groupId, isNull);

    await undo();
    expect((await groups()).keys, [g]);
    expect((await task(id)).groupId, g);
  });

  test('Changing Project leaves the Group; staying keeps it', () async {
    final p = await repo.createProject('Công ty', 0xFF1E66D0);
    final q = await repo.createProject('Cá nhân', 0xFF2E9E5B);
    final g = await repo.createGroup(p, 'Báo cáo', 0xFFD9571C);
    final id = await repo.createTask(title: 'A', projectId: p, groupId: g);

    await repo.setProject([id], p);
    expect((await task(id)).groupId, g);
    final undo = await repo.setProject([id], q);
    expect((await task(id)).groupId, isNull);
    await undo();
    expect((await task(id)).groupId, g);

    await repo.setProjectGroup([id], null, g);
    expect((await task(id)).projectId, isNull);
    expect(
      (await task(id)).groupId,
      isNull,
      reason: 'no Group without Project',
    );
  });

  test('Deleting a Project deletes its Groups; Undo restores both', () async {
    final p = await repo.createProject('Công ty', 0xFF1E66D0);
    final g = await repo.createGroup(p, 'Báo cáo', 0xFFD9571C);
    final id = await repo.createTask(title: 'A', projectId: p, groupId: g);
    final undo = await repo.deleteProject(p);
    expect(await groups(), isEmpty);
    expect((await task(id)).projectId, isNull);
    await undo();
    expect((await groups()).keys, [g]);
    expect((await task(id)).groupId, g);
  });

  test('effectiveGroupId ignores a Group of another Project', () async {
    final p = await repo.createProject('Công ty', 0xFF1E66D0);
    final q = await repo.createProject('Cá nhân', 0xFF2E9E5B);
    final g = await repo.createGroup(p, 'Báo cáo', 0xFFD9571C);
    // As if two devices disagreed: the Task moved to q elsewhere, while
    // this one still has the Group of p.
    final id = await repo.createTask(title: 'A', projectId: q);
    await (db.update(
      db.tasks,
    )..where((t) => t.id.equals(id))).write(TasksCompanion(groupId: Value(g)));
    final t = await task(id);
    final gs = await groups();
    expect(effectiveGroupId(t, gs), isNull);
    expect(const NoGroup('x').matches(t, gs), isFalse);
    expect(NoGroup(q).matches(t, gs), isTrue);
    expect(OneGroup(p, g).matches(t, gs), isFalse);
  });

  test('Filters, labels and colors', () async {
    final p = await repo.createProject('Công ty', 0xFF1E66D0);
    final g = await repo.createGroup(p, 'Báo cáo', 0xFFD9571C);
    final inGroup = await task(
      await repo.createTask(title: 'A', projectId: p, groupId: g),
    );
    final loose = await task(await repo.createTask(title: 'B', projectId: p));
    final gs = await groups();
    final ps = {for (final x in await repo.watchProjects().first) x.id: x};

    expect(OneProject(p).matches(inGroup, gs), isTrue);
    expect(OneProject(p).matches(loose, gs), isTrue);
    expect(OneGroup(p, g).matches(inGroup, gs), isTrue);
    expect(OneGroup(p, g).matches(loose, gs), isFalse);
    expect(NoGroup(p).matches(loose, gs), isTrue);
    expect(NoGroup(p).matches(inGroup, gs), isFalse);
    expect(OneGroup(p, g).groupId, g);
    expect(OneGroup(p, g).projectId, p);

    expect(projectLabelOf(inGroup, ps, gs), 'Công ty › Báo cáo');
    expect(projectLabelOf(loose, ps, gs), 'Công ty');
    expect(projectColorOf(inGroup, ps, gs), 0xFFD9571C);
    expect(projectColorOf(loose, ps, gs), 0xFF1E66D0);
  });

  test('A new Group gets a color not yet used in its Project', () {
    const palette = [1, 2, 3, 4];
    expect(nextGroupColor(palette, 1, []), 2);
    expect(nextGroupColor(palette, 1, [2, 3]), 4);
    expect(nextGroupColor(palette, 1, [2, 3, 4]), palette[3 % 4]);
  });

  test('Groups count as unsynced changes', () async {
    final p = await repo.createProject('Công ty', 0xFF1E66D0);
    final before = await repo.watchDirtyCount().first;
    await repo.createGroup(p, 'Báo cáo', 0xFFD9571C);
    expect(await repo.watchDirtyCount().first, before + 1);
  });

  test('Backup and account copy carry Groups', () async {
    final p = await repo.createProject('Công ty', 0xFF1E66D0);
    final g = await repo.createGroup(p, 'Báo cáo', 0xFFD9571C);
    await repo.createTask(title: 'A', projectId: p, groupId: g);
    await repo.addMessage(
      (await repo.watchTasks().first).first.id,
      body: 'Nhắc',
      mode: MessageMode.deadline,
    );

    final json = await Backup.export(db, clock());
    final other = memoryDb();
    addTearDown(other.close);
    await Backup.import(other, json);
    final restored = await other.select(other.taskGroups).get();
    expect(restored.single.name, 'Báo cáo');
    expect((await other.select(other.tasks).get()).single.groupId, g);

    final copy = memoryDb();
    addTearDown(copy.close);
    await Accounts.copyAll(db, copy);
    expect(await copy.select(copy.taskGroups).get(), hasLength(1));
    expect(await copy.select(copy.taskMessages).get(), hasLength(1));
  });

  test('A backup made before Groups still imports', () async {
    const old =
        '{"format":"tick_and_task.backup","version":1,"tables":{"Tasks":'
        '[{"id":"t1","title":"A","projectId":null,"deadlineDate":null,'
        '"deadlineTime":null,"status":"open","statusAt":null,"note":"",'
        '"createdAt":1,"updatedAt":1,"deletedAt":null}]}}';
    expect(await Backup.import(db, old), 1);
    expect((await task('t1')).groupId, isNull);
  });

  test('Upgrading a schema 2 database keeps Tasks and adds Groups', () async {
    final raw = NativeDatabase.memory(
      setup: (d) {
        // The tables a version-2 database has that matter here.
        d.execute('''
          CREATE TABLE tasks (id TEXT NOT NULL PRIMARY KEY, title TEXT NOT NULL,
            project_id TEXT, deadline_date TEXT, deadline_time TEXT,
            status TEXT NOT NULL, status_at INTEGER,
            note TEXT NOT NULL DEFAULT '', note_text TEXT NOT NULL DEFAULT '',
            created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL,
            deleted_at INTEGER, dirty INTEGER NOT NULL DEFAULT 1)''');
        d.execute(
          'INSERT INTO tasks (id, title, status, created_at, updated_at) '
          "VALUES ('t1', 'Cũ', 'open', 1, 1)",
        );
        d.execute('PRAGMA user_version = 2');
      },
    );
    final upgraded = AppDatabase(raw);
    addTearDown(upgraded.close);
    final rows = await upgraded.select(upgraded.tasks).get();
    expect(rows.single.title, 'Cũ');
    expect(rows.single.groupId, isNull);
    expect(await upgraded.select(upgraded.taskGroups).get(), isEmpty);
  });
}
