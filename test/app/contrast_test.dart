import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/app/theme.dart';

double _lum(Color c) {
  double ch(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
}

double ratio(Color a, Color b) {
  final la = _lum(a), lb = _lum(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  // WCAG AA: 4.5:1 for normal text, 3:1 for large text and closed items.
  for (final (name, c) in [
    ('light', AppColors.light),
    ('dark', AppColors.dark),
  ]) {
    test('$name: text colours are readable', () {
      for (final bg in [c.background, c.surface, c.surfaceMuted]) {
        expect(ratio(c.ink, bg), greaterThanOrEqualTo(7));
        expect(ratio(c.inkMuted, bg), greaterThanOrEqualTo(4.5));
        expect(ratio(c.closed, bg), greaterThanOrEqualTo(3));
      }
      expect(ratio(c.overdue, c.overdueSoft), greaterThanOrEqualTo(4.5));
    });
  }

  for (final (name, c) in [
    ('light', AppColors.light),
    ('dark', AppColors.dark),
  ]) {
    test('$name: blue and orange text on their chips and surfaces', () {
      for (final bg in [c.primarySoft, c.surface, c.background]) {
        expect(ratio(c.primaryText, bg), greaterThanOrEqualTo(4.5));
      }
      for (final bg in [c.accentSoft, c.surface, c.background]) {
        expect(ratio(c.accentText, bg), greaterThanOrEqualTo(4.5));
      }
    });

    test('$name: text on filled blue and orange', () {
      // Button labels: 4.5:1. The orange fill carries the + icon and the
      // bold day number of today: 3:1, as for large text and icons.
      expect(ratio(c.onPrimary, c.primary), greaterThanOrEqualTo(4.5));
      expect(ratio(c.onAccent, c.accent), greaterThanOrEqualTo(3));
    });
  }
}
