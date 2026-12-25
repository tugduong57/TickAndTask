import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/sync/sheet_schema.dart';

void main() {
  test('Schema 2: Groups tab and groupId just before rev', () {
    expect(schemaVersion, 2);
    expect(tasksTable.headers.sublist(tasksTable.headers.length - 2), [
      'groupId',
      'rev',
    ]);
    expect(groupsTable.headers, [
      'id',
      'projectId',
      'name',
      'color',
      'sortOrder',
      'updatedAt',
      'deletedAt',
      'rev',
    ]);
    // Groups before Tasks, so a pulled Task finds its Group.
    expect(
      syncTables.indexOf(groupsTable),
      lessThan(syncTables.indexOf(tasksTable)),
    );
    // Meta rows stay unique.
    final rows = {for (final t in syncTables) t.metaRow};
    expect(rows, hasLength(syncTables.length));
    expect(initialMeta()[1], ['schemaVersion', 2]);
  });

  test('A schema 1 Sheet gets groupId inserted where rev was', () {
    // Tasks headers as written by schema 1.
    final old = [
      for (final h in tasksTable.headers)
        if (h != 'groupId') h,
    ];
    expect(old[11], 'rev');
    final inserts = pendingColumnInserts(1, {'Tasks': old});
    expect(inserts, [('Tasks', 11, 'groupId')]);

    // Inserting it gives exactly the schema 2 layout.
    final after = [...old]..insert(11, 'groupId');
    expect(after, tasksTable.headers);

    // Already done (an upgrade stopped before writing Meta): nothing to do.
    expect(pendingColumnInserts(1, {'Tasks': tasksTable.headers}), isEmpty);
    expect(pendingColumnInserts(2, {'Tasks': old}), isEmpty);
  });
}
