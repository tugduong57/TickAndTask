import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/domain/task_rules.dart';
import 'package:tick_and_task/state/providers.dart';

import 'app_harness.dart';
import 'desktop_test.dart' show desktop;

void main() {
  testWidgets('Tab Project: add a Group, then open its Tasks', (tester) async {
    final app = await pumpApp(tester, size: desktop);
    app.container.read(tabProvider.notifier).set(AppTab.projects);
    await tester.pumpAndSettle();
    // Demo data: Công ty already has Họp and Tài chính.
    expect(find.text('Họp'), findsOneWidget);
    expect(find.text('Tài chính'), findsOneWidget);
    expect(find.text('Chưa phân nhóm'), findsOneWidget);

    await tester.tap(find.byTooltip('Thêm Group, Sửa, Lưu trữ, Xóa').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thêm Group'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Thiết kế');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    final groups = await tester.runAsync(() => app.repo.watchGroups().first);
    expect(groups!.map((g) => g.name), contains('Thiết kế'));
    final design = groups.firstWhere((g) => g.name == 'Thiết kế');
    // A color no other Group of that Project, nor the Project, has.
    final project = app.container.read(projectMapProvider)[design.projectId]!;
    expect(design.color, isNot(project.color));
    await tester.pumpAndSettle();
    expect(find.text('Thiết kế'), findsOneWidget);

    await tester.tap(find.text('Tài chính'));
    await tester.pumpAndSettle();
    expect(app.container.read(tabProvider), AppTab.tasks);
    expect(app.container.read(taskProjectFilterProvider), isA<OneGroup>());
    expect(find.text('Nộp thuế GTGT'), findsOneWidget);
    expect(find.text('Gửi hợp đồng cho khách'), findsNothing);
    await unmount(tester, app);
  });
}
