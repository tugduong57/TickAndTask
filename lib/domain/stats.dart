/// Weekly review: what got closed, how, and what keeps being moved.
library;

import '../core/dates.dart';
import '../data/db/database.dart';
import 'task_rules.dart';

class WeekStats {
  const WeekStats({
    required this.start,
    required this.success,
    required this.failed,
    required this.pass,
    required this.moves,
    required this.created,
    required this.mostMoved,
  });

  /// First day of the week.
  final DateTime start;
  final int success;
  final int failed;
  final int pass;

  /// Deadline moves made this week.
  final int moves;
  final int created;

  /// Open Tasks moved most often (all time), with their move count; only
  /// those moved at least twice.
  final List<(Task, int)> mostMoved;

  DateTime get end => addDays(start, 6);

  int get closed => success + failed + pass;
}

WeekStats weekStats(
  List<Task> tasks,
  List<DeadlineChange> history,
  DateTime now, {
  required bool mondayFirst,
  int top = 3,
}) {
  final start = startOfWeek(now, mondayFirst: mondayFirst);
  final from = toMs(start), to = toMs(addDays(start, 7));
  bool inWeek(int? ms) => ms != null && ms >= from && ms < to;

  var success = 0, failed = 0, pass = 0, created = 0;
  for (final t in tasks) {
    if (inWeek(t.createdAt)) created++;
    if (!inWeek(t.statusAt)) continue;
    switch (t.status) {
      case TaskStatus.success:
        success++;
      case TaskStatus.failed:
        failed++;
      case TaskStatus.pass:
        pass++;
      case TaskStatus.open:
        break;
    }
  }
  final perTask = <String, int>{};
  var moves = 0;
  for (final h in history) {
    perTask[h.taskId] = (perTask[h.taskId] ?? 0) + 1;
    if (inWeek(h.changedAt)) moves++;
  }
  final byId = {for (final t in tasks) t.id: t};
  final mostMoved = [
    for (final e in perTask.entries)
      if (e.value >= 2 && byId[e.key] != null && !byId[e.key]!.isClosed)
        (byId[e.key]!, e.value),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  return WeekStats(
    start: start,
    success: success,
    failed: failed,
    pass: pass,
    moves: moves,
    created: created,
    mostMoved: mostMoved.take(top).toList(),
  );
}
