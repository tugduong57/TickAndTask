// Renders the app on a phone and on Desktop and writes the images to
// docs/screenshots (mobile_*.png, desktop_*.png) for the gallery & docs:
//
//   flutter test tool/screenshots --update-goldens
//
// Uses real Roboto and Material Icons from the Flutter SDK so Vietnamese
// text renders as on a device.
import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:flutter/foundation.dart';
import 'package:tick_and_task/domain/quick_parse.dart';
import 'package:tick_and_task/domain/task_rules.dart';
import 'package:tick_and_task/features/settings/settings_page.dart';
import 'package:tick_and_task/state/providers.dart';
import 'package:tick_and_task/sync/sync_controller.dart';
import 'package:tick_and_task/sync/sync_log.dart';

import '../../test/app_harness.dart';
import 'bubble_preview.dart';
import 'calendar_widget_preview.dart';
import 'widget_preview.dart';

const phone = Size(412, 892);
const tablet = Size(900, 720);
const desktop = Size(1440, 900);

Future<void> _loadFonts() async {
  // flutter_tester lives in <sdk>/bin/cache/artifacts/engine/<platform>/.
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
  // Desktop shots run as Windows, whose default font is Segoe UI; this
  // machine does not have it, so Roboto stands in under that name.
  await family('Segoe UI', [
    'Roboto-Light.ttf',
    'Roboto-Regular.ttf',
    'Roboto-Medium.ttf',
    'Roboto-Bold.ttf',
    'Roboto-Black.ttf',
  ]);
}

/// Three sample pictures like the mockup: a document, a chart, a landscape.
List<(String, int, int)> _makeImages(Directory dir) {
  final doc = img.Image(width: 320, height: 320)
    ..clear(img.ColorRgb8(250, 249, 247));
  for (var i = 0; i < 6; i++) {
    img.fillRect(
      doc,
      x1: 40,
      y1: 60 + i * 36,
      x2: i == 0 ? 160 : 280,
      y2: 72 + i * 36,
      color: img.ColorRgb8(200, 196, 190),
    );
  }
  final chart = img.Image(width: 320, height: 320)
    ..clear(img.ColorRgb8(253, 236, 228));
  final bars = [90, 150, 120, 220];
  for (var i = 0; i < bars.length; i++) {
    img.fillRect(
      chart,
      x1: 50 + i * 60,
      y1: 280 - bars[i],
      x2: 90 + i * 60,
      y2: 280,
      color: img.ColorRgb8(232, 128, 90),
    );
  }
  final land = img.Image(width: 320, height: 320)
    ..clear(img.ColorRgb8(84, 110, 122));
  for (var y = 0; y < 320; y++) {
    final edge = 320 - y * 0.8;
    img.drawLine(
      land,
      x1: edge.round(),
      y1: y,
      x2: 320,
      y2: y,
      color: img.ColorRgb8(214, 196, 160),
    );
  }
  final out = <(String, int, int)>[];
  for (final (name, image) in [
    ('doc', doc),
    ('chart', chart),
    ('land', land),
  ]) {
    final path = p.join(dir.path, 'img-$name.jpg');
    File(path).writeAsBytesSync(img.encodeJpg(image));
    out.add((path, 320, 320));
  }
  return out;
}

Future<void> _settle(WidgetTester tester) async {
  // Touch screenshots: no keyboard focus rings.
  FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
  // Bounded: an editor's cursor timer would keep pumpAndSettle waiting.
  await _frames(tester);
  // Decode Image.file widgets for real, then repaint.
  await tester.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      final image = (e.widget as Image).image;
      // A load started inside fake time never finishes; start it again
      // in real time.
      await image.evict();
      await precacheImage(image, e);
    }
  });
  // Image widgets still listen to the stalled load; make them resolve again.
  // Not awaited: it completes on the next frame, which _frames pumps.
  unawaited(tester.binding.reassembleApplication());
  await _frames(tester);
}

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _shot(WidgetTester tester, String name, {Finder? of}) async {
  // Tests draw shadows as solid outlines unless told otherwise.
  debugDisableShadows = false;
  try {
    await _settle(tester);
    await expectLater(
      of ?? find.byType(MaterialApp),
      matchesGoldenFile('../../docs/screenshots/$name.png'),
    );
  } finally {
    debugDisableShadows = true;
  }
}

