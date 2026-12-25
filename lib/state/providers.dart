import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app/layout.dart';
import '../app/sizes.dart';
import '../core/dates.dart';
import '../core/text.dart';
import '../data/accounts.dart';
import '../data/db/database.dart';
import '../data/repository.dart';
import '../services/link_title.dart';
import '../data/settings.dart';
import '../domain/stats.dart';
import '../domain/task_rules.dart';

// ------------------------------------------------------------ environment

/// Overridden in main() once SharedPreferences is loaded.
final sharedPrefsProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('sharedPrefsProvider must be overridden'),
);

final clockProvider = Provider<Clock>((ref) => DateTime.now);

/// Reads a web page title for a new link; tests turn it off.
final linkTitleFetcherProvider = Provider<Future<String?> Function(String)>(
  (ref) => fetchLinkTitle,
);

final layoutSpecProvider = Provider<LayoutSpec>((ref) => const LayoutSpec());

/// Base size parameters; every component size derives from these.
final sizeParamsProvider = Provider<SizeParams>((ref) => const SizeParams());

/// Ticks every minute so overdue states refresh without user input.
final _minuteProvider = StreamProvider<DateTime>((ref) async* {
  final clock = ref.watch(clockProvider);
  yield clock();
  yield* Stream.periodic(const Duration(minutes: 1), (_) => clock());
});

final nowProvider = Provider<DateTime>((ref) {
  ref.watch(_minuteProvider);
  return ref.watch(clockProvider)();
});

// ------------------------------------------------------------ settings

class SettingsController extends Notifier<AppSettings> {
  @override
  AppSettings build() => AppSettings.load(ref.watch(sharedPrefsProvider));

  void update(AppSettings Function(AppSettings) change) {
    state = change(state);
    state.save(ref.read(sharedPrefsProvider));
  }

  List<double> ratiosFor(String id) =>
      state.paneRatios[id] ??
      ref.read(layoutSpecProvider).defaultRatios[id] ??
      const [1];

  void setRatios(String id, List<double> ratios) =>
      update((s) => s.copyWith(paneRatios: {...s.paneRatios, id: ratios}));

  void resetLayout() => update((s) => s.copyWith(paneRatios: const {}));
}

final settingsProvider = NotifierProvider<SettingsController, AppSettings>(
  SettingsController.new,
);

// ------------------------------------------------------------ data

class AccountController extends Notifier<String?> {
  @override
  String? build() => Accounts.current(ref.watch(sharedPrefsProvider));

  Future<void> set(String? email) async {
    await Accounts.setCurrent(ref.read(sharedPrefsProvider), email);
    state = email;
  }
}

/// Email of the signed-in Google account, or null.
final accountProvider = NotifierProvider<AccountController, String?>(
  AccountController.new,
);

/// Opens a database by file name; tests swap in an in-memory one.
final databaseOpenerProvider = Provider<AppDatabase Function(String name)>(
  (ref) => AppDatabase.named,
);

/// The database of the current account. Switching account closes it and
/// opens the other account's file.
final databaseProvider = Provider<AppDatabase>((ref) {
  final name = Accounts.dbName(ref.watch(accountProvider));
  final db = ref.watch(databaseOpenerProvider)(name);
  ref.onDispose(db.close);
  return db;
});

final repositoryProvider = Provider<Repository>(
  (ref) =>
      Repository(ref.watch(databaseProvider), clock: ref.watch(clockProvider)),
);

final tasksProvider = StreamProvider<List<Task>>(
  (ref) => ref.watch(repositoryProvider).watchTasks(),
);

final projectsProvider = StreamProvider<List<Project>>(
  (ref) => ref.watch(repositoryProvider).watchProjects(),
);

final projectMapProvider = Provider<Map<String, Project>>(
  (ref) => {
    for (final p in ref.watch(projectsProvider).value ?? const <Project>[])
      p.id: p,
  },
);

final groupsProvider = StreamProvider<List<ProjectGroup>>(
  (ref) => ref.watch(repositoryProvider).watchGroups(),
);

/// Live Groups by id.
final groupMapProvider = Provider<Map<String, ProjectGroup>>(
  (ref) => {
    for (final g in ref.watch(groupsProvider).value ?? const <ProjectGroup>[])
      g.id: g,
  },
);

/// Groups of each Project, in display order.
final groupsByProjectProvider = Provider<Map<String, List<ProjectGroup>>>((
  ref,
) {
  final map = <String, List<ProjectGroup>>{};
  for (final g in ref.watch(groupsProvider).value ?? const <ProjectGroup>[]) {
    (map[g.projectId] ??= []).add(g);
  }
  return map;
});

final extrasProvider = StreamProvider<Map<String, TaskExtras>>(
  (ref) => ref.watch(repositoryProvider).watchExtras(),
);

