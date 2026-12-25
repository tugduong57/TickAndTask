import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/domain/quick_parse.dart';
import 'package:tick_and_task/state/providers.dart';

import '../app_harness.dart';

void main() {
  test('A shared page: subject is the title, the address the link', () {
    final p = parseShared(
      'Đọc bài này https://example.com/bai-viet?id=3.',
      subject: 'Hướng dẫn Flutter',
    );
    expect(p.title, 'Hướng dẫn Flutter');
    expect(p.link, 'https://example.com/bai-viet?id=3');
  });

  test('Plain text: the text is the title, no link', () {
    final p = parseShared('  Gọi lại cho  anh Minh\nvề hợp đồng ');
    expect(p.title, 'Gọi lại cho anh Minh về hợp đồng');
    expect(p.link, isNull);
  });

  test('Only a link: empty title, the page title fills the link later', () {
    final p = parseShared('https://zalo.me/g/abc');
    expect(p.title, '');
    expect(p.link, 'https://zalo.me/g/abc');
  });

  testWidgets('A share opens Thêm Task filled in', (tester) async {
    final app = await pumpApp(tester, size: const Size(400, 860));
    app.container
        .read(pendingShareProvider.notifier)
        .set(
          parseShared(
            'Mua vé https://ve.example/123',
            subject: 'Mua vé xe Tết',
          ),
        );
    await tester.pumpAndSettle();
    expect(find.text('Mua vé xe Tết'), findsOneWidget);
    expect(find.text('https://ve.example/123'), findsOneWidget);
    expect(app.container.read(pendingShareProvider), isNull);
    await unmount(tester, app);
  });
}
