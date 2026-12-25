/// How each local table maps to a tab of the Google Sheet.
///
/// Every tab has the record columns followed by `rev`: the Sheet revision
/// at which the row was last written. The `Meta` tab keeps the latest
/// revision of each tab, so a sync can tell which tabs changed with one read.
library;

import '../domain/note_text.dart';

enum ColumnKind { text, integer, timestamp }

class SheetColumn {
  const SheetColumn(this.header, this.sql, this.kind, {this.nullable = true});

  /// Header in the Sheet.
  final String header;

  /// Column in SQLite.
  final String sql;
  final ColumnKind kind;
  final bool nullable;
}

class SyncTable {
  const SyncTable({
    required this.sheet,
    required this.sql,
    required this.columns,
    required this.metaRow,
    this.derive,
  });

  /// Tab name in the Sheet.
  final String sheet;

  /// Table name in SQLite.
  final String sql;

  /// SQLite columns (and Backup JSON fields).
  final List<SheetColumn> columns;

  /// Row in the Meta tab holding this tab's revision.
  final int metaRow;

  /// Fills local-only columns from synced ones when a row is pulled.
  final Map<String, Object?> Function(Map<String, Object?> row)? derive;

  int get revColumn => headers.length - 1; // 0-based index of `rev`

  int get width => headers.length;

  String get lastColumnLetter => columnLetter(width - 1);

  List<String> get headers => [for (final c in columns) c.header, 'rev'];

  List<Object?> encodeSheetRow(Map<String, Object?> data, int rev) => [
    for (final c in columns) toCell(c, data[c.sql]),
    rev,
  ];

  Map<String, Object?> decodeSheetRow(List<Object?> cells) => {
    for (var i = 0; i < columns.length; i++)
      columns[i].sql: fromCell(columns[i], i < cells.length ? cells[i] : null),
  };
}

/// A, B, ..., Z, AA, ...
String columnLetter(int index) {
  var n = index + 1;
  var s = '';
  while (n > 0) {
    final r = (n - 1) % 26;
    s = String.fromCharCode(65 + r) + s;
    n = (n - 1) ~/ 26;
  }
  return s;
}

const _id = SheetColumn('id', 'id', ColumnKind.text, nullable: false);
const _updatedAt = SheetColumn(
  'updatedAt',
  'updated_at',
  ColumnKind.timestamp,
  nullable: false,
);
const _deletedAt = SheetColumn('deletedAt', 'deleted_at', ColumnKind.timestamp);

const tasksTable = SyncTable(
  sheet: 'Tasks',
  sql: 'tasks',
  metaRow: 3,
  columns: [
    _id,
    SheetColumn('title', 'title', ColumnKind.text, nullable: false),
    SheetColumn('projectId', 'project_id', ColumnKind.text),
    SheetColumn('deadlineDate', 'deadline_date', ColumnKind.text),
    SheetColumn('deadlineTime', 'deadline_time', ColumnKind.text),
    SheetColumn('status', 'status', ColumnKind.text, nullable: false),
    SheetColumn('statusAt', 'status_at', ColumnKind.timestamp),
    SheetColumn('note', 'note', ColumnKind.text, nullable: false),
    SheetColumn(
      'createdAt',
      'created_at',
      ColumnKind.timestamp,
      nullable: false,
    ),
    _updatedAt,
    _deletedAt,
    // Added in Sheet schema 2, after the original columns so a Sheet made
    // by schema 1 only needs one column inserted before `rev`.
    SheetColumn('groupId', 'group_id', ColumnKind.text),
  ],
  derive: _deriveTask,
);

Map<String, Object?> _deriveTask(Map<String, Object?> row) => {
  'note_text': noteToPlainText(row['note'] as String? ?? ''),
};

const projectsTable = SyncTable(
  sheet: 'Projects',
  sql: 'projects',
  metaRow: 4,
  columns: [
    _id,
    SheetColumn('name', 'name', ColumnKind.text, nullable: false),
    SheetColumn('color', 'color', ColumnKind.integer, nullable: false),
    SheetColumn('archivedAt', 'archived_at', ColumnKind.timestamp),
    _updatedAt,
    _deletedAt,
  ],
);

const groupsTable = SyncTable(
  sheet: 'Groups',
  sql: 'task_groups',
  metaRow: 9,
  columns: [
    _id,
    SheetColumn('projectId', 'project_id', ColumnKind.text, nullable: false),
    SheetColumn('name', 'name', ColumnKind.text, nullable: false),
    SheetColumn('color', 'color', ColumnKind.integer, nullable: false),
    SheetColumn('sortOrder', 'sort_order', ColumnKind.integer, nullable: false),
    _updatedAt,
    _deletedAt,
  ],
);

const linksTable = SyncTable(
  sheet: 'Links',
  sql: 'task_links',
  metaRow: 5,
  columns: [
    _id,
    SheetColumn('taskId', 'task_id', ColumnKind.text, nullable: false),
    SheetColumn('url', 'url', ColumnKind.text, nullable: false),
    SheetColumn('title', 'title', ColumnKind.text),
    SheetColumn('sortOrder', 'sort_order', ColumnKind.integer, nullable: false),
    _updatedAt,
    _deletedAt,
  ],
);

