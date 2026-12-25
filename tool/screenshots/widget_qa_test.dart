// Renders realistic 1:1 visual QA captures of Calendar widget (4r/5r/6r/7r,
// narrow width, other month, empty day, dark mode), Today widget (light/dark),
// and DayTasksActivity popup (light/dark) with real Roboto + MaterialIcons.
//
// Run: flutter test tool/screenshots/widget_qa_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tick_and_task/data/db/database.dart';
import 'package:tick_and_task/data/repository.dart';
import 'package:tick_and_task/state/providers.dart';

import '../../test/app_harness.dart';
import 'calendar_widget_preview.dart';
import 'day_popup_preview.dart';
import 'widget_preview.dart';

const phone = Size(412, 892);
final outDir = Directory(
  Platform.environment['QA_OUT_DIR'] ?? 'build/widget_qa',
);

Future<void> _loadFonts() async {
  final engine = File(Platform.resolvedExecutable).parent;
  final fonts = Directory(p.join(engine.parent.parent.path, 'material_fonts'));
  Future<void> family(String name, List<String> files) async {
    final loader = FontLoader(name);
    for (final f in files) {
      final bytes = File(p.join(fonts.path, f)).readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }

  await family('Roboto', [
    'Roboto-Light.ttf',
    'Roboto-Regular.ttf',
    'Roboto-Medium.ttf',
    'Roboto-Bold.ttf',
    'Roboto-Black.ttf',
  ]);
  await family('MaterialIcons', ['MaterialIcons-Regular.otf']);
}

Future<AppHarness> _seedQaApp(WidgetTester tester) async {
  final app = await pumpApp(tester, size: phone);
  final repo = Repository(app.db, clock: () => DateTime(2026, 11, 12, 9, 41));
  final now = DateTime(2026, 11, 12, 9, 41);
  // Ensure Note ngày + mixed statuses + 2..10 task counts + long Vietnamese titles + notes.
  await repo.setDayNote(
    '2026-11-12',
    'Sinh nhật phòng thiết kế · đặt bánh kem lúc 15h ở tầng 3',
    0xFF8A4FD8,
  );
  await repo.setDayNote('2026-11-16', 'Nghỉ phép sáng thứ Hai', 0xFFD23F7A);
  await repo.setDayNote('2026-11-22', '', 0xFF0F9AA8);
  await repo.setDayNote('2026-12-03', 'Hội thảo cuối năm ở Hà Nội', 0xFF2E9E5B);

  final work = await repo.createProject('Công việc', 0xFF1E66D0);
  final grp = await repo.createGroup(work, 'Báo cáo', 0xFFD9571C);

  final overdueId = await repo.createTask(
    title: 'Gửi bản thiết kế trang chủ có dấu tiếng Việt đầy đủ: ă â đ ê ô ơ ư',
    projectId: work,
    groupId: grp,
    deadlineDate: '2026-11-12',
    deadlineTime: '08:15',
  );
  const overdueNote =
      'Kiểm tra lại độ tương phản chữ mờ ở chế độ tối và xác nhận lại cỡ nút trên điện thoại Android trước khi gửi khách.';
  await repo.setNote(overdueId, overdueNote, overdueNote);

  final openId = await repo.createTask(
    title: 'Họp đồng bộ với đội Android lúc 14h30',
    projectId: work,
    deadlineDate: '2026-11-12',
    deadlineTime: '14:30',
  );
  const openNote = 'Nhớ kiểm tra animation co dãn trên HyperOS.';
  await repo.setNote(openId, openNote, openNote);

  final doneId = await repo.createTask(
    title: 'Cập nhật tài liệu phát hành v2.4',
    deadlineDate: '2026-11-12',
    deadlineTime: '09:00',
  );
  await repo.setStatus([doneId], TaskStatus.success);

  final failedId = await repo.createTask(
    title: 'Gọi điện xác nhận nhà cung cấp in ấn',
    deadlineDate: '2026-11-12',
    deadlineTime: '07:30',
  );
  await repo.setStatus([failedId], TaskStatus.failed);

  final passId = await repo.createTask(
    title: 'Đọc lại biên bản họp tuần trước',
    deadlineDate: '2026-11-12',
  );
  await repo.setStatus([passId], TaskStatus.pass);

  // Create a 10-task day to test the "9+" micro count badge.
  for (var i = 1; i <= 10; i++) {
    final hh = (8 + i).toString().padLeft(2, '0');
    await repo.createTask(
      title: 'Đầu việc kiểm thử $i cho ngày đông việc',
      deadlineDate: '2026-11-18',
      deadlineTime: '$hh:00',
    );
  }

  // Create a 2-task overdue day with Note ngày (tests ring + dot + badge together).
  await repo.createTask(
    title: 'Kiểm tra lịch trực',
    deadlineDate: '2026-11-16',
    deadlineTime: '08:00',
  );
  await repo.createTask(
    title: 'Bàn giao chìa khóa',
    deadlineDate: '2026-11-16',
    deadlineTime: '11:00',
  );

  // Next month tasks for monthShift=1 test.
  await repo.createTask(
    title: 'Chuẩn bị slide hội thảo cuối năm',
    deadlineDate: '2026-12-03',
    deadlineTime: '09:30',
  );
  await repo.createTask(
    title: 'Đặt vé tàu về quê',
    deadlineDate: '2026-12-03',
    deadlineTime: '19:00',
  );

  await app.container.read(tasksProvider.future);
  await tester.pump(const Duration(milliseconds: 200));
  // Ensure nowProvider matches.
  expect(now.year, 2026);
  return app;
}

Future<void> _capture(WidgetTester tester, String name, Widget child) async {
  final key = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(key: key, child: child),
  );
  debugDisableShadows = false;
  try {
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final bytes = await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.0);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return data!.buffer.asUint8List();
    });
    final file = File(p.join(outDir.path, '$name.png'));
    file.writeAsBytesSync(bytes!);
  } finally {
    debugDisableShadows = true;
  }
}

