import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/data/db/database.dart';
import 'package:tick_and_task/data/repository.dart';
import 'package:tick_and_task/sync/sheet_gateway.dart';
import 'package:tick_and_task/sync/sheet_schema.dart';
import 'package:tick_and_task/sync/sync_engine.dart';

import '../helpers.dart';
import 'fake_sheet.dart';

/// One device: its own database, repository and engine.
class Device {
  Device(FakeSheet sheet, this.clock) : db = memoryDb() {
    repo = Repository(db, clock: clock.call);
    engine = SyncEngine(db, sheet);
  }

  final AppDatabase db;
  final FakeClock clock;
  late final Repository repo;
  late final SyncEngine engine;

  Future<SyncReport> sync() => engine.run();

  Future<Task?> task(String id) => repo.getTask(id);
}

void main() {
  late FakeSheet sheet;
  late FakeClock clock;
  late Device a;
  late Device b;

  setUp(() {
    sheet = FakeSheet();
    clock = FakeClock(DateTime(2026, 11, 12, 9));
    a = Device(sheet, clock);
    b = Device(sheet, clock);
  });

  tearDown(() async {
    await a.db.close();
    await b.db.close();
  });

  test('A Task made on one device reaches the other', () async {
    final p = await a.repo.createProject('Công ty', 0xFF1E66D0);
    final id = await a.repo.createTask(
      title: 'Nộp báo cáo tuần',
      deadlineDate: '2026-11-12',
      deadlineTime: '17:00',
      projectId: p,
    );
    await a.repo.addLink(id, 'https://drive.google.com/report');
    await a.repo.setNote(
      id,
      '[{"insert":"Gửi trước 17h\\n"}]',
      'Gửi trước 17h',
    );
    await a.sync();

    final report = await b.sync();
    expect(report.pulled, 3);
    final t = (await b.task(id))!;
    expect(t.title, 'Nộp báo cáo tuần');
    expect(t.deadlineTime, '17:00');
    expect(t.projectId, p);
    expect(t.noteText, 'Gửi trước 17h', reason: 'derived locally on pull');
    expect(t.dirty, isFalse);
    expect(await b.repo.watchLinks(id).first, hasLength(1));
  });

  test('Groups and a Task\'s Group reach the other device', () async {
    final p = await a.repo.createProject('Công ty', 0xFF1E66D0);
    final g = await a.repo.createGroup(p, 'Báo cáo', 0xFFD9571C);
    final id = await a.repo.createTask(title: 'A', projectId: p, groupId: g);
    await a.sync();
    expect(sheet.rowsOf(groupsTable), hasLength(1));
    await b.sync();
    final groups = await b.repo.watchGroups().first;
    expect(groups.single.name, 'Báo cáo');
    expect(groups.single.color, 0xFFD9571C);
    expect((await b.task(id))!.groupId, g);

    // B renames and recolors; A sees it.
    clock.advance(const Duration(minutes: 1));
    await b.repo.updateGroup(g, name: 'Báo cáo tuần', color: 0xFFC62828);
    await b.sync();
    await a.sync();
    final onA = (await a.repo.getGroup(g))!;
    expect(onA.name, 'Báo cáo tuần');
    expect(onA.color, 0xFFC62828);

    // A deletes the Group; on B the Task stays in the Project.
    clock.advance(const Duration(minutes: 1));
    await a.repo.deleteGroup(g);
    await a.sync();
    await b.sync();
    expect(await b.repo.watchGroups().first, isEmpty);
    final t = (await b.task(id))!;
    expect(t.projectId, p);
    expect(t.groupId, isNull);
  });

  test('Sync with nothing changed costs one read', () async {
    await a.repo.createTask(title: 'A');
    await a.sync();
    await a.sync(); // pulls back its own revision once
    sheet.requests = 0;
    final report = await a.sync();
    expect(sheet.requests, 1);
    expect(report.changedTabs, isEmpty);
  });

  test('Only changed tabs and rows are read', () async {
    for (var i = 0; i < 20; i++) {
      await a.repo.createTask(title: 'Task $i');
    }
    await a.repo.createProject('P', 1);
    await a.sync();
    await b.sync();

    final tasks = await a.repo.watchTasks().first;
    clock.advance(const Duration(minutes: 1));
    await a.repo.setTitle(tasks.first.id, 'Đổi tên');
    await a.sync();

    sheet.requests = 0;
    final report = await b.sync();
    expect(report.changedTabs, {'Tasks'});
    expect(report.pulled, 1, reason: 'only the edited row is applied');
    expect(sheet.requests, 3, reason: 'Meta + index + rows');
    expect((await b.task(tasks.first.id))!.title, 'Đổi tên');
  });

  test('Edits update rows in place instead of appending', () async {
    final id = await a.repo.createTask(title: 'A');
    await a.sync();
    clock.advance(const Duration(minutes: 1));
    await a.repo.setTitle(id, 'B');
    await a.sync();
    expect(sheet.rowsOf(tasksTable), hasLength(1));
    expect(sheet.rowsOf(tasksTable).single[1], 'B');
  });

  test('Later edit wins when both devices edit the same Task', () async {
    final id = await a.repo.createTask(title: 'Gốc');
    await a.sync();
    await b.sync();

    clock.advance(const Duration(minutes: 1));
    await a.repo.setTitle(id, 'Sửa trên A');
    clock.advance(const Duration(minutes: 1));
    await b.repo.setTitle(id, 'Sửa trên B (sau)');

    await b.sync();
    await a.sync();
    await b.sync();
    expect((await a.task(id))!.title, 'Sửa trên B (sau)');
    expect((await b.task(id))!.title, 'Sửa trên B (sau)');
  });

  test('Older remote edit does not overwrite and is pushed back', () async {
    final id = await a.repo.createTask(title: 'Gốc');
    await a.sync();
    await b.sync();

    clock.advance(const Duration(minutes: 1));
    await b.repo.setTitle(id, 'B sửa trước');
    clock.advance(const Duration(minutes: 1));
    await a.repo.setTitle(id, 'A sửa sau');
    await b.sync(); // B pushes the older edit
    await a.sync(); // A keeps its newer one and pushes it
    await b.sync();
    expect((await b.task(id))!.title, 'A sửa sau');
    expect(sheet.rowsOf(tasksTable).single[1], 'A sửa sau');
  });

  test('Deletes propagate as deletedAt, rows stay in the Sheet', () async {
    final id = await a.repo.createTask(title: 'A');
    await a.sync();
    await b.sync();
    clock.advance(const Duration(minutes: 1));
    await a.repo.deleteTasks([id]);
    await a.sync();
    await b.sync();
    expect(await b.repo.watchTasks().first, isEmpty);
    expect(sheet.rowsOf(tasksTable), hasLength(1));
  });

  test('Both devices adding at once keeps both Tasks', () async {
    await a.repo.createTask(title: 'Từ A');
    await b.repo.createTask(title: 'Từ B');
    await a.sync();
    await b.sync();
    await a.sync();
    expect((await a.repo.watchTasks().first).map((t) => t.title).toSet(), {
      'Từ A',
      'Từ B',
    });
    expect((await b.repo.watchTasks().first).map((t) => t.title).toSet(), {
      'Từ A',
      'Từ B',
    });
  });

  test('A failed push is retried without duplicating rows', () async {
    await a.repo.createTask(title: 'A');
    sheet.failBeforeMeta = true;
    await expectLater(a.sync(), throwsA(isA<SyncOfflineException>()));
    sheet.failBeforeMeta = false;
    await a.sync();
    expect(sheet.rowsOf(tasksTable), hasLength(1));
    await b.sync();
    expect(await b.repo.watchTasks().first, hasLength(1));
  });

  test('An edit made during a push stays dirty', () async {
    final id = await a.repo.createTask(title: 'A');
    await a.sync();
    clock.advance(const Duration(minutes: 1));
    await a.repo.setTitle(id, 'B');
    expect((await a.task(id))!.dirty, isTrue);
  });

  test('Timestamps are written as ISO 8601 and read back exactly', () async {
    final id = await a.repo.createTask(title: 'A');
    await a.sync();
    final row = sheet.rowsOf(tasksTable).single;
    final updatedAt =
        row[tasksTable.columns.indexWhere((c) => c.header == 'updatedAt')];
    expect(updatedAt, isA<String>());
    expect(DateTime.parse(updatedAt as String).isUtc, isTrue);
    await b.sync();
    expect((await b.task(id))!.updatedAt, (await a.task(id))!.updatedAt);
  });

  test('Scheduled messages sync to the other device', () async {
    final id = await a.repo.createTask(title: 'A', deadlineDate: '2026-11-13');
    await a.repo.addMessage(
      id,
      body: 'Nhớ mang laptop',
      mode: MessageMode.deadline,
      offsetMinutes: -60,
    );
    await a.sync();
    await b.sync();
    final got = await b.repo.watchMessages(id).first;
    expect(got.single.body, 'Nhớ mang laptop');
    expect(got.single.offsetMinutes, -60);
    expect(got.single.mode, MessageMode.deadline);
    expect(sheet.revs['Messages'], greaterThan(0));
  });

  test('Messenger chat notes, pin state, and activity logs sync 2-way', () async {
    final id = await a.repo.createTask(title: 'A', deadlineDate: '2026-11-13');
    final chatId = await a.repo.addChatMessage(
      id,
      'Đã chốt số liệu với phòng kế toán',
      pinned: true,
    );
    await a.repo.addLogMessage(id, 'Đã đánh dấu Success');
    await a.sync();
    await b.sync();

    final onB = await b.repo.watchMessages(id).first;
    expect(onB, hasLength(2));
    final chatOnB = onB.firstWhere((m) => m.id == chatId);
    expect(chatOnB.mode, MessageMode.chat);
    expect(chatOnB.offsetMinutes, 1, reason: 'pinned state syncs via offsetMinutes');
    final logOnB = onB.firstWhere((m) => m.id != chatId);
    expect(logOnB.mode, MessageMode.log);
    expect(logOnB.body, 'Đã đánh dấu Success');

    // B unpins the chat message and replies with a new chat note; A receives both.
    clock.advance(const Duration(minutes: 1));
    await b.repo.togglePinMessage(chatId, false);
    await b.repo.addChatMessage(id, 'Đã gửi mail cho sếp');
    await b.sync();
    await a.sync();

    final onA = await a.repo.watchMessages(id).first;
    expect(onA, hasLength(3));
    expect(onA.firstWhere((m) => m.id == chatId).offsetMinutes, 0);
    expect(onA.map((m) => m.body), contains('Đã gửi mail cho sếp'));
  });

  test('After its own push, a device skips reading its own rows', () async {
    await a.repo.createTask(title: 'A');
    await a.sync();
    sheet.requests = 0;
    await a.sync();
    expect(sheet.requests, 2, reason: 'Meta + index, no row read');
  });

  test('A row too long for a Sheet cell stays local and is reported', () async {
    final id = await a.repo.createTask(title: 'A');
    final long = 'x' * (SyncEngine.cellLimit + 1);
    await a.repo.setNote(id, long, long);
    await a.repo.createTask(title: 'B');
    final report = await a.sync();
    expect(report.tooLong.single, ('Tasks', id));
    expect(sheet.rowsOf(tasksTable).map((r) => r[1]), ['B']);
    expect((await a.task(id))!.dirty, isTrue);
  });

  test(
    'Old deletions are purged: Drive files, local rows, Sheet rows',
    () async {
      final id = await a.repo.createTask(title: 'Cũ');
      final image = await a.repo.addImage(
        id,
        id: 'img1',
        localPath: '/nonexistent/img1.jpg',
        width: 1,
        height: 1,
      );
      await a.db.customStatement(
        "UPDATE task_images SET drive_file_id = 'drive-x' WHERE id = '$image'",
      );
      await a.repo.deleteTasks([id]);
      await a.sync(); // push the deletion
      expect(sheet.rowsOf(tasksTable).single[0], id);

      // 100 days later.
      final later = clock().add(const Duration(days: 100));
      final report = await a.engine.run(now: later);
      expect(report.purged, greaterThanOrEqualTo(2));
      expect(sheet.trashed, ['drive-x']);
      expect(await a.task(id), isNull);
      expect(sheet.rowsOf(tasksTable).single, isEmpty, reason: 'blanked');

      // The other device ignores the blanked row.
      await b.sync();
      expect(await b.repo.watchTasks().first, isEmpty);
    },
  );
}