final dirtyCountProvider = StreamProvider<int>(
  (ref) => ref.watch(repositoryProvider).watchDirtyCount(),
);

final taskProvider = StreamProvider.family<Task?, String>(
  (ref, id) => ref.watch(repositoryProvider).watchTask(id),
);

final linksProvider = StreamProvider.family<List<TaskLink>, String>(
  (ref, id) => ref.watch(repositoryProvider).watchLinks(id),
);

final imagesProvider = StreamProvider.family<List<TaskImage>, String>(
  (ref, id) => ref.watch(repositoryProvider).watchImages(id),
);

final messagesProvider = StreamProvider.family<List<TaskMessage>, String>(
  (ref, id) => ref.watch(repositoryProvider).watchMessages(id),
);

/// Every live message, for scheduling notifications.
final allMessagesProvider = StreamProvider<List<TaskMessage>>(
  (ref) => ref.watch(repositoryProvider).watchAllMessages(),
);

final historyProvider = StreamProvider.family<List<DeadlineChange>, String>(
  (ref, id) => ref.watch(repositoryProvider).watchHistory(id),
);

/// Notes of days, by `yyyy-MM-dd`.
final dayNotesProvider = StreamProvider<Map<String, DayNote>>(
  (ref) => ref
      .watch(repositoryProvider)
      .watchDayNotes()
      .map((notes) => {for (final n in notes) n.id: n}),
);

final dayNoteMapProvider = Provider<Map<String, DayNote>>(
  (ref) => ref.watch(dayNotesProvider).value ?? const {},
);

// ------------------------------------------------------------ UI state

/// A plain value the UI sets.
class Value<T> extends Notifier<T> {
  Value(this._initial);

  final T _initial;

  @override
  T build() => _initial;

  void set(T value) => state = value;
}

/// Top-level tabs shown in the bottom bar (phones) and navigation rail
/// (Desktop). [today] opens the focused Hôm nay view on both form factors.
enum AppTab { today, calendar, tasks, projects, settings }

final tabProvider = NotifierProvider<Value<AppTab>, AppTab>(
  () => Value(AppTab.today),
);

/// Text shared from another app, waiting for the shell to open Thêm Task.
typedef SharedDraft = ({String title, String? link});

final pendingShareProvider =
    NotifierProvider<Value<SharedDraft?>, SharedDraft?>(() => Value(null));

/// A day opened from the "Lịch" widget, with what to open on it:
/// `add` Thêm Task, `note` Note ngày, `day` just the day.
typedef DayRequest = ({String action, DateTime day});

final pendingDayRequestProvider =
    NotifierProvider<Value<DayRequest?>, DayRequest?>(() => Value(null));

class SelectedDate extends Notifier<DateTime> {
  @override
  DateTime build() => dateOnly(ref.read(clockProvider)());

  void set(DateTime day) {
    state = dateOnly(day);
    ref.read(visibleMonthProvider.notifier).show(state);
  }
}

final selectedDateProvider = NotifierProvider<SelectedDate, DateTime>(
  SelectedDate.new,
);

class VisibleMonth extends Notifier<DateTime> {
  @override
  DateTime build() {
    final d = ref.read(clockProvider)();
    return DateTime(d.year, d.month);
  }

  void show(DateTime day) => state = DateTime(day.year, day.month);

  void shift(int months) => state = DateTime(state.year, state.month + months);
}

final visibleMonthProvider = NotifierProvider<VisibleMonth, DateTime>(
  VisibleMonth.new,
);

final selectedTaskProvider = NotifierProvider<Value<String?>, String?>(
  () => Value(null),
);

/// Mobile: calendar folded into a week strip above the day's tasks.
final calendarCollapsedProvider = NotifierProvider<Value<bool>, bool>(
  () => Value(false),
);

/// Column 2 on Desktop: the selected day, or Tasks without a Deadline.
final showNoDeadlineProvider = NotifierProvider<Value<bool>, bool>(
  () => Value(false),
);

final calendarProjectFilterProvider =
    NotifierProvider<Value<ProjectFilter>, ProjectFilter>(
      () => Value(const AllProjects()),
    );

final taskFilterProvider = NotifierProvider<Value<TaskFilter>, TaskFilter>(
  () => Value(TaskFilter.all),
);

final taskProjectFilterProvider =
    NotifierProvider<Value<ProjectFilter>, ProjectFilter>(
      () => Value(const AllProjects()),
    );

final taskSearchProvider = NotifierProvider<Value<String>, String>(
  () => Value(''),
);

/// Tasks picked in multi-select mode; empty when not selecting.
final selectionProvider = NotifierProvider<Value<Set<String>>, Set<String>>(
  () => Value(const {}),
);

// ------------------------------------------------------------ derived

