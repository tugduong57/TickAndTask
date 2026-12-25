import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/app/sizes.dart';
import 'package:tick_and_task/app/theme.dart';
import 'package:tick_and_task/data/db/database.dart';
import 'package:tick_and_task/features/calendar/calendar_pane.dart';
import 'package:tick_and_task/features/common/task_tile.dart';
import 'package:tick_and_task/features/common/undo.dart';
import 'package:tick_and_task/features/day/day_pane.dart';
import 'package:tick_and_task/features/detail/task_detail.dart';
import 'package:tick_and_task/features/today/today_page.dart';
import 'package:tick_and_task/state/providers.dart' hide Value;

import 'app_harness.dart';

void main() {
  testWidgets('Phone opens on Hôm nay: only today, closed ones inline', (
    tester,
  ) async {
    final app = await pumpApp(tester, size: const Size(400, 860));
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byType(TodayPage), findsOneWidget);
    expect(find.text('Nộp báo cáo tuần'), findsOneWidget);
    // Note preview shows without opening the Task.
    expect(find.text('Gửi trước 17h, kèm số liệu tuần 45.'), findsOneWidget);
    // Finished today: in the same list, no fold.
    expect(find.text('Họp kick-off dự án'), findsOneWidget);
    // Overdue and upcoming Tasks are not on this tab.
    expect(find.text('Quá hạn'), findsNothing);
    expect(find.text('Gia hạn domain'), findsNothing);
    expect(find.textContaining('Sắp tới'), findsNothing);
    expect(find.text('Review thiết kế'), findsNothing);
    await unmount(tester, app);
  });

  testWidgets('Phone calendar tab: month grid and today summary', (
    tester,
  ) async {
    final app = await pumpApp(tester, size: const Size(400, 860));
    await tester.tap(find.text('Lịch'));
    await tester.pumpAndSettle();
    expect(find.byType(MonthGrid), findsOneWidget);
    expect(find.text('Hôm nay: 2 việc chưa xong'), findsOneWidget);
    await unmount(tester, app);
  });

  testWidgets('Phone: swipe right ticks; swipe left does nothing', (
    tester,
  ) async {
    final app = await pumpApp(tester, size: const Size(400, 860));
    Future<Task> byTitle(String title) async => (await tester.runAsync(
      () => app.repo.watchTasks().first,
    ))!.firstWhere((t) => t.title == title);
    final before = (await tester.runAsync(
      () => app.repo.watchTasks().first,
    ))!.length;

    await tester.drag(
      find.text('Gửi hợp đồng cho khách'),
      const Offset(300, 0),
    );
    await tester.pumpAndSettle();
    expect(
      (await byTitle('Gửi hợp đồng cho khách')).status,
      TaskStatus.success,
    );

    // Moving a Task is never a swipe.
    await tester.drag(find.text('Nộp báo cáo tuần'), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect((await byTitle('Nộp báo cáo tuần')).deadlineDate, '2026-11-12');
    // Nothing on a phone swipe deletes.
    expect(
      await tester.runAsync(() => app.repo.watchTasks().first),
      hasLength(before),
    );
    await unmount(tester, app);
  });

  testWidgets('Phone detail opens read-only; the pencil edits', (tester) async {
    final app = await pumpApp(tester, size: const Size(400, 860));
    await tester.tap(find.text('Nộp báo cáo tuần'));
    await tester.pumpAndSettle();
    expect(find.text('Chi tiết'), findsOneWidget);
    expect(find.text('Thêm link'), findsNothing);
    // Only Success at the bottom; moving is in the ⋮ menu.
    expect(find.text('Sang mai'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byTooltip('Thêm'));
    await tester.pumpAndSettle();
    expect(find.text('Dời ngày…'), findsOneWidget);
    await tester.tap(find.text('Dời ngày…'));
    await tester.pumpAndSettle();
    expect(find.text('Đổi Deadline'), findsOneWidget);
    await tester.tapAt(const Offset(200, 40));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Sửa'));
    await tester.pumpAndSettle();
    expect(find.text('Sửa Task'), findsOneWidget);
    expect(find.text('Thêm link'), findsOneWidget);
    expect(find.byType(TextField), findsWidgets);
    await unmount(tester, app);
  });

  testWidgets(
    'Medium width: rail starts on Hôm nay; Lịch shows calendar and day list',
    (tester) async {
      final app = await pumpApp(tester, size: const Size(820, 760));
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(TodayPage), findsOneWidget);
      expect(find.byType(TaskDetailView), findsNothing);
      await tester.tap(find.text('Nộp báo cáo tuần'));
      await tester.pumpAndSettle();
      expect(find.byType(TaskDetailView), findsOneWidget);
      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pumpAndSettle();
      expect(find.byType(TodayPage), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Lịch'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(MonthGrid), findsOneWidget);
      expect(find.byType(DayPane), findsOneWidget);
      await unmount(tester, app);
    },
  );

  testWidgets(
    'Desktop 1440×900: Lịch cells hide task text and show status dots',
    (tester) async {
      final app = await pumpApp(tester, size: const Size(1440, 900));
      // Add many tasks on 2026-11-28 in one batch to verify "+n" overflow.
      await tester.runAsync(() async {
        final now = mockupNow.millisecondsSinceEpoch;
        await app.db.batch((b) {
          for (var i = 0; i < 28; i++) {
            b.insert(
              app.db.tasks,
              TasksCompanion.insert(
                id: 'many-$i',
                title: 'Nhiều việc $i',
                deadlineDate: const Value('2026-11-28'),
                status: TaskStatus.open,
                createdAt: now,
                updatedAt: now,
              ),
            );
          }
        });
      });
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Lịch'),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      for (final title in [
        'Nộp báo cáo tuần',
        'Gửi hợp đồng cho khách',
        'Họp kick-off dự án',
        'Đặt vé công tác',
        'Review thiết kế',
        'Nhiều việc 0',
      ]) {
        expect(
          find.descendant(
            of: find.byType(MonthGrid),
            matching: find.text(title),
          ),
          findsNothing,
          reason: title,
        );
      }

      // Today's cell (day 12) has 2 open dots + 1 success dot.
      final cell12 = find.ancestor(
        of: find.text('12'),
        matching: find.byType(DayCell),
      );
      final colors = AppColors.of(tester.element(find.byType(MonthGrid)));
      final dots12 = tester
          .widgetList<Container>(
            find.descendant(of: cell12, matching: find.byType(Container)),
          )
          .map((c) => c.decoration)
          .whereType<BoxDecoration>()
          .where((d) => d.shape == BoxShape.circle)
          .map((d) => d.color)
          .toList();
      expect(dots12, [colors.ink, colors.ink, colors.success]);

      // Busy day (day 28) overflows cleanly with a "+n" counter.
      final cell28 = find.ancestor(
        of: find.text('28'),
        matching: find.byType(DayCell),
      );
      expect(
        find.descendant(of: cell28, matching: find.textContaining('+')),
        findsOneWidget,
      );
      await unmount(tester, app);

      // Compact height + xlarge UI with DayNote and 28 tasks on Nov 16 never overflows.
      final tight = await pumpApp(
        tester,
        size: const Size(900, 560),
        settings: '{"uiSize":"xlarge"}',
      );
      await tester.runAsync(() async {
        final now = mockupNow.millisecondsSinceEpoch;
        await tight.db.batch((b) {
          for (var i = 0; i < 28; i++) {
            b.insert(
              tight.db.tasks,
              TasksCompanion.insert(
                id: 'tight-$i',
                title: 'Dày đặc $i',
                deadlineDate: const Value('2026-11-16'),
                status: TaskStatus.open,
                createdAt: now,
                updatedAt: now,
              ),
            );
          }
        });
      });
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Lịch'),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await unmount(tester, tight);
    },
  );

  testWidgets('Wide width: Desktop Hôm nay two panes and Lịch three panes', (
    tester,
  ) async {
    final app = await pumpApp(tester, size: const Size(1400, 860));
    expect(find.byType(TodayPage), findsOneWidget);
    expect(find.text('Chọn 1 Task để xem chi tiết'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Lịch'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MonthGrid), findsOneWidget);
    expect(find.byType(DayPane), findsOneWidget);
    expect(find.text('Chọn 1 Task để xem chi tiết'), findsOneWidget);
    await tester.tap(find.text('Nộp báo cáo tuần').last);
    await tester.pumpAndSettle();
    expect(find.byType(TaskDetailView), findsOneWidget);
    expect(find.text('Báo cáo T11'), findsOneWidget);
    expect(find.text('Đã dời 1 lần'), findsOneWidget);
    await unmount(tester, app);
  });

  testWidgets('Phone: picking a day folds the calendar into a week strip', (
    tester,
  ) async {
    final app = await pumpApp(tester, size: const Size(400, 860));
    await tester.tap(find.text('Lịch'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hôm nay: 2 việc chưa xong'));
    await tester.pumpAndSettle();
    expect(find.byType(WeekStrip), findsOneWidget);
    expect(find.text('Quá hạn'), findsOneWidget);
    expect(find.text('Gia hạn domain'), findsOneWidget);
    await unmount(tester, app);
  });

  testWidgets('Tick closes a Task and Hoàn tác reopens it', (tester) async {
    final app = await pumpApp(tester, size: const Size(1400, 860));
    final tick = find.descendant(
      of: find.ancestor(
        of: find.text('Gửi hợp đồng cho khách'),
        matching: find.byType(TaskTile),
      ),
      matching: find.byType(TickBox),
    );
    final tasks = await tester.runAsync(() => app.repo.watchTasks().first);
    final id = tasks!.firstWhere((t) => t.title == 'Gửi hợp đồng cho khách').id;

    await tester.tap(tick);
    await tester.pumpAndSettle();
    var task = await tester.runAsync(() => app.repo.getTask(id));
    expect(task!.status, TaskStatus.success);
    final undo = find.widgetWithText(SnackBarAction, 'Hoàn tác');
    expect(undo, findsOneWidget);

    await tester.tap(undo);
    await tester.pumpAndSettle();
    task = await tester.runAsync(() => app.repo.getTask(id));
    expect(task!.status, TaskStatus.open);
    await unmount(tester, app);
  });

  testWidgets('Hoàn tác bar hides by itself: 4 s on a phone', (tester) async {
    final app = await pumpApp(tester, size: const Size(400, 860));
    final tick = find.descendant(
      of: find.ancestor(
        of: find.text('Nộp báo cáo tuần'),
        matching: find.byType(TaskTile),
      ),
      matching: find.byType(TickBox),
    );
    await tester.tap(tick);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.widgetWithText(SnackBarAction, 'Hoàn tác'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.widgetWithText(SnackBarAction, 'Hoàn tác'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(SnackBarAction, 'Hoàn tác'), findsNothing);
    // Still undoable after the bar is gone (Ctrl+Z on Desktop).
    expect(app.container.read(undoProvider).canUndo, isTrue);
    await unmount(tester, app);
  });

  testWidgets('Ticks in a row join one bar; Hoàn tác reopens them all', (
    tester,
  ) async {
    final app = await pumpApp(tester, size: const Size(1400, 860));
    final tasks = await tester.runAsync(() => app.repo.watchTasks().first);
    Finder tickOf(String title) => find.descendant(
      of: find.ancestor(of: find.text(title), matching: find.byType(TaskTile)),
      matching: find.byType(TickBox),
    );
    const titles = ['Gửi hợp đồng cho khách', 'Nộp báo cáo tuần'];
    for (final t in titles) {
      await tester.tap(tickOf(t).first);
      await tester.pumpAndSettle();
    }
    expect(find.text('Đã xong 2 Task'), findsOneWidget);
    await tester.tap(find.widgetWithText(SnackBarAction, 'Hoàn tác'));
    await tester.pumpAndSettle();
    for (final t in titles) {
      final id = tasks!.firstWhere((x) => x.title == t).id;
      final task = await tester.runAsync(() => app.repo.getTask(id));
      expect(task!.status, TaskStatus.open, reason: t);
    }
    await unmount(tester, app);
  });

  testWidgets('Thêm Task: Enter saves and keeps the sheet open', (
    tester,
  ) async {
    final app = await pumpApp(tester, size: const Size(400, 860), seed: false);
    await tester.tap(find.byTooltip('Thêm Task'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Mua quà');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Đã thêm 1'), findsOneWidget);
    final tasks = await tester.runAsync(() => app.repo.watchTasks().first);
    expect(tasks!.single.title, 'Mua quà');
    expect(tasks.single.deadlineDate, '2026-11-12');
    await unmount(tester, app);
  });

  testWidgets('Larger UI size switches to a simpler layout sooner', (
    tester,
  ) async {
    // 1100 px is three panes at Vừa, two at Rất lớn.
    var app = await pumpApp(tester, size: const Size(1100, 800));
    expect(find.text('Chọn 1 Task để xem chi tiết'), findsOneWidget);
    await unmount(tester, app);

    app = await pumpApp(
      tester,
      size: const Size(1100, 800),
      settings: '{"uiSize":"xlarge"}',
    );
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.text('Chọn 1 Task để xem chi tiết'), findsNothing);
    await unmount(tester, app);
  });

  testWidgets('UI size scales the tick box', (tester) async {
    Future<double> tickWidth(String settings) async {
      final app = await pumpApp(
        tester,
        size: const Size(400, 860),
        settings: settings,
      );
      app.container.read(calendarCollapsedProvider.notifier).set(true);
      await tester.pumpAndSettle();
      final box = find.descendant(
        of: find.byType(TickBox).first,
        matching: find.byType(AnimatedContainer),
      );
      final w = tester.getSize(box).width;
      await unmount(tester, app);
      return w;
    }

    final medium = await tickWidth(
      '{"uiSize":"medium","scaleWithWindow":false}',
    );
    final large = await tickWidth('{"uiSize":"large","scaleWithWindow":false}');
    expect(large / medium, closeTo(UiSize.large.factor, 0.06));
  });

  testWidgets('Nhập nhanh turns "t6 17h #công" into Deadline and Project', (
    tester,
  ) async {
    final app = await pumpApp(tester, size: const Size(400, 860));
    await tester.tap(find.byTooltip('Thêm Task'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).first,
      'Gửi bảng giá t6 17h #công',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Nhận diện'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final tasks = await tester.runAsync(() => app.repo.watchTasks().first);
    final t = tasks!.firstWhere((t) => t.title == 'Gửi bảng giá');
    expect(t.deadlineDate, '2026-11-13');
    expect(t.deadlineTime, '17:00');
    final projects = await tester.runAsync(
      () => app.repo.watchProjects().first,
    );
    expect(projects!.firstWhere((p) => p.id == t.projectId).name, 'Công ty');
    await unmount(tester, app);
  });

  testWidgets('Tab Task folds Đã đóng away until asked', (tester) async {
    final app = await pumpApp(tester, size: const Size(400, 2400));
    app.container.read(tabProvider.notifier).set(AppTab.tasks);
    await tester.pumpAndSettle();
    expect(find.text('Họp kick-off dự án'), findsNothing);
    await tester.tap(find.widgetWithText(TextButton, 'Hiện'));
    await tester.pumpAndSettle();
    expect(find.text('Họp kick-off dự án'), findsOneWidget);
    await unmount(tester, app);
  });

  testWidgets('Phone Project tab: + creates more Projects', (tester) async {
    final app = await pumpApp(tester, size: const Size(400, 860));
    app.container.read(tabProvider.notifier).set(AppTab.projects);
    await tester.pumpAndSettle();
    // Demo data already has Projects; the button stays.
    expect(find.byTooltip('Tạo Project'), findsOneWidget);
    await unmount(tester, app);
  });

  testWidgets('First run without data shows the welcome once', (tester) async {
    final app = await pumpApp(
      tester,
      size: const Size(400, 860),
      seed: false,
      settings: '{"onboarded":false}',
    );
    expect(find.text('Chào mừng đến Tick and Task'), findsOneWidget);
    await tester.tap(find.text('Bắt đầu'));
    await tester.pumpAndSettle();
    expect(find.text('Chào mừng đến Tick and Task'), findsNothing);
    expect(app.container.read(settingsProvider).onboarded, isTrue);
    await unmount(tester, app);
  });
}
