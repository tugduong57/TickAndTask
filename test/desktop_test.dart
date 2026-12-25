import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/data/db/database.dart';
import 'package:tick_and_task/domain/quick_parse.dart';
import 'package:tick_and_task/domain/task_rules.dart';
import 'package:tick_and_task/features/add/add_task_sheet.dart';
import 'package:tick_and_task/features/day/day_note.dart';
import 'package:tick_and_task/features/day/day_pane.dart';
import 'package:tick_and_task/features/detail/task_detail.dart';
import 'package:tick_and_task/features/today/today_page.dart';
import 'package:tick_and_task/state/providers.dart';

import 'app_harness.dart';

const desktop = Size(1400, 900);

void mockClipboard(WidgetTester tester, String text) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => call.method == 'Clipboard.getData' ? {'text': text} : null,
  );
}

Future<void> key(
  WidgetTester tester,
  LogicalKeyboardKey k, {
  bool ctrl = false,
}) async {
  if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(k);
  if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

void main() {
  test('Pasted lists split into titles, markers removed', () {
    expect(
      splitPastedLines(
        '- Gọi khách t6\n\n• In hợp đồng\n2. Đặt xe 17h\n[ ] Ký',
      ),
      ['Gọi khách t6', 'In hợp đồng', 'Đặt xe 17h', 'Ký'],
    );
  });

  testWidgets('Pasting several lines creates several Tasks at once', (
    tester,
  ) async {
    final app = await pumpApp(tester, size: desktop, seed: false);
    mockClipboard(tester, 'Gọi khách t6 9h\nIn hợp đồng\nĐặt xe mai 17h');
    await key(tester, LogicalKeyboardKey.keyN);
    await key(tester, LogicalKeyboardKey.keyV, ctrl: true);
    expect(find.text('Thêm 3 Task'), findsOneWidget);
    await tester.tap(find.text('Tạo 3 Task'));
    await tester.pumpAndSettle();
    final tasks = await tester.runAsync(() => app.repo.watchTasks().first);
    final byTitle = {for (final t in tasks!) t.title: t};
    expect(byTitle.keys.toSet(), {'Gọi khách', 'In hợp đồng', 'Đặt xe'});
    expect(byTitle['Gọi khách']!.deadlineDate, '2026-11-13');
    expect(byTitle['Gọi khách']!.deadlineTime, '09:00');
    // No date typed: the day picked in the calendar.
    expect(byTitle['In hợp đồng']!.deadlineDate, '2026-11-12');
    expect(find.widgetWithText(SnackBarAction, 'Hoàn tác'), findsOneWidget);
    await unmount(tester, app);
  });

  testWidgets('Ctrl+K finds a Task without accents and opens it', (
    tester,
  ) async {
    final app = await pumpApp(tester, size: desktop);
    await key(tester, LogicalKeyboardKey.keyK, ctrl: true);
    await tester.enterText(find.byType(TextField).last, 'bao cao');
    await tester.pumpAndSettle();
    expect(find.text('Nộp báo cáo tuần'), findsWidgets);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(app.container.read(selectedTaskProvider), app.reportId);
    await unmount(tester, app);
  });

  testWidgets('F2 renames the selected Task in place', (tester) async {
    final app = await pumpApp(tester, size: desktop);
    app.container.read(selectedTaskProvider.notifier).set(app.reportId);
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.f2);
    await tester.enterText(find.byType(TextField).first, 'Nộp báo cáo tháng');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final t = await tester.runAsync(() => app.repo.getTask(app.reportId!));
    expect(t!.title, 'Nộp báo cáo tháng');
    await unmount(tester, app);
  });

  testWidgets('Ctrl+click picks several Tasks; Success for the group', (
    tester,
  ) async {
    final app = await pumpApp(tester, size: desktop);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Lịch'),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> ctrlTap(String title) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(find.text(title).last);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    await ctrlTap('Gia hạn domain');
    await ctrlTap('Gửi hợp đồng cho khách');
    expect(find.textContaining('Đã chọn 2'), findsOneWidget);
    await tester.tap(find.byTooltip('Success cho cả nhóm'));
    await tester.pumpAndSettle();
    final tasks = await tester.runAsync(() => app.repo.watchTasks().first);
    for (final title in ['Gia hạn domain', 'Gửi hợp đồng cho khách']) {
      expect(
        tasks!.firstWhere((t) => t.title == title).status,
        TaskStatus.success,
      );
    }
    await unmount(tester, app);
  });

  testWidgets(
    'Desktop opens on Hôm nay tab with today tasks and scoped shortcuts',
    (tester) async {
      final app = await pumpApp(tester, size: desktop);
      final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
      expect(rail.selectedIndex, 0);
      expect(find.byType(TodayPage), findsOneWidget);
      expect(find.byType(DayNoteCard), findsOneWidget);
      expect(find.byType(DayProgress), findsOneWidget);
      expect(find.byType(AddTaskButton), findsOneWidget);
      expect(find.text('Nộp báo cáo tuần'), findsOneWidget);
      expect(find.text('Gia hạn domain'), findsNothing);
      expect(find.text('Review thiết kế'), findsNothing);

      // Arrow keys only move the selected calendar day on the Lịch tab.
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(app.container.read(selectedDateProvider), DateTime(2026, 11, 12));

      // Selecting a Task opens Chi tiết in the right pane.
      await tester.tap(find.text('Nộp báo cáo tuần'));
      await tester.pumpAndSettle();
      expect(find.byType(TaskDetailView), findsOneWidget);

      // Clicking Thêm Task on Hôm nay pre-fills today's date, ignoring Task filter.
      final company = (await tester.runAsync(
        () => app.repo.watchProjects().first,
      ))!.firstWhere((p) => p.name == 'Công ty');
      app.container
          .read(taskProjectFilterProvider.notifier)
          .set(OneProject(company.id));
      await tester.tap(find.byType(AddTaskButton));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(AddTaskSheet),
          matching: find.byType(TextField),
        ),
        'Kiểm tra bảng lương',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final tasks = await tester.runAsync(() => app.repo.watchTasks().first);
      final added = tasks!.firstWhere((t) => t.title == 'Kiểm tra bảng lương');
      expect(added.deadlineDate, '2026-11-12');
      expect(added.projectId, isNull);

      // On Lịch tab, arrowLeft moves the selected calendar day.
      await key(tester, LogicalKeyboardKey.escape);
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Lịch'),
        ),
      );
      await tester.pumpAndSettle();
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(app.container.read(selectedDateProvider), DateTime(2026, 11, 11));
      await unmount(tester, app);
    },
  );
}
