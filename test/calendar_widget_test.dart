import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/background/device.dart';
import 'package:tick_and_task/data/db/database.dart';
import 'package:tick_and_task/data/repository.dart';
import 'package:tick_and_task/domain/task_rules.dart';
import 'package:tick_and_task/features/day/day_note.dart';
import 'package:tick_and_task/widget/calendar_widget.dart';

import 'helpers.dart';

void main() {
  final now = DateTime(2026, 11, 12, 9, 41);

  test('Dots: one per Task, by status, what needs attention first', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final repo = Repository(db, clock: () => now);
    Future<String> add(String title, String date, [String? time]) =>
        repo.createTask(title: title, deadlineDate: date, deadlineTime: time);
    final done = await add('Xong', '2026-11-12');
    final failed = await add('Hỏng', '2026-11-12');
    final pass = await add('Bỏ qua', '2026-11-12');
    await add('Mở', '2026-11-12', '17:00');
    await add('Trễ', '2026-11-12', '08:00');
    await repo.setStatus([done], TaskStatus.success);
    await repo.setStatus([failed], TaskStatus.failed);
    await repo.setStatus([pass], TaskStatus.pass);
    final tasks = await repo.watchTasks().first;
    expect(dayDots(tasks, now), [
      DotKind.overdue,
      DotKind.open,
      DotKind.failed,
      DotKind.success,
      DotKind.pass,
    ]);
  });

  test('Lịch widget: month grid, Note and Task rings, the picked day', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final repo = Repository(db, clock: () => now);
    final a = await repo.createTask(
      title: 'Nộp báo cáo',
      deadlineDate: '2026-11-12',
      deadlineTime: '17:00',
    );
    await repo.createTask(title: 'Gọi khách', deadlineDate: '2026-11-12');
    await repo.createTask(title: 'Khác tháng', deadlineDate: '2026-12-03');
    await repo.setStatus([a], TaskStatus.success);
    await repo.setDayNote('2026-11-12', 'Sinh nhật', 0xFFD23F7A);
    await repo.setDayNote('2026-11-20', '', 0xFF2E9E5B);
    final notes = {for (final n in await repo.watchDayNotes().first) n.id: n};

    final c = buildCalendarWidget(
      tasks: await repo.watchTasks().first,
      notes: notes,
      now: now,
      state: CalendarWidgetState.today(now),
    );
    expect(c['title'], 'Tháng 11 2026');
    expect(c['weekdays'], ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN']);
    final cells = (c['cells']! as List).cast<Map<String, Object?>>();
    expect(cells.length, (c['weeks']! as int) * 7);
    // November 2026 starts on a Sunday: 6 weeks, Monday 26/10 first.
    expect(c['weeks'], 6);
    expect(cells.first['date'], '2026-10-26');
    expect(cells.first['in'], isFalse);

    final today = cells.firstWhere((x) => x['date'] == '2026-11-12');
    expect(today['today'], isTrue);
    expect(today['sel'], isTrue);
    expect(today['ring'], 0xFFD23F7A);
    expect(today['mark'], DotKind.open.index);
    expect(today['segs'], [1, 0, 0, 1]);
    final ringed = cells.firstWhere((x) => x['date'] == '2026-11-20');
    expect(ringed['ring'], 0xFF2E9E5B);
    expect(ringed['mark'], isNull);
    expect(ringed['segs'], [0, 0, 0, 0]);
    expect(cells.firstWhere((x) => x['date'] == '2026-11-13')['ring'], isNull);

    final day = c['day']! as Map<String, Object?>;
    expect(day['date'], '2026-11-12');
    expect(day['title'], 'T5, 12/11 · 1/2 việc chưa xong');
    expect(day['note'], 'Sinh nhật');
    expect(day['noteColor'], 0xFFD23F7A);
    final rows = (day['tasks']! as List).cast<Map<String, Object?>>();
    expect(rows.map((r) => r['title']), ['Gọi khách', 'Nộp báo cáo']);
    expect(rows.last['kind'], DotKind.success.index);
    expect(rows.last['meta'], '17:00');
  });

  test('Lịch widget state: moves, and falls back to today when stale', () {
    final s = CalendarWidgetState.today(now);
    final next = s.shift(1, now);
    expect(next.month, DateTime(2026, 12));
    expect(next.selected, DateTime(2026, 12));
    // Back in this month, today is picked again.
    expect(next.shift(-1, now).selected, DateTime(2026, 11, 12));

    final picked = s.pick(DateTime(2027, 1, 5), now);
    final read = CalendarWidgetState.decode(picked.encode(), now);
    expect(read.month, DateTime(2027));
    expect(read.selected, DateTime(2027, 1, 5));

    final later = now.add(
      CalendarWidgetState.stale + const Duration(minutes: 1),
    );
    expect(
      CalendarWidgetState.decode(picked.encode(), later).selected,
      DateTime(later.year, later.month, later.day),
    );
    expect(CalendarWidgetState.decode('not json', now).selected, s.selected);
    expect(CalendarWidgetState.decode(null, now).month, DateTime(2026, 11));
  });

  test('Default ring color is the same in the app and from the widget', () {
    expect(defaultDayNoteColor, defaultDayNoteArgb);
  });

  test('Task meta on the widget hides an empty project', () {
    // A Task without a time or Project has no meta line.
    final t = Task(
      id: 'x',
      title: '',
      status: TaskStatus.open,
      deadlineDate: '2026-11-12',
      note: '',
      noteText: '',
      createdAt: 0,
      updatedAt: 0,
      dirty: false,
    );
    final c = buildCalendarWidget(
      tasks: [t],
      notes: const {},
      now: now,
      state: CalendarWidgetState.today(now),
    );
    final row = ((c['day']! as Map)['tasks']! as List).single as Map;
    expect(row['title'], '(Chưa có tên)');
    expect(row['meta'], '');
    expect((c['day']! as Map)['note'], isNull);
  });

  test(
    'buildCalendarWidget populates month, today, and days for every grid cell including adjacent months',
    () {
      final localNow = DateTime(2026, 11, 12, 9, 41);
      final novTask = Task(
        id: 't-nov',
        title: 'Việc tháng 11',
        status: TaskStatus.open,
        deadlineDate: '2026-11-12',
        note: '',
        noteText: '',
        createdAt: 0,
        updatedAt: 0,
        dirty: false,
      );
      final decTask = Task(
        id: 't-dec',
        title: 'Việc tháng 12',
        status: TaskStatus.open,
        deadlineDate: '2026-12-01',
        note: '',
        noteText: '',
        createdAt: 0,
        updatedAt: 0,
        dirty: false,
      );
      final octTask = Task(
        id: 't-oct',
        title: 'Việc tháng 10',
        status: TaskStatus.open,
        deadlineDate: '2026-10-30',
        note: '',
        noteText: '',
        createdAt: 0,
        updatedAt: 0,
        dirty: false,
      );
      const decNote = DayNote(
        id: '2026-12-01',
        body: 'Đầu tháng 12',
        color: 0xFF8A4FD8,
        updatedAt: 0,
        dirty: false,
      );

      final c = buildCalendarWidget(
        tasks: [novTask, decTask, octTask],
        notes: const {'2026-12-01': decNote},
        now: localNow,
        state: CalendarWidgetState.today(localNow),
      );

      expect(c['month'], '2026-11');
      expect(c['today'], '2026-11-12');

      final cells = c['cells']! as List;
      final days = c['days']! as Map<String, Object?>;
      expect(days.length, cells.length);
      for (final raw in cells) {
        final cell = raw! as Map;
        expect(days.containsKey(cell['date']), isTrue);
      }

      expect(c['day'], equals(days['2026-11-12']));

      final decDay = days['2026-12-01']! as Map<String, Object?>;
      expect(decDay['note'], 'Đầu tháng 12');
      expect(decDay['noteColor'], 0xFF8A4FD8);
      final decRows = decDay['tasks']! as List;
      expect(decRows, hasLength(1));
      expect((decRows.single! as Map)['title'], 'Việc tháng 12');

      final octDay = days['2026-10-30']! as Map<String, Object?>;
      final octRows = octDay['tasks']! as List;
      expect(octRows, hasLength(1));
      expect((octRows.single! as Map)['title'], 'Việc tháng 10');
    },
  );

  test(
    'resolveCalendarWidgetState handles direct taps, _local=1 without double-shifting, and calrefresh',
    () {
      final localNow = DateTime(2026, 11, 12, 9, 41);
      final base = CalendarWidgetState.today(localNow);

      final picked = resolveCalendarWidgetState(
        base,
        Uri.parse('tickandtask://calday?date=2026-11-20'),
        localNow,
      );
      expect(picked.month, DateTime(2026, 11));
      expect(picked.selected, DateTime(2026, 11, 20));

      final nextMonth = resolveCalendarWidgetState(
        base,
        Uri.parse('tickandtask://calmonth?shift=1'),
        localNow,
      );
      expect(nextMonth.month, DateTime(2026, 12));
      expect(nextMonth.selected, DateTime(2026, 12, 1));

      final prevMonth = resolveCalendarWidgetState(
        base,
        Uri.parse('tickandtask://calmonth?shift=-1'),
        localNow,
      );
      expect(prevMonth.month, DateTime(2026, 10));
      expect(prevMonth.selected, DateTime(2026, 10, 1));

      final backToday = resolveCalendarWidgetState(
        nextMonth,
        Uri.parse('tickandtask://caltoday'),
        localNow,
      );
      expect(backToday.month, DateTime(2026, 11));
      expect(backToday.selected, DateTime(2026, 11, 12));

      final preAppliedDec = CalendarWidgetState(
        month: DateTime(2026, 12),
        selected: DateTime(2026, 12, 1),
        at: localNow,
      );
      final localShifted = resolveCalendarWidgetState(
        preAppliedDec,
        Uri.parse('tickandtask://calmonth?shift=1&_local=1'),
        localNow,
      );
      expect(localShifted.month, DateTime(2026, 12));
      expect(localShifted.selected, DateTime(2026, 12, 1));

      final localDay = resolveCalendarWidgetState(
        preAppliedDec,
        Uri.parse('tickandtask://calday?date=2026-12-05&_local=1'),
        localNow,
      );
      expect(localDay.month, DateTime(2026, 12));
      expect(localDay.selected, DateTime(2026, 12, 1));

      final refreshed = resolveCalendarWidgetState(
        preAppliedDec,
        Uri.parse('tickandtask://calrefresh'),
        localNow,
      );
      expect(refreshed.month, DateTime(2026, 12));
      expect(refreshed.selected, DateTime(2026, 12, 1));
    },
  );

  test(
    'CalendarWidgetState.decode tolerates small future clock skew and rejects stale or corrupt state',
    () {
      final localNow = DateTime(2026, 11, 12, 9, 41);

      final nearFuture = CalendarWidgetState(
        month: DateTime(2026, 12),
        selected: DateTime(2026, 12, 4),
        at: localNow.add(const Duration(seconds: 3)),
      );
      final decodedNear = CalendarWidgetState.decode(
        nearFuture.encode(),
        localNow,
      );
      expect(decodedNear.month, DateTime(2026, 12));
      expect(decodedNear.selected, DateTime(2026, 12, 4));

      final farFuture = CalendarWidgetState(
        month: DateTime(2026, 12),
        selected: DateTime(2026, 12, 4),
        at: localNow.add(const Duration(seconds: 10)),
      );
      final decodedFar = CalendarWidgetState.decode(
        farFuture.encode(),
        localNow,
      );
      expect(decodedFar.month, DateTime(2026, 11));
      expect(decodedFar.selected, DateTime(2026, 11, 12));

      final staleState = CalendarWidgetState(
        month: DateTime(2026, 12),
        selected: DateTime(2026, 12, 4),
        at: localNow.subtract(const Duration(hours: 1, minutes: 1)),
      );
      final decodedStale = CalendarWidgetState.decode(
        staleState.encode(),
        localNow,
      );
      expect(decodedStale.month, DateTime(2026, 11));
      expect(decodedStale.selected, DateTime(2026, 11, 12));

      final decodedCorrupt = CalendarWidgetState.decode(
        '{"month":"bad","selected":"nope","at":"x"}',
        localNow,
      );
      expect(decodedCorrupt.month, DateTime(2026, 11));
      expect(decodedCorrupt.selected, DateTime(2026, 11, 12));
    },
  );

  test(
    'buildCalendarWidget caches ±2 months with exact mark priority and hasData',
    () async {
      final localNow = DateTime(2026, 11, 12, 9, 41);
      final db = memoryDb();
      addTearDown(db.close);
      final repo = Repository(db, clock: () => localNow);
      final t1 = await repo.createTask(
        title: 'Đã xong',
        deadlineDate: '2027-01-10',
      );
      await repo.setStatus([t1], TaskStatus.success);
      await repo.createTask(
        title: 'Trễ',
        deadlineDate: '2027-01-10',
        deadlineTime: '08:00',
      );
      await repo.setDayNote('2026-09-15', 'Ghi chú tháng 9', 0xFF2E9E5B);
      // Outside ±2 months window around Nov 2026 (Sep..Jan): should not bloat cache.
      await repo.createTask(title: 'Xa', deadlineDate: '2027-06-01');

      final notes = {for (final n in await repo.watchDayNotes().first) n.id: n};
      final c = buildCalendarWidget(
        tasks: await repo.watchTasks().first,
        notes: notes,
        now: localNow,
        state: CalendarWidgetState.today(localNow),
      );
      expect(c['updatedAt'], localNow.millisecondsSinceEpoch);
      expect(c['stateAt'], localNow.millisecondsSinceEpoch);

      final cache = c['cache']! as Map<String, Object?>;
      expect(cache.containsKey('2027-01-10'), isTrue);
      expect(cache.containsKey('2026-09-15'), isTrue);
      expect(cache.containsKey('2027-06-01'), isFalse);

      final janDay = cache['2027-01-10']! as Map<String, Object?>;
      expect(janDay['hasData'], isTrue);
      // Trễ / Open task takes priority over Success in mark even if created later.
      expect(janDay['mark'], DotKind.open.index);
    },
  );

  test(
    'buildCalendarWidget always emits 6 full weeks (42 cells), cell counts, and up to 50 tasks per day',
    () async {
      final localNow = DateTime(2026, 12, 1, 9, 41);
      final db = memoryDb();
      addTearDown(db.close);
      final repo = Repository(db, clock: () => localNow);
      for (var i = 1; i <= 52; i++) {
        final hh = (i % 24).toString().padLeft(2, '0');
        await repo.createTask(
          title: 'Việc $i',
          deadlineDate: '2026-12-01',
          deadlineTime: '$hh:00',
        );
      }
      final c = buildCalendarWidget(
        tasks: await repo.watchTasks().first,
        notes: const {},
        now: localNow,
        state: CalendarWidgetState.today(localNow),
      );
      // December 2026 is a 5-week month naturally, must pad to 6 weeks (42 cells).
      expect(c['weeks'], 6);
      final cells = (c['cells']! as List).cast<Map<String, Object?>>();
      expect(cells.length, 42);
      final dayCell = cells.firstWhere((x) => x['date'] == '2026-12-01');
      expect(dayCell['total'], 52);
      expect(dayCell['open'], 52);
      final day = c['day']! as Map<String, Object?>;
      expect(day['total'], 52);
      expect(day['open'], 52);
      expect((day['tasks']! as List).length, calendarWidgetTaskRows);
      expect(day['more'], 2);
    },
  );

  test(
    'buildCalendarWidget includes task note, truncation flag, project color, and status',
    () async {
      final localNow = DateTime(2026, 11, 12, 9, 41);
      final db = memoryDb();
      addTearDown(db.close);
      final repo = Repository(db, clock: () => localNow);
      final pId = await repo.createProject('Công ty', 0xFF1E66D0);
      final longNote = 'A' * 650;
      final t = Task(
        id: 't-detail',
        title: 'Gửi đề xuất',
        projectId: pId,
        deadlineDate: '2026-11-12',
        deadlineTime: '14:30',
        status: TaskStatus.failed,
        note: '',
        noteText: longNote,
        createdAt: 0,
        updatedAt: 0,
        dirty: false,
      );
      final projects = {
        for (final p in await repo.watchProjects().first) p.id: p,
      };
      final c = buildCalendarWidget(
        tasks: [t],
        notes: const {},
        now: localNow,
        state: CalendarWidgetState.today(localNow),
        projects: projects,
      );
      final row = ((c['day']! as Map)['tasks']! as List).single as Map;
      expect(row['date'], '2026-11-12');
      expect(row['time'], '14:30');
      expect(row['project'], 'Công ty');
      expect(row['projectColor'], 0xFF1E66D0);
      expect(row['status'], 'failed');
      expect(row['kind'], DotKind.failed.index);
      expect((row['note']! as String).length, 600);
      expect(row['noteTruncated'], isTrue);
    },
  );

  test('resolveWidgetReschedule computes tomorrow, week, and clear', () {
    final localNow = DateTime(2026, 11, 12, 9, 41);
    Task makeTask(String date, [String? time]) => Task(
      id: 't1',
      title: 'Test',
      status: TaskStatus.open,
      deadlineDate: date,
      deadlineTime: time,
      note: '',
      noteText: '',
      createdAt: 0,
      updatedAt: 0,
      dirty: false,
    );

    expect(
      resolveWidgetReschedule(
        makeTask('2026-11-12', '09:00'),
        'tomorrow',
        localNow,
      ),
      ('2026-11-13', '09:00'),
    );
    expect(
      resolveWidgetReschedule(
        makeTask('2026-11-20', '15:00'),
        'week',
        localNow,
      ),
      ('2026-11-27', '15:00'),
    );
    // Past due date +1 week moves from today instead of staying in the past.
    expect(
      resolveWidgetReschedule(makeTask('2026-11-01'), 'week', localNow),
      ('2026-11-19', null),
    );
    expect(
      resolveWidgetReschedule(
        makeTask('2026-11-12', '09:00'),
        'clear',
        localNow,
      ),
      (null, null),
    );
    expect(
      resolveWidgetReschedule(makeTask('2026-11-12'), 'bogus', localNow),
      isNull,
    );
  });
}
