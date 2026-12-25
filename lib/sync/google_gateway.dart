import 'dart:async';
import 'dart:io';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis/sheets/v4.dart' as sheets;
import 'package:http/http.dart' as http;

import 'sheet_gateway.dart';
import 'sheet_schema.dart';

const _appKey = 'tickAndTask';
const spreadsheetTitle = 'Tick and Task';

/// [SheetGateway] on the Google Sheets and Drive APIs.
///
/// With the `drive.file` scope the app only sees files it created itself,
/// so the spreadsheet and the image folder are found by `appProperties`.
class GoogleSheetGateway implements SheetGateway {
  GoogleSheetGateway._(this._sheets, this._drive, this.spreadsheetId);

  final sheets.SheetsApi _sheets;
  final drive.DriveApi _drive;
  final String spreadsheetId;
  String? _imagesFolderId;

  /// Opens the app's spreadsheet, creating it on first use.
  /// [knownId] is the id remembered from the last sync, if any.
  static Future<GoogleSheetGateway> open(
    http.Client client, {
    String? knownId,
  }) => _guard(() async {
    final sheetsApi = sheets.SheetsApi(client);
    final driveApi = drive.DriveApi(client);
    var id = knownId;
    if (id != null) {
      try {
        final f =
            await driveApi.files.get(id, $fields: 'id,trashed') as drive.File;
        if (f.trashed ?? false) id = null;
      } on drive.DetailedApiRequestError catch (e) {
        if (e.status != 404) rethrow;
        id = null;
      }
    }
    id ??= await _findFile(driveApi, 'data');
    id ??= await _createSpreadsheet(sheetsApi, driveApi);
    await _ensureTabs(sheetsApi, id);
    await _upgradeSheet(sheetsApi, id);
    return GoogleSheetGateway._(sheetsApi, driveApi, id);
  });

  /// Email of the signed-in account.
  static Future<String> accountEmail(http.Client client) => _guard(() async {
    final about = await drive.DriveApi(
      client,
    ).about.get($fields: 'user(emailAddress)');
    return about.user!.emailAddress!;
  });

  static Future<String?> _findFile(drive.DriveApi api, String kind) async {
    final list = await api.files.list(
      q:
          "appProperties has { key='$_appKey' and value='$kind' } "
          'and trashed = false',
      $fields: 'files(id)',
      pageSize: 1,
    );
    return list.files?.firstOrNull?.id;
  }

  /// Adds tabs introduced after the Sheet was created (e.g. Messages).
  static Future<void> _ensureTabs(sheets.SheetsApi api, String id) async {
    final ss = await api.spreadsheets.get(
      id,
      $fields: 'sheets.properties.title',
    );
    final have = {
      for (final sh in ss.sheets ?? const <sheets.Sheet>[])
        sh.properties?.title,
    };
    final missing = [
      for (final t in syncTables)
        if (!have.contains(t.sheet)) t,
    ];
    if (missing.isEmpty) return;
    await api.spreadsheets.batchUpdate(
      sheets.BatchUpdateSpreadsheetRequest(
        requests: [
          for (final t in missing)
            sheets.Request(
              addSheet: sheets.AddSheetRequest(
                properties: sheets.SheetProperties(
                  title: t.sheet,
                  gridProperties: sheets.GridProperties(frozenRowCount: 1),
                ),
              ),
            ),
        ],
      ),
      id,
    );
    await api.spreadsheets.values.batchUpdate(
      sheets.BatchUpdateValuesRequest(
        valueInputOption: 'RAW',
        data: [
          for (final t in missing)
            sheets.ValueRange(range: '${t.sheet}!A1', values: [t.headers]),
        ],
      ),
      id,
    );
  }

