import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/data/backup.dart';
import 'package:tick_and_task/data/repository.dart';
import 'package:tick_and_task/sync/sheet_schema.dart';

import '../helpers.dart';

void main() {
  test('Note ngày: one per day, edit, delete and undo', () async {
    final clock = FakeClock(DateTime(2026, 11, 12, 9));
    final db = memoryDb();
    addTearDown(db.close);
    final repo = Repository(db, clock: clock.call);

    await repo.setDayNote('2026-11-20', '  Sinh nhật mẹ  ', 0xFFD23F7A);
    var notes = await repo.watchDayNotes().first;
    expect(notes.single.id, '2026-11-20');
    expect(notes.single.body, 'Sinh nhật mẹ');
    expect(notes.single.color, 0xFFD23F7A);
    expect(notes.single.dirty, isTrue);
    expect(await repo.watchDirtyCount().first, 1);

    // Writing the same day again replaces it; undo puts the old one back.
    clock.advance(const Duration(minutes: 1));
    final undoEdit = await repo.setDayNote('2026-11-20', 'Mua hoa', 0xFF1E66D0);
    expect((await repo.getDayNote('2026-11-20'))!.body, 'Mua hoa');
    await undoEdit();
    expect((await repo.getDayNote('2026-11-20'))!.body, 'Sinh nhật mẹ');

    // Deleting is soft, so it syncs; undo brings it back.
    final undoDelete = await repo.deleteDayNote('2026-11-20');
    expect(await repo.getDayNote('2026-11-20'), isNull);
    expect(await repo.watchDayNotes().first, isEmpty);
    await undoDelete();
    notes = await repo.watchDayNotes().first;
    expect(notes.single.color, 0xFFD23F7A);

    // A day that had no Note: undo of the first write removes it.
    final undoNew = await repo.setDayNote('2026-11-21', '', 0xFF2E9E5B);
    expect((await repo.getDayNote('2026-11-21'))!.body, isEmpty);
    await undoNew();
    expect(await repo.getDayNote('2026-11-21'), isNull);

    // Deleted then written again: back, with the new words.
    await repo.deleteDayNote('2026-11-20');
    await repo.setDayNote('2026-11-20', 'Lại có', 0xFF2E9E5B);
    expect((await repo.getDayNote('2026-11-20'))!.body, 'Lại có');
  });

  test('Note ngày syncs as its own tab and is in backups', () async {
    expect(syncTables, contains(dayNotesTable));
    expect(dayNotesTable.headers, [
      'id',
      'body',
      'color',
      'updatedAt',
      'deletedAt',
      'rev',
    ]);

    final now = DateTime(2026, 11, 12, 9);
    final db = memoryDb();
    addTearDown(db.close);
    await Repository(
      db,
      clock: () => now,
    ).setDayNote('2026-11-20', 'Nghỉ phép', 0xFF8A4FD8);
    final json = await Backup.export(db, now);

    final other = memoryDb();
    addTearDown(other.close);
    expect(await Backup.import(other, json), 1);
    final note = await Repository(other).getDayNote('2026-11-20');
    expect(note!.body, 'Nghỉ phép');
    expect(note.color, 0xFF8A4FD8);
  });
}
