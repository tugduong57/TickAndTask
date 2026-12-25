/// Business rules shared by every screen. Kept free of Flutter so they are
/// easy to unit test.
library;

import '../core/dates.dart';
import '../data/db/database.dart';

extension TaskRules on Task {
  bool get isClosed => status != TaskStatus.open;

  bool get hasDeadline => deadlineDate != null;

  DateTime? get deadlineDay =>
      deadlineDate == null ? null : parseDateKey(deadlineDate!);

  /// When the Task becomes overdue. A Task without a time is due at the
  /// end of its day.
  DateTime? get dueAt {
    final day = deadlineDay;
    if (day == null) return null;
    if (deadlineTime == null) {
      return DateTime(day.year, day.month, day.day, 23, 59, 59, 999);
    }
    final (h, m) = parseTimeKey(deadlineTime!);
    return DateTime(day.year, day.month, day.day, h, m);
  }

  bool isOverdue(DateTime now) {
    if (isClosed) return false;
    final due = dueAt;
    return due != null && now.isAfter(due);
  }

  /// Days past the Deadline day; 0 on the day itself.
  int daysLate(DateTime now) =>
      deadlineDay == null ? 0 : daysBetween(deadlineDay!, now);

  /// Value kept in deadline history.
  String? get deadlineValue => deadlineValueOf(deadlineDate, deadlineTime);
}

String? deadlineValueOf(String? date, String? time) =>
    date == null ? null : (time == null ? date : '$date $time');

int _rank(Task t, DateTime now) {
  if (t.isClosed) return 2;
  if (t.isOverdue(now)) return 0;
  return 1;
}

/// List Task order: overdue (longest late first), then open by day and time
/// (untimed after timed), then closed.
int compareForList(Task a, Task b, DateTime now) {
  final ra = _rank(a, now), rb = _rank(b, now);
  if (ra != rb) return ra.compareTo(rb);
  if (ra == 2) return (a.statusAt ?? 0).compareTo(b.statusAt ?? 0);
  final da = a.dueAt, db = b.dueAt;
  if (da != null && db != null) {
    final byDay = a.deadlineDate!.compareTo(b.deadlineDate!);
    if (byDay != 0) return byDay;
    final ta = a.deadlineTime, tb = b.deadlineTime;
    if (ta != tb) {
      if (ta == null) return 1;
      if (tb == null) return -1;
      return ta.compareTo(tb);
    }
  } else if (da != null || db != null) {
    return da == null ? 1 : -1;
  }
  return a.createdAt.compareTo(b.createdAt);
}

/// Groups shown in the Task tab.
enum TaskGroup {
  overdue('Quá hạn'),
  today('Hôm nay'),
  next7('7 ngày tới'),
  later('Sau đó'),
  noDeadline('Không hạn'),
  closed('Đã đóng');

  const TaskGroup(this.label);

  final String label;
}

TaskGroup groupOf(Task t, DateTime now) {
  if (t.isClosed) return TaskGroup.closed;
  if (t.isOverdue(now)) return TaskGroup.overdue;
  final day = t.deadlineDay;
  if (day == null) return TaskGroup.noDeadline;
  final diff = daysBetween(now, day);
  if (diff <= 0) return TaskGroup.today;
  if (diff <= 7) return TaskGroup.next7;
  return TaskGroup.later;
}

/// Filters in the Task tab.
enum TaskFilter {
  all('Tất cả'),
  overdue('Quá hạn'),
  today('Hôm nay'),
  upcoming('Sắp tới'),
  noDeadline('Không hạn'),
  closed('Đã đóng');

  const TaskFilter(this.label);

  final String label;

  bool matches(Task t, DateTime now) => switch (this) {
    TaskFilter.all => true,
    TaskFilter.overdue => t.isOverdue(now),
    TaskFilter.today =>
      !t.isClosed &&
          t.deadlineDay != null &&
          isSameDay(t.deadlineDay!, now) &&
          !t.isOverdue(now),
    TaskFilter.upcoming =>
      !t.isClosed &&
          t.deadlineDay != null &&
          daysBetween(now, t.deadlineDay!) > 0,
    TaskFilter.noDeadline => !t.isClosed && t.deadlineDate == null,
    TaskFilter.closed => t.isClosed,
  };
}

/// The Group that counts for [t]: null when it has none, or when its Group
/// was deleted or belongs to another Project (two devices can disagree for
/// a while). [groups] holds live Groups only.
String? effectiveGroupId(Task t, Map<String, ProjectGroup> groups) {
  final g = groups[t.groupId];
  return g != null && t.projectId != null && g.projectId == t.projectId
      ? g.id
      : null;
}

/// Project filter: all, none, one Project, one Group, or the Tasks of a
/// Project in no Group.
sealed class ProjectFilter {
  const ProjectFilter();