  /// Brings a Sheet made by an older app up to [schemaVersion]: inserts
  /// new columns before `rev`, so existing rows keep their values, then
  /// records the new version in Meta. Older apps then refuse to sync with
  /// it instead of writing rows in the old layout.
  static Future<void> _upgradeSheet(sheets.SheetsApi api, String id) async {
    final meta = await api.spreadsheets.values.get(
      id,
      '$metaSheet!A1:B30',
      valueRenderOption: 'UNFORMATTED_VALUE',
    );
    final rows = meta.values ?? const <List<Object?>>[];
    final at = rows.indexWhere((r) => r.isNotEmpty && r[0] == 'schemaVersion');
    final version = at < 0
        ? 1
        : parseRev(rows[at].length > 1 ? rows[at][1] : null);
    if (version >= schemaVersion) return;

    final tabs = {
      for (final v in sheetUpgrades.entries)
        if (v.key > version) ...v.value.keys,
    };
    final ss = await api.spreadsheets.get(
      id,
      $fields: 'sheets.properties(sheetId,title)',
    );
    final sheetIds = {
      for (final sh in ss.sheets ?? const <sheets.Sheet>[])
        sh.properties!.title!: sh.properties!.sheetId!,
    };
    final headerRanges = await api.spreadsheets.values.batchGet(
      id,
      ranges: [for (final t in tabs) '$t!1:1'],
      valueRenderOption: 'UNFORMATTED_VALUE',
    );
    final headers = <String, List<Object?>>{
      for (final (i, t) in tabs.indexed)
        t: headerRanges.valueRanges?[i].values?.firstOrNull ?? const [],
    };
    final inserts = pendingColumnInserts(version, headers);
    if (inserts.isNotEmpty) {
      await api.spreadsheets.batchUpdate(
        sheets.BatchUpdateSpreadsheetRequest(
          requests: [
            for (final (tab, index, _) in inserts)
              if (sheetIds[tab] != null)
                sheets.Request(
                  insertDimension: sheets.InsertDimensionRequest(
                    range: sheets.DimensionRange(
                      sheetId: sheetIds[tab],
                      dimension: 'COLUMNS',
                      startIndex: index,
                      endIndex: index + 1,
                    ),
                    inheritFromBefore: true,
                  ),
                ),
          ],
        ),
        id,
      );
      await api.spreadsheets.values.batchUpdate(
        sheets.BatchUpdateValuesRequest(
          valueInputOption: 'RAW',
          data: [
            for (final (tab, index, header) in inserts)
              sheets.ValueRange(
                range: '$tab!${columnLetter(index)}1',
                values: [
                  [header],
                ],
              ),
          ],
        ),
        id,
      );
    }
    await api.spreadsheets.values.update(
      sheets.ValueRange(
        values: [
          ['schemaVersion', schemaVersion],
        ],
      ),
      id,
      '$metaSheet!A${at < 0 ? 2 : at + 1}',
      valueInputOption: 'RAW',
    );
  }

  static Future<String> _createSpreadsheet(
    sheets.SheetsApi sheetsApi,
    drive.DriveApi driveApi,
  ) async {
    sheets.Sheet tab(String title, List<Object> headers) => sheets.Sheet(
      properties: sheets.SheetProperties(
        title: title,
        gridProperties: sheets.GridProperties(frozenRowCount: 1),
      ),
      data: [
        sheets.GridData(
          rowData: [
            sheets.RowData(
              values: [
                for (final h in headers)
                  sheets.CellData(
                    userEnteredValue: sheets.ExtendedValue(stringValue: '$h'),
                  ),
              ],
            ),
          ],
        ),
      ],
    );

    final created = await sheetsApi.spreadsheets.create(
      sheets.Spreadsheet(
        properties: sheets.SpreadsheetProperties(title: spreadsheetTitle),
        sheets: [
          for (final t in syncTables) tab(t.sheet, t.headers),
          tab(metaSheet, ['key', 'value']),
        ],
      ),
    );
    final id = created.spreadsheetId!;
    await sheetsApi.spreadsheets.values.update(
      sheets.ValueRange(values: initialMeta()),
      id,
      '$metaSheet!A1',
      valueInputOption: 'RAW',
    );
    await driveApi.files.update(
      drive.File(appProperties: {_appKey: 'data'}),
      id,
    );
    return id;
  }

