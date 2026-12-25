import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('tick_and_task/app');

/// Folder under Pictures where Android saves downloaded images; must match
/// MainActivity.saveImage.
const androidImageFolder = 'Tick and Task';

/// File name for a downloaded copy of an image, e.g.
/// `tick_and_task_20261111_1405_2.jpg`.
String downloadName(DateTime now, [int? index]) {
  String two(int n) => n.toString().padLeft(2, '0');
  final stamp =
      '${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}';
  return 'tick_and_task_$stamp${index == null ? '' : '_$index'}.jpg';
}

/// What happened to a download, as a short line for a SnackBar.
sealed class DownloadResult {
  const DownloadResult();
  String get message;
}

class Downloaded extends DownloadResult {
  const Downloaded(this.where);
  final String where;
  @override
  String get message => 'Đã tải xuống $where';
}

class DownloadCancelled extends DownloadResult {
  const DownloadCancelled();
  @override
  String get message => '';
}

class DownloadFailed extends DownloadResult {
  const DownloadFailed(this.message);
  @override
  final String message;
}

/// Copies the image at [source] somewhere the user can find it: the
/// phone's gallery (Pictures/Tick and Task) on Android, a place the user
/// picks on desktop.
Future<DownloadResult> downloadImage(String source, String name) async {
  if (!File(source).existsSync()) {
    return const DownloadFailed('Ảnh chưa có trên máy, thử lại sau');
  }
  try {
    if (Platform.isAndroid) {
      final saved = await _channel.invokeMethod<String>('saveImage', {
        'path': source,
        'name': name,
      });
      return saved == null
          ? const DownloadFailed('Không lưu được ảnh')
          : Downloaded('vào Ảnh › $androidImageFolder');
    }
    final where = await getSaveLocation(
      suggestedName: name,
      acceptedTypeGroups: const [
        XTypeGroup(label: 'JPEG', extensions: ['jpg', 'jpeg']),
      ],
    );
    if (where == null) return const DownloadCancelled();
    await File(source).copy(where.path);
    return Downloaded(where.path);
  } on PlatformException catch (e) {
    return DownloadFailed(
      e.code == 'permission'
          ? 'Cần cho phép lưu ảnh, rồi bấm Tải xuống lại'
          : 'Không lưu được ảnh: ${e.message ?? e.code}',
    );
  } on Object catch (e) {
    return DownloadFailed('Không lưu được ảnh: $e');
  }
}
