import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../core/dates.dart';
import '../domain/task_rules.dart';
import 'db/database.dart';

/// Reverts one user action. Undo writes the old values back as a new change,
/// so it reaches the other device through sync like any other edit.
typedef Undo = Future<void> Function();

/// Counts shown as icons on a Task row.
class TaskExtras {
  const TaskExtras({
    this.links = 0,
    this.images = 0,
    this.moves = 0,
    this.messages = 0,
  });

  final int links;
  final int images;
  final int moves;
  final int messages;
}

/// Every write in the app goes through here: each change stamps
/// `updatedAt` and marks the row dirty for the next sync.
class Repository {
  Repository(this.db, {Clock? clock, String Function()? newId})
    : _clock = clock ?? DateTime.now,
      _newId = newId ?? const Uuid().v4;

  final AppDatabase db;
  final Clock _clock;
  final String Function() _newId;

  int get _now => toMs(_clock());

  // ---------------------------------------------------------------- reads

  Stream<List<Task>> watchTasks() =>
      (db.select(db.tasks)..where((t) => t.deletedAt.isNull())).watch();

  Stream<Task?> watchTask(String id) => (db.select(
    db.tasks,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).watchSingleOrNull();

  Future<Task?> getTask(String id) =>
      (db.select(db.tasks)..where((t) => t.id.equals(id))).getSingleOrNull();

  Stream<List<Project>> watchProjects() =>
      (db.select(db.projects)
            ..where((t) => t.deletedAt.isNull())
            ..orderBy([(t) => OrderingTerm.asc(t.name)]))
          .watch();

  /// Live Groups of every Project, in display order.
  Stream<List<ProjectGroup>> watchGroups() =>
      (db.select(db.taskGroups)
            ..where((t) => t.deletedAt.isNull())
            ..orderBy([
              (t) => OrderingTerm.asc(t.projectId),
              (t) => OrderingTerm.asc(t.sortOrder),
              (t) => OrderingTerm.asc(t.name),
            ]))
          .watch();

  Future<ProjectGroup?> getGroup(String id) => (db.select(
    db.taskGroups,
  )..where((t) => t.id.equals(id))).getSingleOrNull();

  Stream<List<TaskLink>> watchLinks(String taskId) =>
      (db.select(db.taskLinks)
            ..where((t) => t.taskId.equals(taskId) & t.deletedAt.isNull())
            ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
          .watch();

  Stream<List<TaskImage>> watchImages(String taskId) =>
      (db.select(db.taskImages)
            ..where((t) => t.taskId.equals(taskId) & t.deletedAt.isNull())
            ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
          .watch();

  Stream<List<DeadlineChange>> watchHistory(String taskId) =>
      (db.select(db.deadlineChanges)
            ..where((t) => t.taskId.equals(taskId) & t.deletedAt.isNull())
            ..orderBy([(t) => OrderingTerm.desc(t.changedAt)]))
          .watch();

  /// Every live Deadline move, for weekly stats.
  Stream<List<DeadlineChange>> watchAllHistory() => (db.select(
    db.deadlineChanges,
  )..where((t) => t.deletedAt.isNull())).watch();

  /// Link, image and move counts per Task, in one query.
  Stream<Map<String, TaskExtras>> watchExtras() {
    const sql = '''
      SELECT task_id, SUM(kind = 0) AS links, SUM(kind = 1) AS images,
             SUM(kind = 2) AS moves, SUM(kind = 3) AS messages
      FROM (
        SELECT task_id, 0 AS kind FROM task_links WHERE deleted_at IS NULL
        UNION ALL
        SELECT task_id, 1 FROM task_images WHERE deleted_at IS NULL
        UNION ALL
        SELECT task_id, 2 FROM deadline_changes WHERE deleted_at IS NULL
        UNION ALL
        SELECT task_id, 3 FROM task_messages WHERE deleted_at IS NULL AND mode != 'log'
      ) GROUP BY task_id''';
    return db
        .customSelect(
          sql,
          readsFrom: {
            db.taskLinks,
            db.taskImages,
            db.deadlineChanges,
            db.taskMessages,
          },
        )
        .watch()
        .map(
          (rows) => {
            for (final r in rows)
              r.read<String>('task_id'): TaskExtras(
                links: r.read<int>('links'),
                images: r.read<int>('images'),
                moves: r.read<int>('moves'),
                messages: r.read<int>('messages'),
              ),
          },
        );
  }

  /// Rows not yet pushed; drives the sync icon and the debounce timer.
  Stream<int> watchDirtyCount() {
    const sql = '''
      SELECT (SELECT COUNT(*) FROM tasks WHERE dirty)
           + (SELECT COUNT(*) FROM projects WHERE dirty)
           + (SELECT COUNT(*) FROM task_groups WHERE dirty)
           + (SELECT COUNT(*) FROM task_links WHERE dirty)
           + (SELECT COUNT(*) FROM task_images WHERE dirty)
           + (SELECT COUNT(*) FROM deadline_changes WHERE dirty)
           + (SELECT COUNT(*) FROM task_messages WHERE dirty)
           + (SELECT COUNT(*) FROM day_notes WHERE dirty) AS n''';
    return db
        .customSelect(
          sql,
          readsFrom: {
            db.tasks,
            db.projects,
            db.taskGroups,
            db.taskLinks,
            db.taskImages,
            db.deadlineChanges,
            db.taskMessages,
            db.dayNotes,
          },
        )
        .watchSingle()
        .map((r) => r.read<int>('n'));
  }

  // ---------------------------------------------------------------- tasks

  Future<String> createTask({
    required String title,
    String? deadlineDate,
    String? deadlineTime,
    String? projectId,
    String? groupId,
  }) async {
    final id = _newId();
    final now = _now;
    await db
        .into(db.tasks)
        .insert(
          TasksCompanion.insert(
            id: id,
            title: title.trim(),
            projectId: Value(projectId),
            groupId: Value(projectId == null ? null : groupId),
            deadlineDate: Value(deadlineDate),
            deadlineTime: Value(deadlineDate == null ? null : deadlineTime),
            status: TaskStatus.open,
            createdAt: now,
            updatedAt: now,
          ),
        );
    return id;
  }

  Future<void> _updateTasks(
    Iterable<String> ids,
    TasksCompanion Function(Task) change,
  ) async {
    final now = _now;
    for (final id in ids) {
      final task = await getTask(id);
      if (task == null) continue;
      await (db.update(db.tasks)..where((t) => t.id.equals(id))).write(
        change(task).copyWith(updatedAt: Value(now), dirty: const Value(true)),
      );
    }
  }

  /// Writes [snapshots] back. Used by every Undo on Tasks.
  Future<void> _restoreTasks(List<Task> snapshots) async {
    final now = _now;
    await db.batch((b) {
      for (final s in snapshots) {
        b.insert(
          db.tasks,
          s.copyWith(updatedAt: now, dirty: true),
          mode: InsertMode.insertOrReplace,
        );
      }
    });
  }

  Future<List<Task>> _snapshot(Iterable<String> ids) async =>
      (db.select(db.tasks)..where((t) => t.id.isIn(ids))).get();

  Future<void> setTitle(String id, String title) =>
      _updateTasks([id], (_) => TasksCompanion(title: Value(title)));

  Future<void> setNote(String id, String note, String plainText) =>
      _updateTasks([
        id,
      ], (_) => TasksCompanion(note: Value(note), noteText: Value(plainText)));

  Future<Undo> setStatus(Iterable<String> ids, TaskStatus status) async {
    final before = await _snapshot(ids);
    final now = _now;
    await _updateTasks(
      ids,
      (_) => TasksCompanion(
        status: Value(status),
        statusAt: Value(status == TaskStatus.open ? null : now),
      ),
    );
    return () => _restoreTasks(before);
  }

  /// Moves Tasks to [projectId]. A Task that changes Project leaves its
  /// Group, which belongs to the old Project.
  Future<Undo> setProject(Iterable<String> ids, String? projectId) async {
    final before = await _snapshot(ids);
    await _updateTasks(
      ids,
      (t) => TasksCompanion(
        projectId: Value(projectId),
        groupId: t.projectId == projectId && projectId != null
            ? const Value.absent()
            : const Value(null),
      ),
    );
    return () => _restoreTasks(before);
  }

  /// Puts Tasks in [groupId] of [projectId]; a null [groupId] is
  /// Chưa phân nhóm, a null [projectId] is Không thuộc Project.
  Future<Undo> setProjectGroup(
    Iterable<String> ids,
    String? projectId,
    String? groupId,
  ) async {
    final before = await _snapshot(ids);
    await _updateTasks(
      ids,
      (_) => TasksCompanion(
        projectId: Value(projectId),
        groupId: Value(projectId == null ? null : groupId),
      ),
    );
    return () => _restoreTasks(before);
  }

  /// Moves the Deadline and records each move in history; moving to or from
  /// Không hạn is recorded too.
  Future<Undo> changeDeadline(
    Iterable<String> ids,
    String? date,
    String? time,
  ) async {
    final before = await _snapshot(ids);
    final newValue = deadlineValueOf(date, date == null ? null : time);
    final historyIds = <String>[];
    final now = _now;
    await db.transaction(() async {
      for (final task in before) {
        if (task.deadlineValue == newValue) continue;
        final historyId = _newId();
        historyIds.add(historyId);
        await db
            .into(db.deadlineChanges)
            .insert(
              DeadlineChangesCompanion.insert(
                id: historyId,
                taskId: task.id,
                oldDeadline: Value(task.deadlineValue),
                newDeadline: Value(newValue),
                changedAt: now,
                updatedAt: now,
              ),
            );
      }
      await _updateTasks(
        ids,
        (_) => TasksCompanion(
          deadlineDate: Value(date),
          deadlineTime: Value(date == null ? null : time),
        ),
      );
    });
    return () async {
      await db.transaction(() async {
        await _restoreTasks(before);
        await _softDelete(db.deadlineChanges, historyIds);
      });
    };
  }

  Future<String?> duplicateTask(String id) async {
    final task = await getTask(id);
    if (task == null) return null;
    final newId = _newId();
    final now = _now;
    await db.transaction(() async {
      await db
          .into(db.tasks)
          .insert(
            task.copyWith(
              id: newId,
              title: task.title,
              status: TaskStatus.open,
              statusAt: const Value(null),
              createdAt: now,
              updatedAt: now,
              deletedAt: const Value(null),
              dirty: true,
            ),
          );
      final links = await (db.select(
        db.taskLinks,
      )..where((t) => t.taskId.equals(id) & t.deletedAt.isNull())).get();
      for (final l in links) {
        await db
            .into(db.taskLinks)
            .insert(
              l.copyWith(
                id: _newId(),
                taskId: newId,
                updatedAt: now,
                dirty: true,
              ),
            );
      }
      final messages = await (db.select(
        db.taskMessages,
      )..where((t) => t.taskId.equals(id) & t.deletedAt.isNull())).get();
      for (final m in messages) {
        await db
            .into(db.taskMessages)
            .insert(
              m.copyWith(
                id: _newId(),
                taskId: newId,
                updatedAt: now,
                dirty: true,
              ),
            );
      }
      final images = await (db.select(
        db.taskImages,
      )..where((t) => t.taskId.equals(id) & t.deletedAt.isNull())).get();
      for (final i in images) {
        await db
            .into(db.taskImages)
            .insert(
              i.copyWith(
                id: _newId(),
                taskId: newId,
                updatedAt: now,
                dirty: true,
              ),
            );
      }
    });
    return newId;
  }

  Future<void> _softDelete<T extends Table, R>(
    TableInfo<T, R> table,
    List<String> ids,
  ) async {
    if (ids.isEmpty) return;
    final now = _now;
    await db.customUpdate(
      'UPDATE ${table.actualTableName} '
      'SET deleted_at = ?, updated_at = ?, dirty = 1 '
      'WHERE id IN (${List.filled(ids.length, '?').join(',')})',
      variables: [
        Variable.withInt(now),
        Variable.withInt(now),
        for (final id in ids) Variable.withString(id),
      ],
      updates: {table},
    );
  }

  Future<void> _undelete<T extends Table, R>(
    TableInfo<T, R> table,
    List<String> ids,
  ) async {
    if (ids.isEmpty) return;
    await db.customUpdate(
      'UPDATE ${table.actualTableName} '
      'SET deleted_at = NULL, updated_at = ?, dirty = 1 '
      'WHERE id IN (${List.filled(ids.length, '?').join(',')})',
      variables: [
        Variable.withInt(_now),
        for (final id in ids) Variable.withString(id),
      ],
      updates: {table},
    );
  }

  /// Soft-deletes the Tasks with their Links and Images.
  Future<Undo> deleteTasks(Iterable<String> ids) async {
    final taskIds = ids.toList();
    final links =
        await (db.select(db.taskLinks)
              ..where((t) => t.taskId.isIn(taskIds) & t.deletedAt.isNull()))
            .map((r) => r.id)
            .get();
    final images =
        await (db.select(db.taskImages)
              ..where((t) => t.taskId.isIn(taskIds) & t.deletedAt.isNull()))
            .map((r) => r.id)
            .get();
    final messages =
        await (db.select(db.taskMessages)
              ..where((t) => t.taskId.isIn(taskIds) & t.deletedAt.isNull()))
            .map((r) => r.id)
            .get();
    await db.transaction(() async {
      await _softDelete(db.tasks, taskIds);
      await _softDelete(db.taskLinks, links);
      await _softDelete(db.taskImages, images);
      await _softDelete(db.taskMessages, messages);
    });
    return () => db.transaction(() async {
      await _undelete(db.tasks, taskIds);
      await _undelete(db.taskLinks, links);
      await _undelete(db.taskImages, images);
      await _undelete(db.taskMessages, messages);
    });
  }

  // ---------------------------------------------------------------- messages

  Stream<List<TaskMessage>> watchMessages(String taskId) =>
      (db.select(db.taskMessages)
            ..where((t) => t.taskId.equals(taskId) & t.deletedAt.isNull())
            ..orderBy([(t) => OrderingTerm.asc(t.offsetMinutes)]))
          .watch();

  /// Every live message, for scheduling notifications.
  Stream<List<TaskMessage>> watchAllMessages() =>
      (db.select(db.taskMessages)..where((t) => t.deletedAt.isNull())).watch();

  Future<String> addMessage(
    String taskId, {
    required String body,
    required MessageMode mode,
    int offsetMinutes = 0,
    DateTime? at,
  }) async {
    final id = _newId();
    await db
        .into(db.taskMessages)
        .insert(
          TaskMessagesCompanion.insert(
            id: id,
            taskId: taskId,
            body: body.trim(),
            mode: mode,
            offsetMinutes: Value(offsetMinutes),
            at: Value(at == null ? null : toMs(at)),
            updatedAt: _now,
          ),
        );
    return id;
  }

  /// Sends an instant self-chat note in [taskId]'s Messenger conversation.
  Future<String> addChatMessage(
    String taskId,
    String body, {
    bool pinned = false,
    DateTime? at,
  }) => addMessage(
    taskId,
    body: body,
    mode: MessageMode.chat,
    offsetMinutes: pinned ? 1 : 0,
    at: at ?? _clock(),
  );

  /// Records a persistent activity log pill in [taskId]'s chat timeline.
  Future<String> addLogMessage(String taskId, String body, {DateTime? at}) =>
      addMessage(
        taskId,
        body: body,
        mode: MessageMode.log,
        offsetMinutes: 0,
        at: at ?? _clock(),
      );

  /// Pins or unpins a chat message ([TaskMessages.offsetMinutes] = 1 or 0).
  Future<Undo> togglePinMessage(String id, bool pinned) async {
    final before = await (db.select(
      db.taskMessages,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    await (db.update(db.taskMessages)..where((t) => t.id.equals(id))).write(
      TaskMessagesCompanion(
        offsetMinutes: Value(pinned ? 1 : 0),
        updatedAt: Value(_now),
        dirty: const Value(true),
      ),
    );
    return () async {
      if (before == null) return;
      await (db.update(db.taskMessages)..where((t) => t.id.equals(id))).write(
        TaskMessagesCompanion(
          offsetMinutes: Value(before.offsetMinutes),
          updatedAt: Value(_now),
          dirty: const Value(true),
        ),
      );
    };
  }

  /// Delivers a scheduled message immediately into the chat timeline.
  Future<void> sendScheduledMessageNow(String id, {DateTime? at}) =>
      (db.update(db.taskMessages)..where((t) => t.id.equals(id))).write(
        TaskMessagesCompanion(
          mode: const Value(MessageMode.at),
          offsetMinutes: const Value(0),
          at: Value(toMs(at ?? _clock())),
          updatedAt: Value(_now),
          dirty: const Value(true),
        ),
      );

  Future<void> updateMessage(
    String id, {
    required String body,
    required MessageMode mode,
    int offsetMinutes = 0,
    DateTime? at,
  }) => (db.update(db.taskMessages)..where((t) => t.id.equals(id))).write(
    TaskMessagesCompanion(
      body: Value(body.trim()),
      mode: Value(mode),
      offsetMinutes: Value(offsetMinutes),
      at: Value(at == null ? null : toMs(at)),
      updatedAt: Value(_now),
      dirty: const Value(true),
    ),
  );

  Future<Undo> deleteMessage(String id) async {
    await _softDelete(db.taskMessages, [id]);
    return () => _undelete(db.taskMessages, [id]);
  }

  // ---------------------------------------------------------------- links

  Future<String> addLink(String taskId, String url, {String? title}) async {
    final id = _newId();
    final last =
        await (db.selectOnly(db.taskLinks)
              ..addColumns([db.taskLinks.sortOrder.max()])
              ..where(db.taskLinks.taskId.equals(taskId)))
            .map((r) => r.read(db.taskLinks.sortOrder.max()))
            .getSingle();
    await db
        .into(db.taskLinks)
        .insert(
          TaskLinksCompanion.insert(
            id: id,
            taskId: taskId,
            url: url.trim(),
            title: Value(title?.trim().isEmpty ?? true ? null : title!.trim()),
            sortOrder: (last ?? -1) + 1,
            updatedAt: _now,
          ),
        );
    return id;
  }

  Future<void> updateLink(String id, String url, String? title) =>
      (db.update(db.taskLinks)..where((t) => t.id.equals(id))).write(
        TaskLinksCompanion(
          url: Value(url.trim()),
          title: Value(title?.trim().isEmpty ?? true ? null : title!.trim()),
          updatedAt: Value(_now),
          dirty: const Value(true),
        ),
      );

  /// Fills in a fetched page title, unless the user typed one meanwhile.
  Future<void> setLinkTitleIfEmpty(String id, String title) =>
      (db.update(db.taskLinks)..where(
            (t) => t.id.equals(id) & (t.title.isNull() | t.title.equals('')),
          ))
          .write(
            TaskLinksCompanion(
              title: Value(title.trim()),
              updatedAt: Value(_now),
              dirty: const Value(true),
            ),
          );

  /// New order of a Task's Links, as dragged: [ids] first to last.
  Future<void> reorderLinks(List<String> ids) => db.transaction(() async {
    for (var i = 0; i < ids.length; i++) {
      await (db.update(db.taskLinks)..where((t) => t.id.equals(ids[i]))).write(
        TaskLinksCompanion(
          sortOrder: Value(i),
          updatedAt: Value(_now),
          dirty: const Value(true),
        ),
      );
    }
  });

  Future<Undo> deleteLink(String id) async {
    await _softDelete(db.taskLinks, [id]);
    return () => _undelete(db.taskLinks, [id]);
  }

  // ---------------------------------------------------------------- images

  Future<String> addImage(
    String taskId, {
    required String id,
    required String localPath,
    required int width,
    required int height,
  }) async {
    final last =
        await (db.selectOnly(db.taskImages)
              ..addColumns([db.taskImages.sortOrder.max()])
              ..where(db.taskImages.taskId.equals(taskId)))
            .map((r) => r.read(db.taskImages.sortOrder.max()))
            .getSingle();
    await db
        .into(db.taskImages)
        .insert(
          TaskImagesCompanion.insert(
            id: id,
            taskId: taskId,
            localPath: Value(localPath),
            width: width,
            height: height,
            sortOrder: (last ?? -1) + 1,
            updatedAt: _now,
          ),
        );
    return id;
  }

  /// Local only: does not touch updatedAt or dirty.
  Future<void> setImageLocalPath(String id, String path) =>
      (db.update(db.taskImages)..where((t) => t.id.equals(id))).write(
        TaskImagesCompanion(localPath: Value(path)),
      );

  /// New order of a Task's Images, as dragged: [ids] first to last.
  Future<void> reorderImages(List<String> ids) => db.transaction(() async {
    for (var i = 0; i < ids.length; i++) {
      await (db.update(db.taskImages)..where((t) => t.id.equals(ids[i]))).write(
        TaskImagesCompanion(
          sortOrder: Value(i),
          updatedAt: Value(_now),
          dirty: const Value(true),
        ),
      );
    }
  });

  Future<Undo> deleteImage(String id) async {
    await _softDelete(db.taskImages, [id]);
    return () => _undelete(db.taskImages, [id]);
  }

  // ---------------------------------------------------------------- projects

  Future<String> createProject(String name, int color) async {
    final id = _newId();
    await db
        .into(db.projects)
        .insert(
          ProjectsCompanion.insert(
            id: id,
            name: name.trim(),
            color: color,
            updatedAt: _now,
          ),
        );
    return id;
  }

  Future<void> updateProject(String id, {String? name, int? color}) =>
      (db.update(db.projects)..where((t) => t.id.equals(id))).write(
        ProjectsCompanion(
          name: name == null ? const Value.absent() : Value(name.trim()),
          color: Value.absentIfNull(color),
          updatedAt: Value(_now),
          dirty: const Value(true),
        ),
      );

  Future<void> setProjectArchived(String id, bool archived) =>
      (db.update(db.projects)..where((t) => t.id.equals(id))).write(
        ProjectsCompanion(
          archivedAt: Value(archived ? _now : null),
          updatedAt: Value(_now),
          dirty: const Value(true),
        ),
      );

  /// Deletes the Project and its Groups; its Tasks stay, moved to
  /// Không thuộc Project.
  Future<Undo> deleteProject(String id) async {
    final taskIds =
        await (db.select(db.tasks)
              ..where((t) => t.projectId.equals(id) & t.deletedAt.isNull()))
            .map((t) => t.id)
            .get();
    final groupIds =
        await (db.select(db.taskGroups)
              ..where((t) => t.projectId.equals(id) & t.deletedAt.isNull()))
            .map((t) => t.id)
            .get();
    late Undo undoTasks;
    await db.transaction(() async {
      undoTasks = await setProject(taskIds, null);
      await _softDelete(db.taskGroups, groupIds);
      await _softDelete(db.projects, [id]);
    });
    return () => db.transaction(() async {
      await _undelete(db.projects, [id]);
      await _undelete(db.taskGroups, groupIds);
      await undoTasks();
    });
  }

  // ---------------------------------------------------------------- groups

  Future<String> createGroup(String projectId, String name, int color) async {
    final id = _newId();
    final last =
        await (db.selectOnly(db.taskGroups)
              ..addColumns([db.taskGroups.sortOrder.max()])
              ..where(
                db.taskGroups.projectId.equals(projectId) &
                    db.taskGroups.deletedAt.isNull(),
              ))
            .map((r) => r.read(db.taskGroups.sortOrder.max()))
            .getSingle();
    await db
        .into(db.taskGroups)
        .insert(
          TaskGroupsCompanion.insert(
            id: id,
            projectId: projectId,
            name: name.trim(),
            color: color,
            sortOrder: (last ?? -1) + 1,
            updatedAt: _now,
          ),
        );
    return id;
  }

  Future<void> updateGroup(String id, {String? name, int? color}) =>
      (db.update(db.taskGroups)..where((t) => t.id.equals(id))).write(
        TaskGroupsCompanion(
          name: name == null ? const Value.absent() : Value(name.trim()),
          color: Value.absentIfNull(color),
          updatedAt: Value(_now),
          dirty: const Value(true),
        ),
      );

  /// Saves the order of a Project's Groups as shown, first to last.
  Future<void> reorderGroups(List<String> ids) async {
    final now = _now;
    await db.transaction(() async {
      for (var i = 0; i < ids.length; i++) {
        await (db.update(db.taskGroups)
              ..where((t) => t.id.equals(ids[i]) & t.sortOrder.equals(i).not()))
            .write(
              TaskGroupsCompanion(
                sortOrder: Value(i),
                updatedAt: Value(now),
                dirty: const Value(true),
              ),
            );
      }
    });
  }

  /// Deletes the Group; its Tasks stay in the Project, Chưa phân nhóm.
  Future<Undo> deleteGroup(String id) async {
    final group = await getGroup(id);
    final taskIds =
        await (db.select(db.tasks)
              ..where((t) => t.groupId.equals(id) & t.deletedAt.isNull()))
            .map((t) => t.id)
            .get();
    late Undo undoTasks;
    await db.transaction(() async {
      undoTasks = await setProjectGroup(taskIds, group?.projectId, null);
      await _softDelete(db.taskGroups, [id]);
    });
    return () => db.transaction(() async {
      await _undelete(db.taskGroups, [id]);
      await undoTasks();
    });
  }

  // ---------------------------------------------------------------- day notes

  /// Live Notes of every day, deleted ones left out.
  Stream<List<DayNote>> watchDayNotes() =>
      (db.select(db.dayNotes)..where((t) => t.deletedAt.isNull())).watch();

  Future<DayNote?> getDayNote(String date) => (db.select(
    db.dayNotes,
  )..where((t) => t.id.equals(date) & t.deletedAt.isNull())).getSingleOrNull();

  /// Writes the Note of [date] (`yyyy-MM-dd`). An empty [body] still rings
  /// the day: the color alone is a mark. Returns how to put back what was
  /// there before.
  Future<Undo> setDayNote(String date, String body, int color) async {
    final before = await (db.select(
      db.dayNotes,
    )..where((t) => t.id.equals(date))).getSingleOrNull();
    await db
        .into(db.dayNotes)
        .insertOnConflictUpdate(
          DayNotesCompanion.insert(
            id: date,
            body: Value(body.trim()),
            color: color,
            updatedAt: _now,
            deletedAt: const Value(null),
            dirty: const Value(true),
          ),
        );
    return () => _restoreDayNote(date, before);
  }

  /// Removes the ring and the Note of [date].
  Future<Undo> deleteDayNote(String date) async {
    final before = await (db.select(
      db.dayNotes,
    )..where((t) => t.id.equals(date))).getSingleOrNull();
    if (before == null || before.deletedAt != null) return () async {};
    await _softDelete(db.dayNotes, [date]);
    return () => _restoreDayNote(date, before);
  }

  Future<void> _restoreDayNote(String date, DayNote? before) async {
    if (before == null || before.deletedAt != null) {
      await _softDelete(db.dayNotes, [date]);
      return;
    }
    await db
        .into(db.dayNotes)
        .insert(
          before.copyWith(updatedAt: _now, dirty: true),
          mode: InsertMode.insertOrReplace,
        );
  }
}
