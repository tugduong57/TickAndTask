import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import '../app/layout.dart';

/// Where and how big the Windows window was, restored at the next start.
@immutable
class WindowBounds {
  const WindowBounds(this.rect, {this.maximized = false});

  final Rect rect;
  final bool maximized;

  static final minSize = const LayoutSpec().minWindow;
  static const key = 'window';

  Map<String, Object> toJson() => {
    'x': rect.left,
    'y': rect.top,
    'w': rect.width,
    'h': rect.height,
    'max': maximized,
  };

  /// Null when missing, broken or too small to be a real window.
  static WindowBounds? fromJson(String? raw) {
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final rect = Rect.fromLTWH(
        (j['x'] as num).toDouble(),
        (j['y'] as num).toDouble(),
        (j['w'] as num).toDouble(),
        (j['h'] as num).toDouble(),
      );
      if (rect.width < minSize.width || rect.height < minSize.height) {
        return null;
      }
      return WindowBounds(rect, maximized: j['max'] as bool? ?? false);
    } on Object {
      return null;
    }
  }

  /// Unchanged when the top-left corner is on one of [screens]; else
  /// fitted into the first (primary) screen.
  WindowBounds placeOn(List<Rect> screens) {
    if (screens.isEmpty) return this;
    final corner = rect.topLeft + const Offset(40, 10);
    if (screens.any((s) => s.contains(corner))) return this;
    return fitInto(screens.first);
  }

  /// Keeps the title bar reachable after a monitor was unplugged: the
  /// window is moved back so its top-left corner is on the [screen].
  WindowBounds fitInto(Rect screen) {
    final w = rect.width.clamp(minSize.width, screen.width).toDouble();
    final h = rect.height.clamp(minSize.height, screen.height).toDouble();
    final x = rect.left.clamp(screen.left, screen.right - w).toDouble();
    final y = rect.top.clamp(screen.top, screen.bottom - h).toDouble();
    return WindowBounds(Rect.fromLTWH(x, y, w, h), maximized: maximized);
  }
}

/// Windows only: restores the last window bounds and saves them as the
/// window moves (debounced).
class WindowState with WindowListener {
  WindowState._(this._prefs);

  final SharedPreferences _prefs;
  Timer? _save;

  static Future<void> init(SharedPreferences prefs) async {
    if (kIsWeb || !Platform.isWindows) return;
    await windowManager.ensureInitialized();
    final saved = WindowBounds.fromJson(prefs.getString(WindowBounds.key));
    await windowManager.setMinimumSize(WindowBounds.minSize);
    if (saved != null) {
      final screens = [
        for (final d in await screenRetriever.getAllDisplays())
          (d.visiblePosition ?? Offset.zero) & (d.visibleSize ?? d.size),
      ];
      await windowManager.setBounds(saved.placeOn(screens).rect);
      if (saved.maximized) await windowManager.maximize();
    }
    windowManager.addListener(WindowState._(prefs));
  }

  void _schedule() {
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 600), () async {
      final maximized = await windowManager.isMaximized();
      // Maximized: keep the normal bounds from before.
      final previous = WindowBounds.fromJson(
        _prefs.getString(WindowBounds.key),
      );
      final rect = maximized && previous != null
          ? previous.rect
          : await windowManager.getBounds();
      await _prefs.setString(
        WindowBounds.key,
        jsonEncode(WindowBounds(rect, maximized: maximized).toJson()),
      );
    });
  }

  @override
  void onWindowResized() => _schedule();

  @override
  void onWindowMoved() => _schedule();

  @override
  void onWindowMaximize() => _schedule();

  @override
  void onWindowUnmaximize() => _schedule();
}