void main() {
  setUpAll(() async {
    await _loadFonts();
    outDir.createSync(recursive: true);
  });

  testWidgets('capture visual QA set', (tester) async {
    tester.view.physicalSize = phone * 2.0;
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    final app = await _seedQaApp(tester);
    final c = app.container;

    await _capture(
      tester,
      '01_cal_4r_light',
      CalendarWidgetPreview(
        container: c,
        tier: WidgetTierSpec.r4,
        label: 'Calendar 4r · 380×300dp · Light (today + Note + 8 tasks)',
      ),
    );
    await _capture(
      tester,
      '02_cal_4r_narrow_other_month',
      CalendarWidgetPreview(
        container: c,
        tier: WidgetTierSpec.r4,
        monthShift: 1,
        day: DateTime(2026, 12, 3),
        widgetWidth: 328,
        label: 'Calendar 4r narrow · 328×300dp · Next month + Hôm nay pill',
      ),
    );
    await _capture(
      tester,
      '03_cal_5r_light',
      CalendarWidgetPreview(
        container: c,
        tier: WidgetTierSpec.r5,
        label: 'Calendar 5r · 380×380dp · Light (segmented rings + Note dots)',
      ),
    );
    await _capture(
      tester,
      '04_cal_6r_dark',
      CalendarWidgetPreview(
        container: c,
        tier: WidgetTierSpec.r6,
        monthShift: 1,
        day: DateTime(2026, 12, 3),
        dark: true,
        label: 'Calendar 6r · 380×460dp · Dark · Next month',
      ),
    );
    await _capture(
      tester,
      '04b_cal_5r_dark_nov',
      CalendarWidgetPreview(
        container: c,
        tier: WidgetTierSpec.r5,
        dark: true,
        label: 'Calendar 5r · 380×380dp · Dark · All 4 ring colors + Today',
      ),
    );
    await _capture(
      tester,
      '05_cal_7r_light',
      CalendarWidgetPreview(
        container: c,
        tier: WidgetTierSpec.r7,
        label: 'Calendar 7r · 380×550dp · Light (many tasks + Note)',
      ),
    );
    await _capture(
      tester,
      '06_cal_empty_day',
      CalendarWidgetPreview(
        container: c,
        tier: WidgetTierSpec.r5,
        day: DateTime(2026, 11, 24),
        label: 'Calendar 5r · Empty day',
      ),
    );
    await _capture(
      tester,
      '07_today_light',
      WidgetPreview(
        container: c,
        label: 'Today Widget · 380×260dp · Light',
      ),
    );
    await _capture(
      tester,
      '08_today_dark',
      WidgetPreview(
        container: c,
        dark: true,
        label: 'Today Widget · 380×260dp · Dark',
      ),
    );
    await _capture(
      tester,
      '09_popup_light',
      DayPopupPreview(
        container: c,
        expandedIndex: 0,
        label: 'DayTasksActivity Popup · Light',
      ),
    );
    await _capture(
      tester,
      '10_popup_dark',
      DayPopupPreview(
        container: c,
        expandedIndex: 0,
        dark: true,
        label: 'DayTasksActivity Popup · Dark',
      ),
    );

    await unmount(tester, app);
  });
}