  @override
  Future<Map<String, int>> readRevisions() => _guard(() async {
    final range = await _sheets.spreadsheets.values.get(
      spreadsheetId,
      '$metaSheet!A2:B30',
      valueRenderOption: 'UNFORMATTED_VALUE',
    );
    final revs = <String, int>{};
    for (final row in range.values ?? const <List<Object?>>[]) {
      if (row.isEmpty) continue;
      final key = '${row[0]}';
      if (key == 'schemaVersion') {
        if (parseRev(row.length > 1 ? row[1] : null) > schemaVersion) {
          throw const SyncAuthException(
            'File Sheet được tạo bởi bản app mới hơn. Hãy cập nhật app.',
          );
        }
      } else if (key.startsWith('rev:')) {
        revs[key.substring(4)] = parseRev(row.length > 1 ? row[1] : null);
      }
    }
    return revs;
  });

  @override
  Future<Map<String, List<IndexEntry>>> readIndex(
    Map<String, int> revColumns,
  ) => _guard(() async {
    final tabs = revColumns.keys.toList();
    final ranges = [
      for (final tab in tabs) ...[
        '$tab!A2:A',
        '$tab!${columnLetter(revColumns[tab]!)}2:${columnLetter(revColumns[tab]!)}',
      ],
    ];
    final result = await _sheets.spreadsheets.values.batchGet(
      spreadsheetId,
      ranges: ranges,
      valueRenderOption: 'UNFORMATTED_VALUE',
    );
    final values = result.valueRanges ?? const [];
    final index = <String, List<IndexEntry>>{};
    for (var i = 0; i < tabs.length; i++) {
      final ids = values[2 * i].values ?? const [];
      final revs = values[2 * i + 1].values ?? const [];
      index[tabs[i]] = [
        for (var r = 0; r < ids.length; r++)
          if (ids[r].isNotEmpty && '${ids[r][0]}'.isNotEmpty)
            IndexEntry(
              r + 2,
              '${ids[r][0]}',
              r < revs.length && revs[r].isNotEmpty ? parseRev(revs[r][0]) : 0,
            ),
      ];
    }
    return index;
  });

  @override
  Future<Map<String, Map<int, List<Object?>>>> readRows(
    Map<String, List<int>> rows,
    Map<String, int> widths,
  ) => _guard(() async {
    // Contiguous rows become one range: (tab, first, last).
    final runs = <(String, int, int)>[];
    for (final e in rows.entries) {
      final sorted = [...e.value]..sort();
      var start = sorted.first, end = sorted.first;
      for (final r in sorted.skip(1)) {
        if (r == end + 1) {
          end = r;
        } else {
          runs.add((e.key, start, end));
          start = end = r;
        }
      }
      runs.add((e.key, start, end));
    }
    final result = <String, Map<int, List<Object?>>>{};
    // URLs have a length limit; 200 ranges per request is well within it.
    for (var i = 0; i < runs.length; i += 200) {
      final chunk = runs.sublist(i, (i + 200).clamp(0, runs.length));
      final got = await _sheets.spreadsheets.values.batchGet(
        spreadsheetId,
        ranges: [
          for (final (tab, a, b) in chunk)
            '$tab!A$a:${columnLetter(widths[tab]! - 1)}$b',
        ],
        valueRenderOption: 'UNFORMATTED_VALUE',
      );
      final ranges = got.valueRanges ?? const [];
      for (var j = 0; j < chunk.length; j++) {
        final (tab, a, _) = chunk[j];
        final values = ranges[j].values ?? const [];
        final map = result[tab] ??= {};
        for (var k = 0; k < values.length; k++) {
          map[a + k] = values[k];
        }
      }
    }
    return result;
  });

