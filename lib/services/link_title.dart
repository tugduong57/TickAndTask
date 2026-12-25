import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../data/repository.dart';

/// Reads the title of a web page for a pasted link: `og:title`, else
/// `<title>`. Reads at most [maxBytes] and gives up after [timeout]; any
/// failure is null, and the link keeps showing its address.
Future<String?> fetchLinkTitle(
  String url, {
  http.Client? client,
  Duration timeout = const Duration(seconds: 5),
  int maxBytes = 200 * 1024,
}) async {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
    return null;
  }
  final c = client ?? http.Client();
  try {
    final request = http.Request('GET', uri)
      ..headers['User-Agent'] = 'Mozilla/5.0 (TickAndTask link preview)'
      ..headers['Accept'] = 'text/html';
    final response = await c.send(request).timeout(timeout);
    if (response.statusCode != 200) return null;
    final type = response.headers['content-type'] ?? '';
    if (type.isNotEmpty && !type.contains('html')) return null;
    final bytes = <int>[];
    await for (final chunk in response.stream.timeout(timeout)) {
      bytes.addAll(chunk);
      if (bytes.length >= maxBytes) break;
    }
    return titleFromHtml(utf8.decode(bytes, allowMalformed: true));
  } on Object {
    return null;
  } finally {
    if (client == null) c.close();
  }
}

/// The page title in [html], cleaned up; null when there is none or it is
/// a sign-in page (Google Docs without access, for example).
String? titleFromHtml(String html) {
  String? pick(RegExp re) => re.firstMatch(html)?.group(1);
  final raw =
      pick(
        RegExp(
          r'''<meta[^>]+property=["']og:title["'][^>]+content=["']([^"']+)["']''',
          caseSensitive: false,
        ),
      ) ??
      pick(
        RegExp(
          r'''<meta[^>]+content=["']([^"']+)["'][^>]+property=["']og:title["']''',
          caseSensitive: false,
        ),
      ) ??
      pick(RegExp(r'<title[^>]*>([\s\S]*?)</title>', caseSensitive: false));
  if (raw == null) return null;
  var title = _decodeEntities(raw).replaceAll(RegExp(r'\s+'), ' ').trim();
  if (title.isEmpty) return null;
  final lower = title.toLowerCase();
  const signIn = ['sign in', 'sign-in', 'đăng nhập', 'login', 'log in'];
  if (signIn.any(lower.contains)) return null;
  if (title.length > 120) title = '${title.substring(0, 119)}…';
  return title;
}

String _decodeEntities(String s) => s.replaceAllMapped(
  RegExp(r'&(#x[0-9a-fA-F]+|#\d+|amp|lt|gt|quot|apos|nbsp|#39);'),
  (m) {
    final e = m.group(1)!;
    if (e.startsWith('#x')) {
      return String.fromCharCode(int.parse(e.substring(2), radix: 16));
    }
    if (e.startsWith('#')) {
      return String.fromCharCode(int.parse(e.substring(1)));
    }
    return switch (e) {
      'amp' => '&',
      'lt' => '<',
      'gt' => '>',
      'quot' => '"',
      'apos' => "'",
      'nbsp' => ' ',
      _ => m.group(0)!,
    };
  },
);

/// Adds a link and, when it has no title, fills one in from the page in
/// the background.
Future<String> addLinkWithTitle(
  Repository repo,
  String taskId,
  String url, {
  String? title,
  Future<String?> Function(String url) fetch = fetchLinkTitle,
}) async {
  final id = await repo.addLink(taskId, url, title: title);
  if (title == null || title.trim().isEmpty) {
    unawaited(
      fetch(url).then((t) async {
        if (t != null) await repo.setLinkTitleIfEmpty(id, t);
      }),
    );
  }
  return id;
}
