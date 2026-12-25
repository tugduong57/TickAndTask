import 'dart:convert';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/services/window_state.dart';

void main() {
  test('Window bounds round-trip and reject nonsense', () {
    const b = WindowBounds(Rect.fromLTWH(100, 80, 1280, 800), maximized: true);
    final back = WindowBounds.fromJson(jsonEncode(b.toJson()))!;
    expect(back.rect, b.rect);
    expect(back.maximized, isTrue);
    expect(WindowBounds.fromJson(null), isNull);
    expect(WindowBounds.fromJson('{oops'), isNull);
    expect(
      WindowBounds.fromJson('{"x":0,"y":0,"w":100,"h":100,"max":false}'),
      isNull,
    );
  });

  test('A window left on an unplugged monitor comes back on screen', () {
    const screen = Rect.fromLTWH(0, 0, 1920, 1080);
    const lost = WindowBounds(Rect.fromLTWH(2500, 300, 1200, 800));
    final fitted = lost.fitInto(screen);
    expect(fitted.rect.right, lessThanOrEqualTo(screen.right));
    expect(fitted.rect.size, const Size(1200, 800));
    const huge = WindowBounds(Rect.fromLTWH(-50, -40, 4000, 3000));
    final f2 = huge.fitInto(screen);
    expect(screen.contains(f2.rect.topLeft), isTrue);
    expect(f2.rect.width, 1920);
  });

  test('Bounds stay put when still on a screen, else move to the first', () {
    const left = Rect.fromLTWH(0, 0, 1920, 1080);
    const right = Rect.fromLTWH(1920, 0, 2560, 1440);
    const onRight = WindowBounds(Rect.fromLTWH(2100, 100, 1200, 800));
    expect(onRight.placeOn([left, right]).rect, onRight.rect);
    final moved = onRight.placeOn([left]);
    expect(left.contains(moved.rect.topLeft), isTrue);
  });
}
