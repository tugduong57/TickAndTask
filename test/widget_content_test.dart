import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/data/db/database.dart';
import 'package:tick_and_task/data/demo_data.dart';
import 'package:tick_and_task/data/repository.dart';
import 'package:tick_and_task/widget/today_widget.dart';

import 'helpers.dart';

void main() {
  test('Widget lists today only, by time', () async {
    final now = DateTime(2026, 11, 12, 9, 41);
    final db = memoryDb();
    addTearDown(db.close);
    final repo = Repository(db, clock: () => now);
    await seedDemoData(repo, now);
    final projects = {
      for (final p in await repo.watchProjects().first) p.id: p,
    };
    final c = buildWidgetContent(
      await repo.watchTasks().first,
      now,
      projects: projects,
    );
    expect(c.rows.map((r) => r.title), [
      'Nộp báo cáo tuần',
      'Gửi hợp đồng cho khách',
    ]);
    expect(c.rows.first.meta, '17:00 · Công ty');
    expect(c.rows.first.overdue, isFalse);
    expect(c.summary, '1 đã xong · T5, 12/11');
    expect(c.more, 0);
  });

  test('buildTodayWidgetJson includes all open tasks beyond legacy 5 rows', () async {
    final now = DateTime(2026, 11, 12, 9, 41);
    final db = memoryDb();
    addTearDown(db.close);
    final repo = Repository(db, clock: () => now);
    for (var i = 1; i <= 8; i++) {
      await repo.createTask(
        title: 'Việc $i',
        deadlineDate: '2026-11-12',
        deadlineTime: '1${i - 1}:00',
      );
    }
    final doneId = await repo.createTask(
      title: 'Đã xong',
      deadlineDate: '2026-11-12',
    );
    await repo.setStatus([doneId], TaskStatus.success);
    final json = buildTodayWidgetJson(await repo.watchTasks().first, now);
    expect(json['open'], 8);
    expect(json['done'], 1);
    expect(json['total'], 9);
    expect((json['tasks']! as List).length, 8);
    expect(json['summary'], '1 đã xong · T5, 12/11');
  });
}
