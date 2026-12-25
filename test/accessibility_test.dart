import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' show Value;
import 'package:tick_and_task/core/dates.dart';
import 'package:tick_and_task/data/db/database.dart';
import 'package:tick_and_task/state/providers.dart' hide Value;

import 'app_harness.dart';

void main() {
  for (final tab in [AppTab.today, AppTab.calendar, AppTab.tasks]) {
    testWidgets('Phone $tab: tap targets and labels', (tester) async {
      final handle = tester.ensureSemantics();
      final app = await pumpApp(tester, size: const Size(412, 892));
      app.container.read(tabProvider.notifier).set(tab);
      await tester.pumpAndSettle();
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await unmount(tester, app);
      handle.dispose();
    });
  }

  testWidgets('Bubble: tap targets, labels and text contrast', (tester) async {
    final handle = tester.ensureSemantics();
    final (app, _) = await pumpBubble(tester);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await unmount(tester, app);
    handle.dispose();
  });

  testWidgets('2 000 Tasks: Hôm nay and Task tab build quickly', (
    tester,
  ) async {
    final app = await pumpApp(tester, size: const Size(412, 892));
    await tester.runAsync(() async {
      // One batch: 2 000 inserts would otherwise re-run every list query.
      final now = mockupNow.millisecondsSinceEpoch;
      await app.db.batch((b) {
        for (var i = 0; i < 2000; i++) {
          final d = mockupNow.add(Duration(days: i % 90 - 30));
          b.insert(
            app.db.tasks,
            TasksCompanion.insert(
              id: 'perf-$i',
              title: 'Task số $i',
              deadlineDate: Value(dateKey(d)),
              status: TaskStatus.open,
              createdAt: now,
              updatedAt: now,
            ),
          );
        }
      });
    });
    await tester.pumpAndSettle();
    for (final tab in [AppTab.today, AppTab.tasks, AppTab.calendar]) {
      final watch = Stopwatch()..start();
      app.container.read(tabProvider.notifier).set(tab);
      await tester.pumpAndSettle();
      watch.stop();
      debugPrint('$tab with 2 000 Tasks: ${watch.elapsedMilliseconds} ms');
      // Generous bound for a test machine; lazy lists keep it far lower.
      expect(watch.elapsedMilliseconds, lessThan(2000), reason: '$tab');
      // Long lists still scroll far down (the calendar does not scroll).
      if (tab != AppTab.calendar) {
        final list = find.byType(Scrollable).first;
        await tester.fling(list, const Offset(0, -3000), 3000);
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    }
    await unmount(tester, app);
  });
}
