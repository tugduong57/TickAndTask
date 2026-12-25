import 'package:tick_and_task/sync/sheet_gateway.dart';
import 'package:tick_and_task/sync/sheet_schema.dart';

/// In-memory Google Sheet that counts requests the way the real API would.
class FakeSheet implements SheetGateway {
  FakeSheet() {
    for (final t in syncTables) {
      tabs[t.sheet] = [t.headers];
      revs[t.sheet] = 0;
    }
  }

  final Map<String, List<List<Object?>>> tabs = {};
  final Map<String, int> revs = {};
  final Map<String, String> drive = {};
  int requests = 0;

  /// Lets a test fail the run right after the appends.
  bool failBeforeMeta = false;

  @override
  Future<Map<String, int>> readRevisions() async {
    requests++;
    return Map.of(revs);
  }

  @override
  Future<Map<String, List<IndexEntry>>> readIndex(
    Map<String, int> revColumns,
  ) async {
    requests++;
    return {
      for (final e in revColumns.entries)
        e.key: [
          for (var i = 1; i < tabs[e.key]!.length; i++)
            if (tabs[e.key]![i].isNotEmpty)
              IndexEntry(
                i + 1,
                tabs[e.key]![i][0] as String,
                parseRev(tabs[e.key]![i][e.value]),
              ),
        ],
    };
  }

  @override
  Future<Map<String, Map<int, List<Object?>>>> readRows(
    Map<String, List<int>> rows,
    Map<String, int> widths,
  ) async {
    requests++;
    return {
      for (final e in rows.entries)
        e.key: {for (final r in e.value) r: List.of(tabs[e.key]![r - 1])},
    };
  }

  @override
  Future<void> write(
    SheetWrite write,
    Map<String, int> widths,
    Future<void> Function(String tab, int firstRow) onAppended,
  ) async {
    for (final e in write.appends.entries) {
      requests++;
      final first = tabs[e.key]!.length + 1;
      tabs[e.key]!.addAll(e.value.map(List.of));
      await onAppended(e.key, first);
    }
    if (failBeforeMeta) throw const SyncOfflineException();
    requests++;
    for (final e in write.updates.entries) {
      for (final r in e.value.entries) {
        tabs[e.key]![r.key - 1] = List.of(r.value);
      }
    }
    revs.addAll(write.revisions);
  }

  @override
  Future<String> uploadImage(String localPath, String name) async {
    requests++;
    final id = 'drive-${drive.length + 1}';
    drive[id] = localPath;
    return id;
  }

  @override
  Future<void> downloadImage(String fileId, String localPath) async {
    requests++;
  }

  final List<String> trashed = [];

  @override
  Future<void> deleteImage(String fileId) async {
    requests++;
    trashed.add(fileId);
  }

  @override
  Future<void> clearRows(
    Map<String, List<int>> rows,
    Map<String, int> widths,
  ) async {
    requests++;
    for (final e in rows.entries) {
      for (final r in e.value) {
        tabs[e.key]![r - 1] = [];
      }
    }
  }

  List<List<Object?>> rowsOf(SyncTable t) => tabs[t.sheet]!.sublist(1);
}