  @override
  Future<void> write(
    SheetWrite write,
    Map<String, int> widths,
    Future<void> Function(String tab, int firstRow) onAppended,
  ) => _guard(() async {
    for (final e in write.appends.entries) {
      final res = await _sheets.spreadsheets.values.append(
        sheets.ValueRange(values: e.value),
        spreadsheetId,
        '${e.key}!A1',
        valueInputOption: 'RAW',
        insertDataOption: 'INSERT_ROWS',
      );
      await onAppended(e.key, _firstRow(res.updates!.updatedRange!));
    }
    final metaRows = {for (final t in syncTables) t.sheet: t.metaRow};
    await _sheets.spreadsheets.values.batchUpdate(
      sheets.BatchUpdateValuesRequest(
        valueInputOption: 'RAW',
        data: [
          for (final e in write.updates.entries)
            for (final r in e.value.entries)
              sheets.ValueRange(
                range:
                    '${e.key}!A${r.key}:${columnLetter(widths[e.key]! - 1)}${r.key}',
                values: [r.value],
              ),
          // Key and value together, so a tab added in a later version
          // gets its Meta row on first write.
          for (final e in write.revisions.entries)
            sheets.ValueRange(
              range: '$metaSheet!A${metaRows[e.key]}:B${metaRows[e.key]}',
              values: [
                ['rev:${e.key}', e.value],
              ],
            ),
        ],
      ),
      spreadsheetId,
    );
  });

  /// `Tasks!A5:L7` -> 5
  static int _firstRow(String range) {
    final cells = range.split('!').last.split(':').first;
    return int.parse(cells.replaceAll(RegExp('[A-Z]'), ''));
  }

  Future<String> _imagesFolder() async {
    if (_imagesFolderId != null) return _imagesFolderId!;
    var id = await _findFile(_drive, 'images');
    if (id == null) {
      final root = await _drive.files.create(
        drive.File(
          name: spreadsheetTitle,
          mimeType: 'application/vnd.google-apps.folder',
          appProperties: {_appKey: 'root'},
        ),
      );
      final images = await _drive.files.create(
        drive.File(
          name: 'images',
          mimeType: 'application/vnd.google-apps.folder',
          parents: [root.id!],
          appProperties: {_appKey: 'images'},
        ),
      );
      id = images.id!;
    }
    return _imagesFolderId = id;
  }

  @override
  Future<String> uploadImage(String localPath, String name) => _guard(() async {
    final file = File(localPath);
    final created = await _drive.files.create(
      drive.File(name: name, parents: [await _imagesFolder()]),
      uploadMedia: drive.Media(
        file.openRead(),
        await file.length(),
        contentType: 'image/jpeg',
      ),
    );
    return created.id!;
  });

  @override
  Future<void> deleteImage(String fileId) => _guard(() async {
    try {
      await _drive.files.update(drive.File(trashed: true), fileId);
    } on drive.DetailedApiRequestError catch (e) {
      if (e.status != 404) rethrow;
    }
  });

  @override
  Future<void> clearRows(
    Map<String, List<int>> rows,
    Map<String, int> widths,
  ) => _guard(() async {
    await _sheets.spreadsheets.values.batchClear(
      sheets.BatchClearValuesRequest(
        ranges: [
          for (final e in rows.entries)
            for (final r in e.value)
              '${e.key}!A$r:${columnLetter(widths[e.key]! - 1)}$r',
        ],
      ),
      spreadsheetId,
    );
  });

  @override
  Future<void> downloadImage(String fileId, String localPath) =>
      _guard(() async {
        final media =
            await _drive.files.get(
                  fileId,
                  downloadOptions: drive.DownloadOptions.fullMedia,
                )
                as drive.Media;
        final file = File(localPath);
        await file.parent.create(recursive: true);
        final tmp = File('$localPath.part');
        await media.stream.pipe(tmp.openWrite());
        await tmp.rename(file.path);
      });
}

/// Maps API and network errors to the sync exceptions the UI understands.
Future<T> _guard<T>(Future<T> Function() body) async {
  try {
    return await body();
  } on sheets.DetailedApiRequestError catch (e) {
    if (e.status == 401 ||
        (e.status == 403 && '${e.message}'.contains('auth'))) {
      throw SyncAuthException(
        'Phiên đăng nhập Google đã hết hạn (${e.status}).',
      );
    }
    if (e.status == 429) throw const SyncQuotaException();
    rethrow;
  } on SocketException {
    throw const SyncOfflineException();
  } on http.ClientException {
    throw const SyncOfflineException();
  } on TimeoutException {
    throw const SyncOfflineException();
  }
}
