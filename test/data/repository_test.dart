import 'package:flutter_test/flutter_test.dart';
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

  test('Task without time is overdue only after its day ends', () async {
    final id = await repo.createTask(title: 'A', deadlineDate: '2026-11-12');
    final t = await task(id);
    expect(t.isOverdue(DateTime(2026, 11, 12, 23, 59)), isFalse);
    expect(t.isOverdue(DateTime(2026, 11, 13, 0, 0)), isTrue);
  });

  test('Closed Task is never overdue', () async {
    final id = await repo.createTask(title: 'A', deadlineDate: '2026-11-01');
    await repo.setStatus([id], TaskStatus.failed);
    expect((await task(id)).isOverdue(clock()), isFalse);
  });

  test('Every Deadline move is recorded, including Không hạn', () async {
    final id = await repo.createTask(title: 'A', deadlineDate: '2026-11-12');
    await repo.changeDeadline([id], '2026-11-13', '17:00');
    clock.advance(const Duration(minutes: 1));
    await repo.changeDeadline([id], null, null);
    await repo.changeDeadline([id], null, null); // no change, no history
    final history = await repo.watchHistory(id).first;
    expect(history.map((h) => (h.oldDeadline, h.newDeadline)), [
      ('2026-11-13 17:00', null),
      ('2026-11-12', '2026-11-13 17:00'),
    ]);
    expect((await repo.watchExtras().first)[id]!.moves, 2);
  });

  test('Undo of a Deadline move restores the day and drops history', () async {
    final id = await repo.createTask(title: 'A', deadlineDate: '2026-11-12');
    final undo = await repo.changeDeadline([id], '2026-11-20', null);
    await undo();
    expect((await task(id)).deadlineDate, '2026-11-12');
    expect(await repo.watchHistory(id).first, isEmpty);
  });

  test('Deleting a Project moves its Tasks to Không thuộc Project', () async {
    final p = await repo.createProject('Công ty', 0xFF1E66D0);
    final id = await repo.createTask(title: 'A', projectId: p);
    final undo = await repo.deleteProject(p);
    expect((await task(id)).projectId, isNull);
    expect(await repo.watchProjects().first, isEmpty);
    await undo();
    expect((await task(id)).projectId, p);
    expect(await repo.watchProjects().first, hasLength(1));
  });

  test(
    'Deleting a Task soft-deletes its links; undo brings them back',
    () async {
      final id = await repo.createTask(title: 'A');
      await repo.addLink(id, 'https://example.com');
      final undo = await repo.deleteTasks([id]);
      expect((await task(id)).deletedAt, isNotNull);
      expect(await repo.watchLinks(id).first, isEmpty);
      await undo();
      expect((await task(id)).deletedAt, isNull);
      expect(await repo.watchLinks(id).first, hasLength(1));
    },
  );

  test('Duplicate copies content as a new open Task without history', () async {
    final id = await repo.createTask(title: 'A', deadlineDate: '2026-11-12');
    await repo.addLink(id, 'https://example.com', title: 'Ex');
    await repo.changeDeadline([id], '2026-11-14', null);
    await repo.setStatus([id], TaskStatus.success);
    final copy = (await repo.duplicateTask(id))!;
    final t = await task(copy);
    expect(t.status, TaskStatus.open);
    expect(t.deadlineDate, '2026-11-14');
    expect(await repo.watchLinks(copy).first, hasLength(1));
    expect(await repo.watchHistory(copy).first, isEmpty);
  });

  test('List order: overdue oldest first, then by time, then closed', () async {
    final now = clock();
    final closed = await repo.createTask(
      title: 'closed',
      deadlineDate: '2026-11-12',
    );
    await repo.setStatus([closed], TaskStatus.success);
    final noTime = await repo.createTask(
      title: 'noTime',
      deadlineDate: '2026-11-12',
    );
    final at17 = await repo.createTask(
      title: 'at17',
      deadlineDate: '2026-11-12',
      deadlineTime: '17:00',
    );
    final late2 = await repo.createTask(
      title: 'late2',
      deadlineDate: '2026-11-10',
    );
    final late6 = await repo.createTask(
      title: 'late6',
      deadlineDate: '2026-11-06',
    );
    final tasks = await repo.watchTasks().first
      ..sort((a, b) => compareForList(a, b, now));
    expect(tasks.map((t) => t.id), [late6, late2, at17, noTime, closed]);
  });

  test('Every write marks rows dirty with a fresh updatedAt', () async {
    final id = await repo.createTask(title: 'A');
    final created = await task(id);
    expect(created.dirty, isTrue);
    clock.advance(const Duration(minutes: 1));
    await repo.setTitle(id, 'B');
    expect((await task(id)).updatedAt, greaterThan(created.updatedAt));
    expect(await repo.watchDirtyCount().first, 1);
  });
}
