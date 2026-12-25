import 'dart:convert';

import '../data/db/database.dart';

/// One line of the sync log shown in Cài đặt.
class SyncLogEntry {
  const SyncLogEntry(this.at, this.source, this.ok, this.text);

  final DateTime at;

  /// 'app' (while the app is open) or 'nền' (Android background sync).
  final String source;
  final bool ok;
  final String text;

  Map<String, Object> toJson() => {
    'at': at.toUtc().toIso8601String(),
    'src': source,
    'ok': ok,
    'text': text,
  };

  static SyncLogEntry fromJson(Map<String, dynamic> j) => SyncLogEntry(
    DateTime.parse(j['at'] as String).toLocal(),
    j['src'] as String? ?? 'app',
    j['ok'] as bool? ?? true,
    j['text'] as String? ?? '',
  );
}

/// The last [keep] sync runs, newest first, stored in the database so the
/// app can show what background sync did while it was closed.
abstract final class SyncLog {
  static const key = 'syncLog';
  static const keep = 40;

  static List<SyncLogEntry> decode(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      return [
        for (final e in jsonDecode(raw) as List)
          SyncLogEntry.fromJson(e as Map<String, dynamic>),
      ];
    } on FormatException {
      return const [];
    }
  }

  static Future<void> add(AppDatabase db, SyncLogEntry entry) async {
    final list = [entry, ...decode(await db.readValue(key))];
    await db.writeValue(
      key,
      jsonEncode([for (final e in list.take(keep)) e.toJson()]),
    );
  }
}
