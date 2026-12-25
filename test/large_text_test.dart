import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/state/providers.dart';

import 'app_harness.dart';

void main() {
  for (final scale in [1.3, 1.6]) {
    testWidgets('Phone with system text ×$scale: every tab lays out', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await pumpApp(tester, size: const Size(392, 850));
      for (final tab in AppTab.values) {
        app.container.read(tabProvider.notifier).set(tab);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$tab');
      }
      // Detail of a Task with links, images and messages.
      app.container.read(tabProvider.notifier).set(AppTab.today);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nộp báo cáo tuần'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'detail');

      await unmount(tester, app);
    });
  }
}
