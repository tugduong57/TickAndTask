/// What the sync engine needs from the Google Sheet. The real
/// implementation is in google_gateway.dart; tests use an in-memory fake.
library;

/// One entry of a tab's index: where a record sits and its revision.
class IndexEntry {
  const IndexEntry(this.row, this.id, this.rev);

  /// 1-based Sheet row (row 1 is the header).
  final int row;
  final String id;
  final int rev;
}

class SheetWrite {
  SheetWrite({
    required this.updates,
    required this.appends,
    required this.revisions,
  });

  /// Tab -> Sheet row -> cells, for records already in the Sheet.
  final Map<String, Map<int, List<Object?>>> updates;

  /// Tab -> new rows.
  final Map<String, List<List<Object?>>> appends;

  /// Tab -> new revision for the Meta tab.
  final Map<String, int> revisions;

  bool get isEmpty => updates.isEmpty && appends.isEmpty;
}

abstract class SheetGateway {
  /// Tab -> latest revision, from the Meta tab. One request.
  Future<Map<String, int>> readRevisions();

  /// Tab -> (row, id, rev) for every record. Reads only the `id` and `rev`
  /// columns of the given tabs, in one request.
  Future<Map<String, List<IndexEntry>>> readIndex(Map<String, int> revColumns);

  /// Tab -> row -> cells. Contiguous rows are read as one range; all tabs in
  /// one request.
  Future<Map<String, Map<int, List<Object?>>>> readRows(
    Map<String, List<int>> rows,
    Map<String, int> widths,
  );

  /// Appends rows first and reports their row numbers through [onAppended]
  /// as each tab finishes, then updates rows and Meta in one batch. Meta is
  /// written last, so other devices never see a revision whose rows are
  /// missing.
  Future<void> write(
    SheetWrite write,
    Map<String, int> widths,
    Future<void> Function(String tab, int firstRow) onAppended,
  );

  /// Uploads a compressed image to Drive; returns the file id.
  Future<String> uploadImage(String localPath, String name);

  Future<void> downloadImage(String fileId, String localPath);

  /// Moves an image to Drive's trash.
  Future<void> deleteImage(String fileId);

  /// Blanks rows (keeps them, so row numbers stay valid). One request.
  Future<void> clearRows(Map<String, List<int>> rows, Map<String, int> widths);
}

/// Sign-in expired or was revoked.
class SyncAuthException implements Exception {
  const SyncAuthException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Too many requests; retry later.
class SyncQuotaException implements Exception {
  const SyncQuotaException();

  @override
  String toString() => 'Google tạm giới hạn số request, sẽ thử lại sau.';
}

/// No network.
class SyncOfflineException implements Exception {
  const SyncOfflineException();

  @override
  String toString() => 'Không có mạng.';
}