  bool matches(Task t, Map<String, ProjectGroup> groups);

  /// Project new Tasks go to while this filter is on.
  String? get projectId => null;

  /// Group new Tasks go to while this filter is on.
  String? get groupId => null;
}

class AllProjects extends ProjectFilter {
  const AllProjects();

  @override
  bool matches(Task t, Map<String, ProjectGroup> groups) => true;

  @override
  bool operator ==(Object other) => other is AllProjects;

  @override
  int get hashCode => 0;
}

class NoProject extends ProjectFilter {
  const NoProject();

  @override
  bool matches(Task t, Map<String, ProjectGroup> groups) => t.projectId == null;

  @override
  bool operator ==(Object other) => other is NoProject;

  @override
  int get hashCode => 1;
}

class OneProject extends ProjectFilter {
  const OneProject(this.id);

  final String id;

  @override
  String get projectId => id;

  @override
  bool matches(Task t, Map<String, ProjectGroup> groups) => t.projectId == id;

  @override
  bool operator ==(Object other) => other is OneProject && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

class OneGroup extends ProjectFilter {
  const OneGroup(this.projectId, this.id);

  @override
  final String projectId;
  final String id;

  @override
  String get groupId => id;

  @override
  bool matches(Task t, Map<String, ProjectGroup> groups) =>
      t.projectId == projectId && effectiveGroupId(t, groups) == id;

  @override
  bool operator ==(Object other) =>
      other is OneGroup && other.projectId == projectId && other.id == id;

  @override
  int get hashCode => Object.hash(projectId, id);
}

/// Chưa phân nhóm: Tasks of [projectId] that are in no Group.
class NoGroup extends ProjectFilter {
  const NoGroup(this.projectId);

  @override
  final String projectId;

  @override
  bool matches(Task t, Map<String, ProjectGroup> groups) =>
      t.projectId == projectId && effectiveGroupId(t, groups) == null;

  @override
  bool operator ==(Object other) =>
      other is NoGroup && other.projectId == projectId;

  @override
  int get hashCode => Object.hash('none', projectId);
}

/// Text for a Project and Group, e.g. `Công ty › Báo cáo`.
String projectGroupName(String project, String? group) =>
    group == null ? project : '$project › $group';

/// `Công ty › Báo cáo`, `Công ty`, or null for Không thuộc Project.
String? projectLabelOf(
  Task t,
  Map<String, Project> projects,
  Map<String, ProjectGroup> groups,
) {
  final p = projects[t.projectId];
  if (p == null) return null;
  return projectGroupName(p.name, groups[effectiveGroupId(t, groups)]?.name);
}

/// ARGB of the Task's Group, else of its Project, else null.
int? projectColorOf(
  Task t,
  Map<String, Project> projects,
  Map<String, ProjectGroup> groups,
) => groups[effectiveGroupId(t, groups)]?.color ?? projects[t.projectId]?.color;

/// First palette color not yet used in the Project (by the Project itself
/// or its other Groups), so Groups side by side look different.
int nextGroupColor(List<int> palette, int projectColor, List<int> taken) {
  final used = {projectColor, ...taken};
  for (final c in palette) {
    if (!used.contains(c)) return c;
  }
  return palette[taken.length % palette.length];
}

/// What a calendar dot stands for; each has its own color, the same as
/// the Task's tick box: red overdue, dark open, red Failed, green Success,
/// grey Pass.
enum DotKind { overdue, open, failed, success, pass }

DotKind dotKindOf(Task t, DateTime now) => switch (t.status) {
  TaskStatus.open => t.isOverdue(now) ? DotKind.overdue : DotKind.open,
  TaskStatus.success => DotKind.success,
  TaskStatus.failed => DotKind.failed,
  TaskStatus.pass => DotKind.pass,
};

/// One dot per Task of a day, what needs attention first.
List<DotKind> dayDots(Iterable<Task> tasks, DateTime now) =>
    [for (final t in tasks) dotKindOf(t, now)]
      ..sort((a, b) => a.index - b.index);

/// Day summary used by calendar cells.
class DaySummary {
  DaySummary(this.tasks, DateTime now)
    : open = tasks.where((t) => !t.isClosed && !t.isOverdue(now)).length,
      overdue = tasks.where((t) => t.isOverdue(now)).length,
      closed = tasks.where((t) => t.isClosed).length;

  final List<Task> tasks;
  final int open;
  final int overdue;
  final int closed;
}

/// Note limit, in stored characters (the Quill JSON, not the visible
/// text), so a Note still fits one Sheet cell of 50 000 characters.
const noteMaxLength = 48000;

/// Warn from here, so there is room to finish the sentence.
const noteWarnLength = 42000;
