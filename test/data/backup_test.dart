import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/data/backup.dart';
import 'package:tick_and_task/data/db/database.dart';
import 'package:tick_and_task/data/demo_data.dart';
import 'package:tick_and_task/data/repository.dart';

import '../helpers.dart';

void main() {
  test(
    'Export then import into an empty database restores everything',
    () async {
      final now = DateTime(2026, 11, 12, 9, 41);
      final a = memoryDb(), b = memoryDb();
      addTearDown(a.close);
      addTearDown(b.close);
      final repo = Repository(a, clock: () => now);
      final report = await seedDemoData(repo, now);
      await repo.addMessage(
        report,
        body: 'Nhớ CC chị Lan',
        mode: MessageMode.deadline,
        offsetMinutes: -30,
      );
      final json = await Backup.export(a, now);

      final n = await Backup.import(b, json);
      expect(n, greaterThan(20));
      final repoB = Repository(b, clock: () => now);
      expect(
        (await repoB.watchTasks().first).length,
        (await repo.watchTasks().first).length,
      );
      expect(
        (await repoB.watchMessages(report).first).map((m) => m.body),
        contains('Nhớ CC chị Lan'),
      );
      expect(
        (await repoB.getTask(report))!.noteText,
        contains('Gửi trước 17h'),
      );

      // Importing again changes nothing: nothing is newer.
      expect(await Backup.import(b, json), 0);
    },
  );

  test('Not a backup file', () async {
    final db = memoryDb();
    addTearDown(db.close);
    expect(
      () => Backup.import(db, '{"hello": 1}'),
      throwsA(isA<FormatException>()),
    );
  });
}
