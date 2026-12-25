import 'package:drift/drift.dart';

/// Task statuses. Overdue is not a status: it is an open Task past its Deadline.
enum TaskStatus { open, success, failed, pass }

/// Columns every synced table carries. Timestamps are UTC milliseconds.
///
/// [dirty] is local only: the row changed here and still has to be pushed.
mixin SyncColumns on Table {
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();
  BoolColumn get dirty => boolean().withDefault(const Constant(true))();
}

@DataClassName('Task')
class Tasks extends Table with SyncColumns {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get projectId => text().nullable()();

  /// Group inside [projectId]; null means Chưa phân nhóm. Only counts when
  /// the Group still exists and belongs to the same Project, see
  /// `effectiveGroupId`.
  TextColumn get groupId => text().nullable()();

  /// `yyyy-MM-dd`; null means Không hạn.
  TextColumn get deadlineDate => text().nullable()();

  /// `HH:mm`; null means the Task is due at the end of [deadlineDate].
  TextColumn get deadlineTime => text().nullable()();
  TextColumn get status => textEnum<TaskStatus>()();
  IntColumn get statusAt => integer().nullable()();

  /// Quill Delta JSON, or plain text for Notes written outside the editor.
  TextColumn get note => text().withDefault(const Constant(''))();

  /// Local only: plain text of [note], for search.
  TextColumn get noteText => text().withDefault(const Constant(''))();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('Project')
class Projects extends Table with SyncColumns {
  TextColumn get id => text()();
  TextColumn get name => text()();

  /// ARGB.
  IntColumn get color => integer()();
  IntColumn get archivedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// A smaller group of Tasks inside one Project, with its own color.
@DataClassName('ProjectGroup')
class TaskGroups extends Table with SyncColumns {
  TextColumn get id => text()();
  TextColumn get projectId => text()();
  TextColumn get name => text()();

  /// ARGB.
  IntColumn get color => integer()();
  IntColumn get sortOrder => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('TaskLink')
class TaskLinks extends Table with SyncColumns {
  TextColumn get id => text()();
  TextColumn get taskId => text()();
  TextColumn get url => text()();
  TextColumn get title => text().nullable()();
  IntColumn get sortOrder => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('TaskImage')
class TaskImages extends Table with SyncColumns {
  TextColumn get id => text()();
  TextColumn get taskId => text()();

  /// Null until the image is uploaded to Google Drive.
  TextColumn get driveFileId => text().nullable()();

  /// Local only: compressed copy on this device, null until downloaded.
  TextColumn get localPath => text().nullable()();
  IntColumn get width => integer()();
  IntColumn get height => integer()();
  IntColumn get sortOrder => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('DeadlineChange')
class DeadlineChanges extends Table with SyncColumns {
  TextColumn get id => text()();
  TextColumn get taskId => text()();

  /// `yyyy-MM-dd` or `yyyy-MM-dd HH:mm`; null means Không hạn.
  TextColumn get oldDeadline => text().nullable()();
  TextColumn get newDeadline => text().nullable()();
  IntColumn get changedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// How a Task message is timed or displayed in the Task conversation.
enum MessageMode {
  /// [TaskMessages.offsetMinutes] from the Task's Deadline; moves with it.
  deadline,

  /// At [TaskMessages.at], whatever the Deadline.
  at,

  /// Instant self-chat note in the Task's Messenger stream; [TaskMessages.at]
  /// is the sent timestamp, and [TaskMessages.offsetMinutes] > 0 means pinned.
  chat,

  /// Persistent activity log in the Task's chat stream (Success, Dời hạn...).
  log,
}

/// A note-to-self sent as a notification around a Task's Deadline.
@DataClassName('TaskMessage')
class TaskMessages extends Table with SyncColumns {
  TextColumn get id => text()();
  TextColumn get taskId => text()();
  TextColumn get body => text()();
  TextColumn get mode => textEnum<MessageMode>()();

  /// Minutes from the Deadline; negative is before.
  IntColumn get offsetMinutes => integer().withDefault(const Constant(0))();

  /// UTC milliseconds, for [MessageMode.at].
  IntColumn get at => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// A note for a whole day, not a Task: the day is ringed on the calendar
/// in [color]. One per day, so the id is the day itself (`yyyy-MM-dd`) and
/// both devices write the same row.
@DataClassName('DayNote')
class DayNotes extends Table with SyncColumns {
  /// `yyyy-MM-dd`.
  TextColumn get id => text()();
  TextColumn get body => text().withDefault(const Constant(''))();

  /// ARGB of the ring.
  IntColumn get color => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Local only: per synced table, the Sheet revision already pulled.
class SyncStates extends Table {
  TextColumn get syncTable => text()();
  IntColumn get pulledRev => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {syncTable};
}

/// Local only: which Sheet row holds each record, so a push updates in place.
class SyncRows extends Table {
  TextColumn get syncTable => text()();
  TextColumn get id => text()();
  IntColumn get rowNumber => integer()();

  @override
  Set<Column> get primaryKey => {syncTable, id};
}

/// Local only: spreadsheetId, lastSyncAt and similar values.
class KeyValues extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}
