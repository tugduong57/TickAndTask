import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Longest side of a stored image, as agreed in the design.
const imageMaxSide = 1600;

class StoredImage {
  const StoredImage(this.path, this.width, this.height);

  final String path;
  final int width;
  final int height;
}

/// Compressed image copies on this device.
abstract final class ImageStore {
  @visibleForTesting
  static Directory? directoryOverride;

  static Future<Directory> directory() async {
    final override = directoryOverride;
    if (override != null) {
      await override.create(recursive: true);
      return override;
    }
    final dir = Directory(
      p.join((await getApplicationSupportDirectory()).path, 'images'),
    );
    await dir.create(recursive: true);
    return dir;
  }

  static Future<String> pathFor(String id) async =>
      p.join((await directory()).path, '$id.jpg');

  /// Shrinks to [imageMaxSide], re-encodes as JPEG and saves as `<id>.jpg`.
  /// Returns null when [bytes] is not an image.
  static Future<StoredImage?> save(String id, Uint8List bytes) async {
    final path = await pathFor(id);
    final size = await compute(_compress, (bytes, path));
    return size == null ? null : StoredImage(path, size.$1, size.$2);
  }
}

(int, int)? _compress((Uint8List, String) args) {
  final (bytes, path) = args;
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  final oriented = img.bakeOrientation(decoded);
  final longest = math.max(oriented.width, oriented.height);
  final resized = longest <= imageMaxSide
      ? oriented
      : img.copyResize(
          oriented,
          width: oriented.width >= oriented.height ? imageMaxSide : null,
          height: oriented.height > oriented.width ? imageMaxSide : null,
          interpolation: img.Interpolation.average,
        );
  File(path).writeAsBytesSync(img.encodeJpg(resized, quality: 85));
  return (resized.width, resized.height);
}
