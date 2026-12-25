import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/data/db/database.dart';
import 'package:tick_and_task/data/settings.dart';
import 'package:tick_and_task/domain/messages.dart';
import 'package:tick_and_task/features/bubble/bubble_page.dart';
import 'package:tick_and_task/features/detail/task_detail.dart';
import 'package:tick_and_task/reminders/reminders.dart';

import 'app_harness.dart';

void main() {
  testWidgets(
    'Bubble shows due reminders, pinned self-chat notes, and collapsible Sắp gửi',
    (tester) async {
      final (app, _) = await pumpBubble(tester);
      expect(find.text('Nộp báo cáo tuần'), findsOneWidget);
      // Pinned banner and self-chat notes from demo data.
      expect(find.text('Tin nhắn đã ghim'), findsOneWidget);
      expect(
        find.text('Đã lấy bảng doanh thu Q4 từ phòng kế toán'),
        findsWidgets,
      );
      // 14:00 came in at 14:05; 17:30 is still to come, grouped under "Sắp gửi".
      expect(
        find.text('Xuất số liệu tuần 45 từ hệ thống trước'),
        findsOneWidget,
      );
      expect(find.textContaining('Sắp gửi ('), findsOneWidget);
      expect(find.text('Gửi xong thì báo chị Lan'), findsOneWidget);
      expect(find.textContaining('Sẽ gửi'), findsOneWidget);
      expect(find.textContaining('17:00'), findsWidgets);

      // Date chip is hidden in Chat mode so it doesn't confuse users.
      expect(find.text('T6, 13/11 · 08:00'), findsNothing);

      // Tapping "Sắp gửi" toggles collapse cleanly.
      await tester.tap(find.textContaining('Sắp gửi ('));
      await tester.pumpAndSettle();
      expect(find.text('Gửi xong thì báo chị Lan').hitTestable(), findsNothing);
      await unmount(tester, app);
    },
  );

  testWidgets(
    'Ticking status checkbox in header closes Task, logs in chat, and ✕ closes bubble',
    (tester) async {
      final (app, closed) = await pumpBubble(tester);
      await tester.tap(find.byTooltip('Đánh dấu Success'));
      await tester.pumpAndSettle();
      final task = await tester.runAsync(
        () => app.repo.getTask(app.reportId!),
      );
      expect(task!.status, TaskStatus.success);
      expect(find.textContaining('Đã đánh dấu Success'), findsOneWidget);
      // Bubble stays open after Success until ✕ (Đóng bong bóng) is tapped.
      expect(closed, isEmpty);
      await tester.tap(find.byTooltip('Đóng bong bóng'));
      await tester.pumpAndSettle();
      expect(closed, [app.reportId]);
      await unmount(tester, app);
    },
  );

  testWidgets(
    'Tapping bubble header opens quick Task info sheet (Note, Links, Images, Status)',
    (tester) async {
      final (app, _) = await pumpBubble(tester, size: const Size(400, 720));
      await tester.tap(find.byTooltip('Xem nhanh Task'));
      await tester.pumpAndSettle();
      expect(find.text('Ghi chú (Note)'), findsOneWidget);
      expect(find.textContaining('Link'), findsWidgets);
      expect(find.textContaining('Ảnh'), findsWidgets);
      expect(find.text('Failed'), findsOneWidget);
      expect(find.text('Pass'), findsOneWidget);
      await tester.tap(find.text('Pass'));
      await tester.pumpAndSettle();
      final task = await tester.runAsync(
        () => app.repo.getTask(app.reportId!),
      );
      expect(task!.status, TaskStatus.pass);
      expect(find.textContaining('Đã đánh dấu Pass'), findsOneWidget);
      await unmount(tester, app);
    },
  );

  testWidgets('Dời 1 giờ moves a timed Task from its Deadline and logs in chat', (
    tester,
  ) async {
    final (app, closed) = await pumpBubble(tester);
    // Not a button: in the ⋮ menu.
    expect(find.text('Dời 1 giờ'), findsNothing);
    await tester.tap(find.byTooltip('Thêm'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dời 1 giờ'));
    await tester.pumpAndSettle();
    final task = await tester.runAsync(() => app.repo.getTask(app.reportId!));
    expect(task!.deadlineTime, '18:00');
    expect(task.status, TaskStatus.open);
    expect(find.textContaining('Dời đến'), findsOneWidget);
    expect(closed, isEmpty);
    await tester.tap(find.byTooltip('Đóng bong bóng'));
    await tester.pumpAndSettle();
    expect(closed, [app.reportId]);
    await unmount(tester, app);
  });

  testWidgets('Unpinning from banner supports Undo', (tester) async {
    final (app, _) = await pumpBubble(tester, size: const Size(400, 720));
    expect(find.text('Tin nhắn đã ghim'), findsOneWidget);
    await tester.tap(find.byTooltip('Bỏ ghim'));
    await tester.pumpAndSettle();
    expect(find.text('Tin nhắn đã ghim'), findsNothing);
    expect(find.text('Hoàn tác'), findsOneWidget);
    await tester.tap(find.text('Hoàn tác'));
    await tester.pumpAndSettle();
    expect(find.text('Tin nhắn đã ghim'), findsOneWidget);
    await unmount(tester, app);
  });

  testWidgets('Mở app asks to open the Task', (tester) async {
    final (app, closed) = await pumpBubble(tester);
    await tester.tap(find.byTooltip('Mở app'));
    await tester.pump();
    expect(closed, ['open:${app.reportId}']);
    await unmount(tester, app);
  });

  test('With bubbles, messages leave the notification plan', () {
    final plan = [
      PlannedReminder(1, 't', DateTime(2026), 'a', 'b'),
      PlannedReminder(
        2,
        't',
        DateTime(2026),
        'm',
        'b',
        kind: ReminderKind.message,
      ),
      PlannedReminder(
        3,
        'today',
        DateTime(2026),
        'd',
        'b',
        kind: ReminderKind.digest,
      ),
    ];
    final (bubbles, rest) = splitForBubbles(plan, bubbles: true);
    expect([for (final r in bubbles) r.id], [2]);
    expect([for (final r in rest) r.id], [1, 3]);
    final (none, all) = splitForBubbles(plan, bubbles: false);
    expect(none, isEmpty);
    expect(all, hasLength(3));
  });

  test('Bubble, lunar and backgroundSyncMinutes settings survive a save', () {
    final s = AppSettings.fromJson(
      const AppSettings(
        bubbles: false,
        lunar: true,
        backgroundSyncMinutes: 30,
      ).toJson(),
    );
    expect(s.bubbles, isFalse);
    expect(s.lunar, isTrue);
    expect(s.backgroundSyncMinutes, 30);
    expect(const AppSettings().bubbles, isTrue);
    expect(const AppSettings().lunar, isFalse);
    expect(const AppSettings().backgroundSyncMinutes, 15);
  });

  test('Typed text: Nhập nhanh picks the day unless one was chosen', () {
    final now = DateTime(2026, 11, 12, 14, 5);
    var d = resolveBubbleDraft(
      input: 'mai 9h gọi lại khách',
      sendAs: BubbleSendAs.message,
      date: '2026-11-13',
      time: null,
      manual: false,
      now: now,
      defaultMinutes: 8 * 60,
    );
    expect(d.text, 'gọi lại khách');
    expect((d.date, d.time), ('2026-11-13', '09:00'));
    expect(d.parsedAny, isTrue);
    expect(d.error, isNull);

    // Picked with the chip: the chosen day wins.
    d = resolveBubbleDraft(
      input: 'Nộp hồ sơ',
      sendAs: BubbleSendAs.message,
      date: '2026-11-20',
      time: null,
      manual: true,
      now: now,
      defaultMinutes: 8 * 60,
    );
    expect((d.date, d.time), ('2026-11-20', '08:00'));

    // Chat mode keeps the full typed note without stripping time words.
    d = resolveBubbleDraft(
      input: 'Họp 9h với anh Nam tại phòng 302',
      sendAs: BubbleSendAs.chat,
      date: null,
      time: null,
      manual: false,
      now: now,
      defaultMinutes: 8 * 60,
    );
    expect(d.text, 'Họp 9h với anh Nam tại phòng 302');
    expect(d.error, isNull);
  });

  test('A message needs text and a time after now; a Task may lack a day', () {
    final now = DateTime(2026, 11, 12, 14, 5);
    BubbleDraft draft(String text, BubbleSendAs as, String? date, String? t) =>
        resolveBubbleDraft(
          input: text,
          sendAs: as,
          date: date,
          time: t,
          manual: true,
          now: now,
          defaultMinutes: 8 * 60,
        );
    expect(
      draft('', BubbleSendAs.chat, null, null).error,
      'Nhập nội dung ghi chú chat',
    );
    expect(
      draft('', BubbleSendAs.message, '2026-11-13', null).error,
      'Nhập nội dung tin nhắn',
    );
    expect(
      draft('Hi', BubbleSendAs.message, null, null).error,
      'Chọn ngày gửi tin nhắn',
    );
    expect(
      draft('Hi', BubbleSendAs.message, '2026-11-12', '09:00').error,
      'Chọn thời điểm sau bây giờ',
    );
    expect(draft('Task mới', BubbleSendAs.task, null, null).error, isNull);
    expect(draft('', BubbleSendAs.task, null, null).error, 'Nhập tên Task');
  });

  testWidgets('Sending an instant chat note saves MessageMode.chat', (
    tester,
  ) async {
    final (app, _) = await pumpBubble(tester, size: const Size(400, 720));
    await tester.enterText(
      find.byType(TextField),
      'Ghi chú nhanh: kiểm tra phụ lục B',
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Gửi chat'));
    await tester.pumpAndSettle();
    final messages = await tester.runAsync(
      () => app.repo.watchMessages(app.reportId!).first,
    );
    final chat = messages!.firstWhere(
      (m) => m.body == 'Ghi chú nhanh: kiểm tra phụ lục B',
    );
    expect(chat.mode, MessageMode.chat);
    expect(chat.isChat, isTrue);
    expect(find.text('Ghi chú nhanh: kiểm tra phụ lục B'), findsOneWidget);
    await unmount(tester, app);
  });

  testWidgets('Switching to Hẹn tin schedules message for tomorrow 08:00', (
    tester,
  ) async {
    final (app, _) = await pumpBubble(tester, size: const Size(400, 720));
    await tester.tap(find.text('Hẹn tin'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Nhắc gửi bản cứng');
    await tester.pump();
    expect(find.text('T6, 13/11 · 08:00'), findsOneWidget);
    await tester.tap(find.byTooltip('Hẹn gửi'));
    await tester.pumpAndSettle();
    final messages = await tester.runAsync(
      () => app.repo.watchMessages(app.reportId!).first,
    );
    final sent = messages!.firstWhere((m) => m.body == 'Nhắc gửi bản cứng');
    expect(sent.mode, MessageMode.at);
    expect(
      DateTime.fromMillisecondsSinceEpoch(sent.at!),
      DateTime(2026, 11, 13, 8),
    );
    // Shown at once inside the Sắp gửi section.
    expect(find.text('Nhắc gửi bản cứng'), findsOneWidget);
    await unmount(tester, app);
  });

  testWidgets(
    'Task mới shows live Quick Parse preview and creates Task on typed day',
    (tester) async {
      final (app, _) = await pumpBubble(tester, size: const Size(400, 720));
      await tester.tap(find.text('Task mới'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'In hợp đồng t6 10h');
      await tester.pump();
      // Live preview shows parsed date/time and clean title before sending.
      expect(find.text('T6, 13/11 · 10:00'), findsOneWidget);
      expect(find.text('In hợp đồng'), findsOneWidget);
      await tester.tap(find.byTooltip('Tạo Task'));
      await tester.pumpAndSettle();
      final tasks = await tester.runAsync(() => app.repo.watchTasks().first);
      final made = tasks!.firstWhere((t) => t.title == 'In hợp đồng');
      final report = tasks.firstWhere((t) => t.id == app.reportId);
      expect((made.deadlineDate, made.deadlineTime), ('2026-11-13', '10:00'));
      expect(made.projectId, report.projectId);
      expect(find.textContaining('Đã tạo Task: In hợp đồng'), findsOneWidget);
      await unmount(tester, app);
    },
  );

  testWidgets('TaskDetailView switches between Thông tin and Chat tabs', (
    tester,
  ) async {
    final app = await pumpApp(tester, size: const Size(412, 892));
    await tester.tap(find.text('Nộp báo cáo tuần'));
    await tester.pumpAndSettle();
    expect(find.text('Thông tin'), findsOneWidget);
    expect(find.textContaining('Chat ('), findsOneWidget);
    await tester.tap(find.textContaining('Chat ('));
    await tester.pumpAndSettle();
    expect(find.byType(TaskDetailView), findsOneWidget);
    expect(find.text('Tin nhắn đã ghim'), findsOneWidget);
    await tester.enterText(
      find.byType(TextField).last,
      'Note tự chat trực tiếp trong Task',
    );
    await tester.tap(find.byTooltip('Gửi chat'));
    await tester.pumpAndSettle();
    expect(find.text('Note tự chat trực tiếp trong Task'), findsOneWidget);
    await unmount(tester, app);
  });
}
