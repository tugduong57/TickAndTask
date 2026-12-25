import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/data/db/database.dart';
import 'package:tick_and_task/data/repository.dart';
import 'package:tick_and_task/data/settings.dart';
import 'package:tick_and_task/reminders/reminders.dart';

import '../helpers.dart';

void main() {
  final now = DateTime(2026, 11, 12, 9, 41);
  late AppDatabase db;
  late Repository repo;

  setUp(() {
    db = memoryDb();
    repo = Repository(db, clock: () => now);
  });
  tearDown(() => db.close());

  test(
    'Day before and on time; untimed Tasks at the configured hour',
    () async {
      await repo.createTask(
        title: 'Có giờ',
        deadlineDate: '2026-11-14',
        deadlineTime: '17:00',
      );
      await repo.createTask(title: 'Không giờ', deadlineDate: '2026-11-14');
      final plan = planReminders(
        await repo.watchTasks().first,
        const AppSettings(),
        now,
      );
      expect(plan.map((r) => (r.title, r.at)), [
        ('Không giờ', DateTime(2026, 11, 13, 8)),
        ('Có giờ', DateTime(2026, 11, 13, 17)),
        ('Không giờ', DateTime(2026, 11, 14, 8)),
        ('Có giờ', DateTime(2026, 11, 14, 17)),
      ]);
    },
  );

  test('Closed, Không hạn and past reminders are skipped', () async {
    final done = await repo.createTask(
      title: 'Xong',
      deadlineDate: '2026-11-14',
    );
    await repo.setStatus([done], TaskStatus.success);
    await repo.createTask(title: 'Không hạn');
    await repo.createTask(
      title: 'Sắp tới',
      deadlineDate: '2026-11-12',
      deadlineTime: '18:00',
    );
    final plan = planReminders(
      await repo.watchTasks().first,
      const AppSettings(digestEnabled: false),
      now,
    );
    expect(plan.map((r) => r.body), ['Đến hạn 18:00']);
  });

  test('Settings turn each reminder off', () async {
    await repo.createTask(title: 'A', deadlineDate: '2026-11-14');
    final plan = planReminders(
      await repo.watchTasks().first,
      const AppSettings(remindDayBefore: false, digestEnabled: false),
      now,
    );
    expect(plan, hasLength(1));
  });

  test('Notification ids are stable and distinct per slot', () {
    expect(reminderId('abc', 0), reminderId('abc', 0));
    expect(reminderId('abc', 0), isNot(reminderId('abc', 1)));
    expect(reminderId('abc', 1), lessThan(1 << 31));
  });

  test(
    'Bản tin sáng runs alongside Trước 1 ngày, only with something due',
    () async {
      await repo.createTask(title: 'Trễ', deadlineDate: '2026-11-10');
      await repo.createTask(title: 'Mai', deadlineDate: '2026-11-13');
      final plan = planReminders(
        await repo.watchTasks().first,
        const AppSettings(),
        now,
      );
      final digests = plan.where((r) => r.kind == ReminderKind.digest).toList();
      // Today's 08:00 has passed; tomorrow's goes out.
      expect(digests.map((r) => (r.at, r.title)), [
        (DateTime(2026, 11, 13, 8), 'Hôm nay 1 việc · 1 quá hạn'),
      ]);
      expect(digests.single.taskId, digestPayload);
      // Per-Task reminders are still there.
      expect(plan.where((r) => r.title == 'Mai'), isNotEmpty);
    },
  );

  test('Messages follow the Deadline; closed Tasks send nothing', () async {
    final id = await repo.createTask(
      title: 'Ký hợp đồng',
      deadlineDate: '2026-11-13',
      deadlineTime: '15:00',
    );
    await repo.addMessage(
      id,
      body: 'Mang con dấu',
      mode: MessageMode.deadline,
      offsetMinutes: -120,
    );
    await repo.addMessage(
      id,
      body: 'Gửi bản scan',
      mode: MessageMode.at,
      at: DateTime(2026, 11, 14, 9),
    );
    List<PlannedReminder> messages() => planReminders(
      tasksNow,
      const AppSettings(digestEnabled: false),
      now,
      messages: messagesNow,
    ).where((r) => r.kind == ReminderKind.message).toList();

    tasksNow = await repo.watchTasks().first;
    messagesNow = await repo.watchAllMessages().first;
    expect(messages().map((r) => (r.title, r.at)), [
      ('Mang con dấu', DateTime(2026, 11, 13, 13)),
      ('Gửi bản scan', DateTime(2026, 11, 14, 9)),
    ]);

    // Moving the Deadline moves the relative message, not the fixed one.
    await repo.changeDeadline([id], '2026-11-20', '10:00');
    tasksNow = await repo.watchTasks().first;
    expect(messages().map((r) => r.at), [
      DateTime(2026, 11, 14, 9),
      DateTime(2026, 11, 20, 8),
    ]);

    await repo.setStatus([id], TaskStatus.success);
    tasksNow = await repo.watchTasks().first;
    expect(messages(), isEmpty);
  });

  test('Dời 1 giờ moves from the later of now and the Deadline', () async {
    final id = await repo.createTask(
      title: 'A',
      deadlineDate: '2026-11-12',
      deadlineTime: '17:00',
    );
    final t = (await repo.getTask(id))!;
    expect(movedDeadline(t, actionHour, now), ('2026-11-12', '18:00'));
    // Pressed after the Deadline: an hour from now.
    expect(movedDeadline(t, actionHour, DateTime(2026, 11, 12, 23, 30)), (
      '2026-11-13',
      '00:30',
    ));
    expect(movedDeadline(t, actionTomorrow, now), ('2026-11-13', '17:00'));
  });
}

List<Task> tasksNow = [];
List<TaskMessage> messagesNow = [];