/// Calendar: Tasks by `yyyy-MM-dd`, after the Project filter.
final tasksByDayProvider = Provider<Map<String, List<Task>>>((ref) {
  final filter = ref.watch(calendarProjectFilterProvider);
  final groups = ref.watch(groupMapProvider);
  final now = ref.watch(nowProvider);
  final map = <String, List<Task>>{};
  for (final t in ref.watch(tasksProvider).value ?? const <Task>[]) {
    if (t.deadlineDate == null || !filter.matches(t, groups)) continue;
    (map[t.deadlineDate!] ??= []).add(t);
  }
  for (final list in map.values) {
    list.sort((a, b) => compareForList(a, b, now));
  }
  return map;
});

/// List Task of the selected day. On today it also lists Tasks still open
/// from earlier days, under Quá hạn.
final dayTasksProvider = Provider<List<Task>>((ref) {
  final day = ref.watch(selectedDateProvider);
  final now = ref.watch(nowProvider);
  final filter = ref.watch(calendarProjectFilterProvider);
  final groups = ref.watch(groupMapProvider);
  final key = dateKey(day);
  final isToday = isSameDay(day, now);
  final list = [
    for (final t in ref.watch(tasksProvider).value ?? const <Task>[])
      if (filter.matches(t, groups) &&
          (t.deadlineDate == key ||
              (isToday &&
                  t.isOverdue(now) &&
                  t.deadlineDate!.compareTo(key) < 0)))
        t,
  ]..sort((a, b) => compareForList(a, b, now));
  return list;
});

final noDeadlineTasksProvider = Provider<List<Task>>((ref) {
  final filter = ref.watch(calendarProjectFilterProvider);
  final groups = ref.watch(groupMapProvider);
  return [
    for (final t in ref.watch(tasksProvider).value ?? const <Task>[])
      if (t.deadlineDate == null && !t.isClosed && filter.matches(t, groups)) t,
  ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
});

/// Task tab: filter, Project and search applied.
final browsedTasksProvider = Provider<List<Task>>((ref) {
  final now = ref.watch(nowProvider);
  final filter = ref.watch(taskFilterProvider);
  final project = ref.watch(taskProjectFilterProvider);
  final groups = ref.watch(groupMapProvider);
  // Accent-insensitive: "bao cao" finds "Báo cáo".
  final query = fold(ref.watch(taskSearchProvider).trim());
  final links = query.isEmpty
      ? const <String, String>{}
      : (ref.watch(_linkTextProvider).value ?? const {});
  final msgs = query.isEmpty
      ? const <String, String>{}
      : (ref.watch(_messageTextProvider).value ?? const {});
  return [
    for (final t in ref.watch(tasksProvider).value ?? const <Task>[])
      if (filter.matches(t, now) &&
          project.matches(t, groups) &&
          (query.isEmpty ||
              fold(t.title).contains(query) ||
              fold(t.noteText).contains(query) ||
              (links[t.id]?.contains(query) ?? false) ||
              (msgs[t.id]?.contains(query) ?? false)))
        t,
  ]..sort((a, b) => compareForList(a, b, now));
});

/// Lower-cased link URLs and titles per Task, for search.
final _linkTextProvider = StreamProvider<Map<String, String>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(
    db.taskLinks,
  )..where((l) => l.deletedAt.isNull())).watch().map((links) {
    final map = <String, String>{};
    for (final l in links) {
      map[l.taskId] = fold('${map[l.taskId] ?? ''} ${l.url} ${l.title ?? ''}');
    }
    return map;
  });
});

/// Lower-cased message bodies per Task, for search.
final _messageTextProvider = StreamProvider<Map<String, String>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(
    db.taskMessages,
  )..where((m) => m.deletedAt.isNull())).watch().map((messages) {
    final map = <String, String>{};
    for (final m in messages) {
      map[m.taskId] = fold('${map[m.taskId] ?? ''} ${m.body}');
    }
    return map;
  });
});

// ------------------------------------------------------------ today

/// Hôm nay screen: every Task whose Deadline is today, open ones first
/// (a passed time still counts as today), closed ones at the end.
final todayTasksProvider = Provider<List<Task>>((ref) {
  final now = ref.watch(nowProvider);
  final key = dateKey(now);
  return [
    for (final t in ref.watch(tasksProvider).value ?? const <Task>[])
      if (t.deadlineDate == key) t,
  ]..sort((a, b) => compareForList(a, b, now));
});

// ------------------------------------------------------------ stats

final _allHistoryProvider = StreamProvider<List<DeadlineChange>>(
  (ref) => ref.watch(repositoryProvider).watchAllHistory(),
);

final weekStatsProvider = Provider<WeekStats>(
  (ref) => weekStats(
    ref.watch(tasksProvider).value ?? const [],
    ref.watch(_allHistoryProvider).value ?? const [],
    ref.watch(nowProvider),
    mondayFirst: ref.watch(settingsProvider.select((s) => s.mondayFirst)),
  ),
);
