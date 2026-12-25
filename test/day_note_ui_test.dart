import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/app/theme.dart';
import 'package:tick_and_task/data/db/database.dart';
import 'package:tick_and_task/state/providers.dart';

import 'app_harness.dart';

void main() {
  testWidgets('Phone: write a Note ngày, the day is circled in its color', (
    tester,
  ) async {
    final app = await pumpApp(tester, size: const Size(412, 892));
    app.container.read(tabProvider.notifier).set(AppTab.calendar);
    app.container.read(calendarCollapsedProvider.notifier).set(true);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Note ngày'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Note ngày Thứ Năm'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Sinh nhật mẹ');
    // Pink, the fifth color.
    await tester.tap(find.bySemanticsLabel('Màu').at(4));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();

    final note = await tester.runAsync(() => app.repo.getDayNote('2026-11-12'));
    expect(note!.body, 'Sinh nhật mẹ');
    expect(note.color, projectPalette[4].toARGB32());
    expect(find.text('Sinh nhật mẹ'), findsOneWidget);

    // The date in the week strip has a ring of that color.
    final rings = tester
        .widgetList<Container>(find.byType(Container))
        .map((c) => c.decoration)
        .whereType<BoxDecoration>()
        .where(
          (d) =>
              d.border is Border &&
              (d.border! as Border).top.color == projectPalette[4],
        );
    expect(rings, isNotEmpty);
    await unmount(tester, app);
  });

  testWidgets('Success is not crossed out', (tester) async {
    final app = await pumpApp(tester, size: const Size(412, 892));
    final tasks = app.container.read(todayTasksProvider);
    final done = tasks.firstWhere((t) => t.status == TaskStatus.success);
    final title = tester.widget<Text>(
      find.descendant(
        of: find.byKey(ValueKey('today-${done.id}')),
        matching: find.byWidgetPredicate(
          (w) => w is Text && w.textSpan?.toPlainText() == done.title,
        ),
      ),
    );
    expect(title.style?.decoration, isNot(TextDecoration.lineThrough));
    await unmount(tester, app);
  });
}
