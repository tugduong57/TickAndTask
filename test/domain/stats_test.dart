import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/data/db/database.dart';
import 'package:tick_and_task/data/repository.dart';
import 'package:tick_and_task/domain/stats.dart';

import '../helpers.dart';

void main() {
  test(
    'Week counts closed Tasks by outcome, moves, and repeat slippers',
    () async {
      final clock = FakeClock(DateTime(2026, 11, 12, 9));
      final db = memoryDb();
      addTearDown(db.close);
      final repo = Repository(db, clock: clock.call);
      final a = await repo.createTask(title: 'A', deadlineDate: '2026-11-12');
      final b = await repo.createTask(title: 'B', deadlineDate: '2026-11-12');
      final c = await repo.createTask(title: 'C', deadlineDate: '2026-11-12');
      await repo.setStatus([a], TaskStatus.success);
      await repo.setStatus([b], TaskStatus.failed);
      for (var i = 0; i < 3; i++) {
        clock.advance(const Duration(minutes: 1));
        await repo.changeDeadline([c], '2026-11-1${3 + i}', null);
      }
      // Last week's closing does not count.
      clock.now = DateTime(2026, 11, 5);
      final old = await repo.createTask(title: 'Old');
      await repo.setStatus([old], TaskStatus.pass);

      final s = weekStats(
        await repo.watchTasks().first,
        await repo.watchAllHistory().first,
        DateTime(2026, 11, 12, 10),
        mondayFirst: true,
      );
      expect(s.start, DateTime(2026, 11, 9));
      expect((s.success, s.failed, s.pass), (1, 1, 0));
      expect(s.moves, 3);
      expect(s.created, 3);
      expect(s.mostMoved.single.$1.title, 'C');
      expect(s.mostMoved.single.$2, 3);
    },
  );
}
