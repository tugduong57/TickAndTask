import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/data/db/database.dart';
import 'package:tick_and_task/features/detail/task_detail.dart';
import 'package:tick_and_task/state/providers.dart';

import 'app_harness.dart';
import 'desktop_test.dart' show desktop, key, mockClipboard;

void main() {
  testWidgets('Keys typed in the Note go to the Note, not to app shortcuts', (
    tester,
  ) async {
    final app = await pumpApp(tester, size: desktop);
    app.container.read(selectedTaskProvider.notifier).set(app.reportId);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byType(quill.QuillEditor),
      200,
      scrollable: find
          .descendant(
            of: find.byType(TaskDetailView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(find.byType(quill.QuillEditor));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(quill.QuillEditor));
    await tester.pumpAndSettle();

    // N would open Thêm Task, Space would tick the Task, Delete would
    // delete it: none of that while typing.
    await key(tester, LogicalKeyboardKey.keyN);
    await key(tester, LogicalKeyboardKey.keyT);
    await key(tester, LogicalKeyboardKey.space);
    await key(tester, LogicalKeyboardKey.delete);
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(find.text('Thêm Task'), findsNothing);
    final t = await tester.runAsync(() => app.repo.getTask(app.reportId!));
    expect(t!.status, TaskStatus.open);
    expect(t.deletedAt, isNull);
    expect(
      app.container.read(selectedDateProvider),
      DateTime(2026, 11, 12),
      reason: 'arrow keys move the cursor, not the calendar day',
    );
    await unmount(tester, app);
  });

  testWidgets('Ctrl+V in a field of Chi tiết Task pastes into the field', (
    tester,
  ) async {
    final app = await pumpApp(tester, size: desktop);
    app.container.read(selectedTaskProvider.notifier).set(app.reportId);
    await tester.pumpAndSettle();
    final title = find.widgetWithText(TextField, 'Nộp báo cáo tuần');
    await tester.tap(title);
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(title);
    field.controller!.selection = TextSelection.collapsed(
      offset: field.controller!.text.length,
    );
    mockClipboard(tester, ' (bản 2)');
    await key(tester, LogicalKeyboardKey.keyV, ctrl: true);
    expect(field.controller!.text, 'Nộp báo cáo tuần (bản 2)');
    await unmount(tester, app);
  });

  testWidgets('Outside fields, Ctrl+V still adds a copied link', (
    tester,
  ) async {
    final app = await pumpApp(tester, size: desktop);
    app.container.read(selectedTaskProvider.notifier).set(app.reportId);
    await tester.pumpAndSettle();
    final before = await tester.runAsync(
      () => app.repo.watchLinks(app.reportId!).first,
    );
    // A click on an empty spot of the detail pane, not in a field.
    await tester.tapAt(
      tester.getBottomLeft(find.byType(TaskDetailView)) + const Offset(4, -4),
    );
    await tester.pumpAndSettle();
    mockClipboard(tester, 'https://example.com/tai-lieu');
    await key(tester, LogicalKeyboardKey.keyV, ctrl: true);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    final after = await tester.runAsync(
      () => app.repo.watchLinks(app.reportId!).first,
    );
    expect(after!.length, before!.length + 1);
    await unmount(tester, app);
  });

  testWidgets('Right click in a field offers Dán (Windows context menu)', (
    tester,
  ) async {
    final app = await pumpApp(tester, size: desktop);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => switch (call.method) {
        'Clipboard.getData' => {'text': 'Gọi khách hàng'},
        'Clipboard.hasStrings' => {'value': true},
        _ => null,
      },
    );
    await key(tester, LogicalKeyboardKey.keyN);
    final field = find.byType(TextField).last;
    await tester.tap(field, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('Dán'), findsOneWidget);
    await tester.tap(find.text('Dán'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, 'Gọi khách hàng');
    await unmount(tester, app);
  });
}