void main() {
  showDevSettings = false;
  late List<(String, int, int)> images;

  setUpAll(() async {
    // A blinking cursor would keep pumpAndSettle from ever settling.
    EditableText.debugDeterministicCursor = true;
    await _loadFonts();
    final dir = Directory.systemTemp.createTempSync('tt_shots');
    images = _makeImages(dir);
  });

  Future<AppHarness> open(
    WidgetTester tester,
    Size size, {
    ThemeMode theme = ThemeMode.light,
    String settings = '{}',
  }) => pumpApp(
    tester,
    size: size,
    themeMode: theme,
    images: images,
    settings: settings,
  );

  /// Desktop shots run as Windows: its scrollbars, menus and keyboard UI.
  void desktopTest(String name, Future<void> Function(WidgetTester) body) =>
      testWidgets(name, (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        try {
          await body(tester);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });

  Future<void> key(
    WidgetTester tester,
    LogicalKeyboardKey k, {
    bool ctrl = false,
  }) async {
    if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(k);
    if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _frames(tester);
  }

  // ---------------------------------------------------------------- phone

  testWidgets('mobile 01 Hôm nay', (tester) async {
    final app = await open(tester, phone);
    await _shot(tester, 'mobile_01_hom_nay');
    await unmount(tester, app);
  });

  testWidgets('mobile 03 widget', (tester) async {
    final app = await open(tester, phone);
    await tester.pumpWidget(WidgetPreview(container: app.container));
    await _shot(tester, 'mobile_03_widget_mo_phong');
    await unmount(tester, app);
  });

  testWidgets('mobile 35 widget Lịch', (tester) async {
    final app = await open(tester, phone);
    await tester.pumpWidget(CalendarWidgetPreview(container: app.container));
    await _shot(tester, 'mobile_35_widget_lich_mo_phong');
    await unmount(tester, app);
  });

  testWidgets('mobile 27 Bong bóng, soạn Task mới', (tester) async {
    final (app, _) = await pumpBubble(tester, size: phone);
    await tester.pumpWidget(
      BubblePreview(container: app.container, taskId: app.reportId!),
    );
    await _frames(tester);
    await tester.tap(find.text('Task mới'));
    await tester.enterText(find.byType(TextField), 'In hợp đồng t6 10h');
    await _shot(
      tester,
      'mobile_27_bong_bong_soan_task',
      of: find.byType(BubblePreview),
    );
    await unmount(tester, app);
  });

  testWidgets('mobile 28 Bong bóng, đã hẹn tin nhắn', (tester) async {
    final (app, _) = await pumpBubble(tester, size: phone);
    await tester.pumpWidget(
      BubblePreview(container: app.container, taskId: app.reportId!),
    );
    await _frames(tester);
    await tester.tap(find.text('Hẹn tin'));
    await _frames(tester);
    await tester.enterText(
      find.byType(TextField),
      'mai 9h gọi chị Lan xác nhận',
    );
    await tester.tap(find.byTooltip('Hẹn gửi'));
    await _frames(tester);
    await tester.tap(find.text('Task mới'));
    await tester.enterText(find.byType(TextField), 'Gửi bản cứng t6');
    await tester.tap(find.byTooltip('Tạo Task'));
    await _shot(
      tester,
      'mobile_28_bong_bong_da_hen',
      of: find.byType(BubblePreview),
    );
    await unmount(tester, app);
  });

  testWidgets('mobile 29 Chi tiết, menu Dời ngày', (tester) async {
    final app = await open(tester, phone);
    await tester.tap(find.text('Nộp báo cáo tuần'));
    await _frames(tester);
    await tester.tap(find.byTooltip('Thêm'));
    await _shot(tester, 'mobile_29_menu_doi_ngay');
    await unmount(tester, app);
  });

  testWidgets('mobile 30 Bong bóng, menu Dời', (tester) async {
    final (app, _) = await pumpBubble(tester, size: phone);
    await tester.pumpWidget(
      BubblePreview(container: app.container, taskId: app.reportId!),
    );
    await _frames(tester);
    await tester.tap(find.byTooltip('Thêm'));
    await _shot(
      tester,
      'mobile_30_bong_bong_menu_doi',
      of: find.byType(BubblePreview),
    );
    await unmount(tester, app);
  });

  testWidgets('mobile 20 Lịch âm', (tester) async {
    final app = await open(tester, phone, settings: '{"lunar":true}');
    app.container.read(tabProvider.notifier).set(AppTab.calendar);
    await _shot(tester, 'mobile_20_lich_am');
    await unmount(tester, app);
  });

  testWidgets('mobile 21 Cài đặt, bong bóng', (tester) async {
    final app = await open(tester, phone);
    app.container.read(tabProvider.notifier).set(AppTab.settings);
    await _frames(tester);
    await tester.scrollUntilVisible(
      find.text('Bong bóng chat'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
    await _shot(tester, 'mobile_21_cai_dat_bong_bong');
    await unmount(tester, app);
  });

  testWidgets('mobile 22 Chia sẻ vào app', (tester) async {
    final app = await open(tester, phone);
    app.container
        .read(pendingShareProvider.notifier)
        .set(
          parseShared(
            'Xem lại https://flutter.dev/docs/deployment/android',
            subject: 'Đọc hướng dẫn phát hành Android',
          ),
        );
    await _shot(tester, 'mobile_22_chia_se_vao_app');
    await unmount(tester, app);
  });

  testWidgets('mobile 23 chữ hệ thống lớn', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = await open(tester, phone);
    await _shot(tester, 'mobile_23_chu_he_thong_lon');
    await unmount(tester, app);
  });

  testWidgets('mobile 24 Cài đặt, đồng bộ và nhật ký', (tester) async {
    final last = mockupNow.subtract(const Duration(minutes: 3));
    final app = await pumpApp(
      tester,
      size: phone,
      images: images,
      sync: SyncStatus(
        SyncPhase.idle,
        email: 'ban@gmail.com',
        lastSyncAt: last,
        spreadsheetId: 'x',
      ),
      setup: (c) {},
    );
    await tester.runAsync(() async {
      for (final (min, src, ok, text) in [
        (58, 'nền', true, 'Không có thay đổi'),
        (31, 'nền', false, 'Không có mạng, sẽ thử lại khi có mạng.'),
        (14, 'nền', true, 'nhận 2'),
        (3, 'app', true, 'gửi 1'),
      ]) {
        await SyncLog.add(
          app.db,
          SyncLogEntry(
            mockupNow.subtract(Duration(minutes: min)),
            src,
            ok,
            text,
          ),
        );
      }
    });
    app.container.read(tabProvider.notifier).set(AppTab.settings);
    await _shot(tester, 'mobile_24_dong_bo_nhat_ky');
    await tester.tap(find.text('Nhật ký đồng bộ'));
    await _shot(tester, 'mobile_25_nhat_ky_dong_bo');
    await unmount(tester, app);
  });

  testWidgets('mobile 26 mở app: đang kết nối', (tester) async {
    final app = await pumpApp(
      tester,
      size: phone,
      images: images,
      sync: const SyncStatus(SyncPhase.connecting, email: 'ban@gmail.com'),
    );
    await _shot(tester, 'mobile_26_dang_ket_noi');
    await unmount(tester, app);
  });

  testWidgets('mobile 18 Bong bóng chat', (tester) async {
    final (app, _) = await pumpBubble(tester, size: phone);
    await tester.pumpWidget(
      BubblePreview(container: app.container, taskId: app.reportId!),
    );
    await _shot(
      tester,
      'mobile_18_bong_bong_chat',
      of: find.byType(BubblePreview),
    );
    await unmount(tester, app);
  });

  testWidgets('mobile 19 Bong bóng, sau khi Success', (tester) async {
    final (app, _) = await pumpBubble(tester, size: phone);
    await tester.pumpWidget(
      BubblePreview(container: app.container, taskId: app.reportId!),
    );
    await _frames(tester);
    await tester.tap(find.byTooltip('Đánh dấu Success'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await expectLater(
      find.byType(BubblePreview),
      matchesGoldenFile(
        '../../docs/screenshots/mobile_19_bong_bong_success.png',
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    await unmount(tester, app);
  });

  testWidgets('mobile 04 Lịch', (tester) async {
    final app = await open(tester, phone);
    app.container.read(tabProvider.notifier).set(AppTab.calendar);
    await _shot(tester, 'mobile_04_lich');
    await unmount(tester, app);
  });

  testWidgets('mobile 05 Lịch, a day', (tester) async {
    final app = await open(tester, phone);
    app.container.read(tabProvider.notifier).set(AppTab.calendar);
    app.container.read(calendarCollapsedProvider.notifier).set(true);
    await _shot(tester, 'mobile_05_lich_ngay');
    await unmount(tester, app);
  });

  testWidgets('mobile 33 Note ngày', (tester) async {
    final app = await open(tester, phone);
    app.container.read(tabProvider.notifier).set(AppTab.calendar);
    app.container
        .read(selectedDateProvider.notifier)
        .set(DateTime(2026, 11, 16));
    app.container.read(calendarCollapsedProvider.notifier).set(true);
    await _frames(tester);
    await _shot(tester, 'mobile_33_note_ngay');
    await tester.tap(find.text('Sinh nhật mẹ, mua hoa'));
    await _shot(tester, 'mobile_34_sua_note_ngay');
    await unmount(tester, app);
  });

  testWidgets('mobile 06 Chi tiết, read', (tester) async {
    final app = await open(tester, phone);
    await tester.tap(find.text('Nộp báo cáo tuần'));
    await _shot(tester, 'mobile_06_chi_tiet');
    await unmount(tester, app);
  });

  testWidgets('mobile 07 Chi tiết, read, scrolled', (tester) async {
    final app = await open(tester, phone);
    await tester.tap(find.text('Nộp báo cáo tuần'));
    await _frames(tester);
    await tester.drag(find.byType(ListView).last, const Offset(0, -500));
    await _shot(tester, 'mobile_07_chi_tiet_cuon');
    await unmount(tester, app);
  });

  testWidgets('mobile 08 Chi tiết, editing', (tester) async {
    final app = await open(tester, phone);
    await tester.tap(find.text('Nộp báo cáo tuần'));
    await _frames(tester);
    await tester.tap(find.byTooltip('Sửa'));
    await _shot(tester, 'mobile_08_chi_tiet_sua');
    await unmount(tester, app);
  });

  testWidgets('mobile 09 Hẹn tin nhắn', (tester) async {
    final app = await open(tester, phone);
    await tester.tap(find.text('Nộp báo cáo tuần'));
    await _frames(tester);
    await tester.tap(find.text('Hẹn thêm tin nhắn'));
    await _frames(tester);
    await tester.enterText(
      find.byType(TextField).last,
      'Nhớ in 2 bản, mang con dấu',
    );
    await tester.tap(find.text('Trước 1 giờ'));
    await _shot(tester, 'mobile_09_hen_tin_nhan');
    await unmount(tester, app);
  });

  testWidgets('mobile 10 Đổi Deadline', (tester) async {
    final app = await open(tester, phone);
    // Moving is a few taps away: open the Task, ⋮, Dời ngày….
    await tester.tap(find.text('Nộp báo cáo tuần'));
    await _frames(tester);
    await tester.tap(find.byTooltip('Thêm'));
    await _frames(tester);
    await tester.tap(find.text('Dời ngày…'));
    await _shot(tester, 'mobile_10_doi_deadline');
    await unmount(tester, app);
  });

  testWidgets('mobile 11 Thêm Task, Nhập nhanh', (tester) async {
    final app = await open(tester, phone);
    await tester.tap(find.byTooltip('Thêm Task'));
    await _frames(tester);
    await tester.enterText(
      find.byType(TextField).first,
      'Gửi bảng giá t6 17h #công',
    );
    await _shot(tester, 'mobile_11_them_task');
    await unmount(tester, app);
  });

  testWidgets('mobile 12 Task, search', (tester) async {
    final app = await open(tester, phone);
    app.container.read(tabProvider.notifier).set(AppTab.tasks);
    await _frames(tester);
    await tester.enterText(find.byType(TextField).first, 'bao cao');
    await _shot(tester, 'mobile_12_tim_khong_dau');
    await unmount(tester, app);
  });

  testWidgets('mobile 13 Project', (tester) async {
    final app = await open(tester, phone);
    app.container.read(tabProvider.notifier).set(AppTab.projects);
    await _shot(tester, 'mobile_13_project');
    await unmount(tester, app);
  });

  testWidgets('mobile 14 Cài đặt, reminders', (tester) async {
    final app = await open(tester, phone);
    app.container.read(tabProvider.notifier).set(AppTab.settings);
    await _frames(tester);
    await tester.drag(find.byType(ListView).first, const Offset(0, -1100));
    await _shot(tester, 'mobile_14_cai_dat_nhac_nho');
    await unmount(tester, app);
  });

  testWidgets('mobile 15 dark', (tester) async {
    final app = await open(tester, phone, theme: ThemeMode.dark);
    await _shot(tester, 'mobile_15_toi');
    await unmount(tester, app);
  });

  testWidgets('mobile 16 large UI', (tester) async {
    final app = await open(tester, phone, settings: '{"uiSize":"large"}');
    await _shot(tester, 'mobile_16_co_lon');
    await unmount(tester, app);
  });

  testWidgets('mobile 17 welcome', (tester) async {
    final app = await pumpApp(
      tester,
      size: phone,
      seed: false,
      settings: '{"onboarded":false}',
    );
    await _shot(tester, 'mobile_17_chao_mung');
    await unmount(tester, app);
  });

  // ---------------------------------------------------------------- desktop

  desktopTest('desktop 17 lunar calendar', (tester) async {
    final app = await open(tester, desktop, settings: '{"lunar":true}');
    app.container.read(tabProvider.notifier).set(AppTab.calendar);
    await _shot(tester, 'desktop_17_lich_am');
    await unmount(tester, app);
  });

  desktopTest('desktop 18 Hôm nay', (tester) async {
    final app = await open(tester, desktop);
    app.container.read(selectedTaskProvider.notifier).set(app.reportId);
    await _shot(tester, 'desktop_18_hom_nay');
    await unmount(tester, app);
  });

  desktopTest('desktop 01 three panes', (tester) async {
    final app = await open(tester, desktop);
    app.container.read(tabProvider.notifier).set(AppTab.calendar);
    app.container.read(selectedTaskProvider.notifier).set(app.reportId);
    await _shot(tester, 'desktop_01_lich_3_cot');
    await unmount(tester, app);
  });

  desktopTest('desktop 02 detail scrolled', (tester) async {
    final app = await open(tester, desktop);
    app.container.read(tabProvider.notifier).set(AppTab.calendar);
    app.container.read(selectedTaskProvider.notifier).set(app.reportId);
    await _frames(tester);
    await tester.drag(find.byType(ListView).last, const Offset(0, -500));
    await _shot(tester, 'desktop_02_chi_tiet_tin_nhan');
    await unmount(tester, app);
  });

  desktopTest('desktop 03 Ctrl+K', (tester) async {
    final app = await open(tester, desktop);
    await key(tester, LogicalKeyboardKey.keyK, ctrl: true);
    await tester.enterText(find.byType(TextField).last, 'bao cao');
    await _shot(tester, 'desktop_03_ctrl_k');
    await unmount(tester, app);
  });

  desktopTest('desktop 04 paste many lines', (tester) async {
    final app = await open(tester, desktop);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData'
          ? {
              'text':
                  '- Gọi khách hàng Minh Phát t6 9h\n'
                  '- In hợp đồng #công\n'
                  '- Đặt xe đi sân bay mai 17h\n'
                  '- Gia hạn bảo hiểm xe 20/11 #cá nhân\n'
                  '- Đọc tài liệu Flutter #app',
            }
          : null,
    );
    await key(tester, LogicalKeyboardKey.keyN);
    await key(tester, LogicalKeyboardKey.keyV, ctrl: true);
    await _shot(tester, 'desktop_04_dan_nhieu_dong');
    await unmount(tester, app);
  });

  desktopTest('desktop 05 message editor', (tester) async {
    final app = await open(tester, desktop);
    app.container.read(selectedTaskProvider.notifier).set(app.reportId);
    await _frames(tester);
    await tester.tap(find.text('Hẹn thêm tin nhắn'));
    await _frames(tester);
    await tester.enterText(
      find.byType(TextField).last,
      'Nhớ CC chị Lan và đính kèm file Excel',
    );
    await tester.tap(find.text('Tùy chọn'));
    await _shot(tester, 'desktop_05_hen_tin_nhan');
    await unmount(tester, app);
  });

  desktopTest('desktop 06 multi-select', (tester) async {
    final app = await open(tester, desktop);
    app.container.read(tabProvider.notifier).set(AppTab.calendar);
    await _frames(tester);
    for (final title in ['Gia hạn domain', 'Gửi hợp đồng cho khách']) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(find.text(title).last);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await _frames(tester);
    }
    await _shot(tester, 'desktop_06_chon_nhieu');
    await unmount(tester, app);
  });

  desktopTest('desktop 07 rename', (tester) async {
    final app = await open(tester, desktop);
    app.container.read(tabProvider.notifier).set(AppTab.calendar);
    app.container.read(selectedTaskProvider.notifier).set(app.reportId);
    await _frames(tester);
    await key(tester, LogicalKeyboardKey.f2);
    await _shot(tester, 'desktop_07_doi_ten_f2');
    await unmount(tester, app);
  });

  desktopTest('desktop 08 change deadline', (tester) async {
    final app = await open(tester, desktop);
    app.container.read(tabProvider.notifier).set(AppTab.calendar);
    await _frames(tester);
    // Right-click a row, then Dời ngày….
    await tester.tap(
      find.text('Gửi thư mời hội thảo').last,
      buttons: kSecondaryButton,
    );
    await _frames(tester);
    await tester.tap(find.text('Dời ngày…'));
    await _shot(tester, 'desktop_08_doi_deadline');
    await unmount(tester, app);
  });

  desktopTest('desktop 09 Task tab', (tester) async {
    final app = await open(tester, desktop);
    app.container.read(tabProvider.notifier).set(AppTab.tasks);
    app.container.read(selectedTaskProvider.notifier).set(app.reportId);
    await _shot(tester, 'desktop_09_tab_task');
    await unmount(tester, app);
  });

  desktopTest('desktop 10 Project + week', (tester) async {
    final app = await open(tester, desktop);
    app.container.read(tabProvider.notifier).set(AppTab.projects);
    await _shot(tester, 'desktop_10_project_thong_ke');
    await unmount(tester, app);
  });

  desktopTest('desktop 11 settings', (tester) async {
    final app = await open(tester, desktop);
    app.container.read(tabProvider.notifier).set(AppTab.settings);
    await _shot(tester, 'desktop_11_cai_dat');
    await unmount(tester, app);
  });

  desktopTest('desktop 12 settings, data', (tester) async {
    final app = await open(tester, desktop);
    app.container.read(tabProvider.notifier).set(AppTab.settings);
    await _frames(tester);
    await tester.drag(find.byType(ListView).first, const Offset(0, -1400));
    await _shot(tester, 'desktop_12_cai_dat_du_lieu');
    await unmount(tester, app);
  });

  desktopTest('desktop 13 dark', (tester) async {
    final app = await open(tester, desktop, theme: ThemeMode.dark);
    app.container.read(tabProvider.notifier).set(AppTab.calendar);
    app.container.read(selectedTaskProvider.notifier).set(app.reportId);
    await _shot(tester, 'desktop_13_toi');
    await unmount(tester, app);
  });

  desktopTest('desktop 14 two panes', (tester) async {
    final app = await open(tester, tablet);
    app.container.read(tabProvider.notifier).set(AppTab.calendar);
    await _shot(tester, 'desktop_14_2_cot');
    await unmount(tester, app);
  });

  desktopTest('desktop 15 shortcuts', (tester) async {
    final app = await open(tester, desktop);
    await tester.tap(find.byTooltip('Phím tắt (?)'));
    await _shot(tester, 'desktop_15_phim_tat');
    await unmount(tester, app);
  });

  desktopTest('desktop 16 welcome', (tester) async {
    final app = await pumpApp(
      tester,
      size: desktop,
      seed: false,
      settings: '{"onboarded":false}',
    );
    await _shot(tester, 'desktop_16_chao_mung');
    await unmount(tester, app);
  });

  // ---------------------------------------------------------------- Group

  testWidgets('mobile 31 Project có Group', (tester) async {
    final app = await open(tester, phone);
    app.container.read(tabProvider.notifier).set(AppTab.projects);
    await _shot(tester, 'mobile_31_project_group');
    await unmount(tester, app);
  });

  testWidgets('mobile 32 chọn Project, Group', (tester) async {
    final app = await open(tester, phone);
    await key(tester, LogicalKeyboardKey.keyN);
    await tester.tap(find.text('Không thuộc Project').last);
    await _shot(tester, 'mobile_32_chon_group');
    await unmount(tester, app);
  });

  desktopTest('desktop 19 Task tab theo Group', (tester) async {
    final app = await open(tester, desktop);
    final company = app.container
        .read(projectsProvider)
        .value!
        .firstWhere((p) => p.name == 'Công ty');
    app.container
        .read(taskProjectFilterProvider.notifier)
        .set(OneProject(company.id));
    app.container.read(tabProvider.notifier).set(AppTab.tasks);
    await _shot(tester, 'desktop_19_tab_task_group');
    await unmount(tester, app);
  });

  desktopTest('desktop 20 tạo Group', (tester) async {
    final app = await open(tester, desktop);
    app.container.read(tabProvider.notifier).set(AppTab.projects);
    await _frames(tester);
    await tester.tap(find.byTooltip('Thêm Group, Sửa, Lưu trữ, Xóa').first);
    await _frames(tester);
    await tester.tap(find.text('Thêm Group'));
    await _frames(tester);
    await tester.enterText(find.byType(TextField).last, 'Tuyển dụng');
    await _shot(tester, 'desktop_20_tao_group');
    await unmount(tester, app);
  });

  // ---------------------------------------------------------------- Messenger Chat

  testWidgets('mobile 36 Chat Messenger theo Task', (tester) async {
    final app = await open(tester, phone);
    await tester.tap(find.text('Nộp báo cáo tuần'));
    await _frames(tester);
    await tester.tap(find.textContaining('Chat ('));
    await _frames(tester);
    await _shot(tester, 'mobile_36_chat_messenger_task');
    await tester.tap(
      find.text('Đã lấy bảng doanh thu Q4 từ phòng kế toán').last,
    );
    await _frames(tester);
    await _shot(tester, 'mobile_37_chat_menu_tin_nhan');
    await unmount(tester, app);
  });

  desktopTest('desktop 21 Chat Messenger theo Task', (tester) async {
    final app = await open(tester, desktop);
    app.container.read(tabProvider.notifier).set(AppTab.calendar);
    app.container.read(selectedTaskProvider.notifier).set(app.reportId);
    await _frames(tester);
    await tester.tap(find.textContaining('Chat ('));
    await _frames(tester);
    await _shot(tester, 'desktop_21_chat_messenger_task');
    await unmount(tester, app);
  });
}