const imagesTable = SyncTable(
  sheet: 'Images',
  sql: 'task_images',
  metaRow: 6,
  columns: [
    _id,
    SheetColumn('taskId', 'task_id', ColumnKind.text, nullable: false),
    SheetColumn('driveFileId', 'drive_file_id', ColumnKind.text),
    SheetColumn('width', 'width', ColumnKind.integer, nullable: false),
    SheetColumn('height', 'height', ColumnKind.integer, nullable: false),
    SheetColumn('sortOrder', 'sort_order', ColumnKind.integer, nullable: false),
    _updatedAt,
    _deletedAt,
  ],
);

const historyTable = SyncTable(
  sheet: 'DeadlineHistory',
  sql: 'deadline_changes',
  metaRow: 7,
  columns: [
    _id,
    SheetColumn('taskId', 'task_id', ColumnKind.text, nullable: false),
    SheetColumn('oldDeadline', 'old_deadline', ColumnKind.text),
    SheetColumn('newDeadline', 'new_deadline', ColumnKind.text),
    SheetColumn(
      'changedAt',
      'changed_at',
      ColumnKind.timestamp,
      nullable: false,
    ),
    _updatedAt,
    _deletedAt,
  ],
);

const messagesTable = SyncTable(
  sheet: 'Messages',
  sql: 'task_messages',
  metaRow: 8,
  columns: [
    _id,
    SheetColumn('taskId', 'task_id', ColumnKind.text, nullable: false),
    SheetColumn('body', 'body', ColumnKind.text, nullable: false),
    SheetColumn('mode', 'mode', ColumnKind.text, nullable: false),
    SheetColumn(
      'offsetMinutes',
      'offset_minutes',
      ColumnKind.integer,
      nullable: false,
    ),
    SheetColumn('at', 'at', ColumnKind.timestamp),
    _updatedAt,
    _deletedAt,
  ],
);

/// One row per day, id `yyyy-MM-dd`. A new tab, not a new column, so a
/// Sheet made before it only gets the tab added (see `_ensureTabs`) and
/// older apps keep syncing the other tabs.
const dayNotesTable = SyncTable(
  sheet: 'DayNotes',
  sql: 'day_notes',
  metaRow: 10,
  columns: [
    _id,
    SheetColumn('body', 'body', ColumnKind.text, nullable: false),
    SheetColumn('color', 'color', ColumnKind.integer, nullable: false),
    _updatedAt,
    _deletedAt,
  ],
);

/// Projects and Groups first so a pulled Task never points at an unknown
/// Project or Group for long.
const syncTables = [
  projectsTable,
  groupsTable,
  tasksTable,
  linksTable,
  imagesTable,
  historyTable,
  messagesTable,
  dayNotesTable,
];

const metaSheet = 'Meta';

/// 2: tab Groups, column `groupId` in Tasks.
const schemaVersion = 2;

/// Columns a Sheet made by an older schema lacks, per tab: each entry is
/// the 0-based index where the column is inserted and its header. Inserting
/// shifts `rev` right, so rows already written keep their values.
const sheetUpgrades = <int, Map<String, List<(int, String)>>>{
  // Tasks had 11 columns (rev at index 11); groupId goes before rev.
  2: {
    'Tasks': [(11, 'groupId')],
  },
};

/// Columns to insert into a Sheet written by schema [from], skipping any
/// already there (a previous upgrade stopped half way). [headers] is the
/// current first row of each tab. Returned in the order to apply them.
List<(String tab, int index, String header)> pendingColumnInserts(
  int from,
  Map<String, List<Object?>> headers,
) => [
  for (var v = from + 1; v <= schemaVersion; v++)
    for (final e in (sheetUpgrades[v] ?? const {}).entries)
      for (final (index, header) in e.value)
        if (!((headers[e.key]?.length ?? 0) > index &&
            '${headers[e.key]![index]}' == header))
          (e.key, index, header),
];

/// Meta tab content when the Sheet is created.
List<List<Object>> initialMeta() => [
  ['key', 'value'],
  ['schemaVersion', schemaVersion],
  for (final t in [...syncTables]..sort((a, b) => a.metaRow - b.metaRow))
    ['rev:${t.sheet}', 0],
];

// ------------------------------------------------------------ conversion

/// SQLite value -> Sheet cell. Timestamps become readable ISO 8601 UTC.
Object toCell(SheetColumn c, Object? value) {
  if (value == null) return '';
  return switch (c.kind) {
    ColumnKind.timestamp => DateTime.fromMillisecondsSinceEpoch(
      value as int,
      isUtc: true,
    ).toIso8601String(),
    ColumnKind.integer => value,
    ColumnKind.text => value.toString(),
  };
}

/// Sheet cell -> SQLite value.
Object? fromCell(SheetColumn c, Object? cell) {
  if (cell == null || (cell is String && cell.isEmpty)) {
    return c.nullable ? null : (c.kind == ColumnKind.text ? '' : 0);
  }
  return switch (c.kind) {
    ColumnKind.text => cell.toString(),
    ColumnKind.integer => cell is num ? cell.toInt() : int.parse('$cell'),
    ColumnKind.timestamp =>
      cell is num
          ? cell.toInt()
          : DateTime.parse('$cell').toUtc().millisecondsSinceEpoch,
  };
}

int parseRev(Object? cell) {
  if (cell == null) return 0;
  if (cell is num) return cell.toInt();
  return int.tryParse('$cell') ?? 0;
}
