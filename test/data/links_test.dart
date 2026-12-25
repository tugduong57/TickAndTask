import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/data/repository.dart';
import 'package:tick_and_task/services/link_title.dart';

import '../helpers.dart';

void main() {
  test('Title from og:title, else <title>, entities decoded', () {
    expect(
      titleFromHtml(
        '<head><meta property="og:title" content="Báo cáo &amp; số liệu">'
        '<title>ignored</title></head>',
      ),
      'Báo cáo & số liệu',
    );
    expect(
      titleFromHtml('<title>\n  Flutter &#8211; Docs \n</title>'),
      'Flutter – Docs',
    );
    expect(titleFromHtml('<p>no title</p>'), isNull);
  });

  test('Sign-in pages give no title', () {
    expect(titleFromHtml('<title>Google Docs: Sign-in</title>'), isNull);
    expect(titleFromHtml('<title>Đăng nhập - Zalo</title>'), isNull);
  });

  test('Non-web links are not fetched', () async {
    expect(await fetchLinkTitle('mailto:a@b.c'), isNull);
    expect(await fetchLinkTitle('not a url'), isNull);
  });

  test('A new link gets the page title, unless one was typed', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final repo = Repository(db);
    final task = await repo.createTask(title: 'Đọc tài liệu');
    Future<String?> fetch(String _) async => 'Trang tài liệu';

    await addLinkWithTitle(repo, task, 'https://a.example', fetch: fetch);
    await addLinkWithTitle(
      repo,
      task,
      'https://b.example',
      title: 'Tên tôi đặt',
      fetch: fetch,
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final links = await repo.watchLinks(task).first;
    expect([for (final l in links) l.title], ['Trang tài liệu', 'Tên tôi đặt']);
  });

  test('Dragging Links and Images saves the new order', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final repo = Repository(db);
    final task = await repo.createTask(title: 'Task');
    final a = await repo.addLink(task, 'https://a.example');
    final b = await repo.addLink(task, 'https://b.example');
    final c = await repo.addLink(task, 'https://c.example');
    await repo.reorderLinks([c, a, b]);
    final links = await repo.watchLinks(task).first;
    expect([for (final l in links) l.id], [c, a, b]);
    expect(links.every((l) => l.dirty), isTrue);

    for (final id in ['i1', 'i2']) {
      await repo.addImage(
        task,
        id: id,
        localPath: '/x/$id',
        width: 1,
        height: 1,
      );
    }
    await repo.reorderImages(['i2', 'i1']);
    final images = await repo.watchImages(task).first;
    expect([for (final i in images) i.id], ['i2', 'i1']);
  });
}
