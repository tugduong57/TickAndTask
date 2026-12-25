import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tick_and_task/data/db/database.dart';
import 'package:tick_and_task/data/demo_data.dart';
import 'package:tick_and_task/data/repository.dart';
import 'package:tick_and_task/state/providers.dart';

import '../helpers.dart';

void main() {
  test('Hôm nay lists only today, closed Tasks last', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime(2026, 11, 12, 9, 41);
    final db = memoryDb();
    final repo = Repository(db, clock: () => now);
    await seedDemoData(repo, now);
    // Due today at 08:00, now 09:41: late, but still today's.
    await repo.createTask(
      title: 'Gọi lại cho kế toán',
      deadlineDate: '2026-11-12',
      deadlineTime: '08:00',
    );
    final c = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        databaseOpenerProvider.overrideWithValue((_) => db),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(c.dispose);
    final sub = c.listen(tasksProvider, (_, _) {});
    await c.read(tasksProvider.future);

    final today = c.read(todayTasksProvider);
    // Only today's Tasks: overdue and later days are on the Task tab.
    expect(today.every((t) => t.deadlineDate == '2026-11-12'), isTrue);
    expect(today.map((t) => t.title), contains('Nộp báo cáo tuần'));
    expect(today.map((t) => t.title), isNot(contains('Gia hạn domain')));
    expect(today.first.title, 'Gọi lại cho kế toán');
    // Closed Tasks stay in the same list, at the end.
    expect(today.last.status, TaskStatus.success);
    expect(today.first.status, TaskStatus.open);
    sub.close();
  });
}
