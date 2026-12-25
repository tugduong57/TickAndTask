import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/app/sizes.dart';

void main() {
  const params = SizeParams();

  test('Every size follows the scale', () {
    const a = AppSizes(params);
    const b = AppSizes(params, scale: 1.25);
    expect(b.textMd, closeTo(a.textMd * 1.25, 1e-9));
    expect(b.iconMd, closeTo(a.iconMd * 1.25, 1e-9));
    expect(b.tickBox, closeTo(a.tickBox * 1.25, 1e-9));
    expect(b.touch, closeTo(a.touch * 1.25, 1e-9));
    expect(b.space(4), closeTo(a.space(4) * 1.25, 1e-9));
  });

  test('Type ramp steps by the ratio', () {
    const z = AppSizes(params);
    expect(z.textMd, 14);
    expect(z.textLg / z.textMd, closeTo(params.typeRatio, 1e-9));
    expect(z.textSm / z.textXs, closeTo(params.typeRatio, 1e-9));
  });

  test('Density changes spacing only', () {
    const comfortable = AppSizes(params);
    final compact = AppSizes(params, density: Density.compact.factor);
    expect(compact.space(4), lessThan(comfortable.space(4)));
    expect(compact.textMd, comfortable.textMd);
    expect(compact.touch, comfortable.touch);
  });

  test('Changing a base parameter moves every derived size', () {
    const big = AppSizes(SizeParams(bodyText: 16, icon: 24));
    const z = AppSizes(params);
    expect(big.textXl, greaterThan(z.textXl));
    expect(big.tickBox, greaterThan(z.tickBox));
  });

  test('Tap targets stay at least the base touch size', () {
    const z = AppSizes(params);
    expect(z.touch, greaterThanOrEqualTo(44));
    expect(z.tickBox, lessThan(z.touch));
  });

  test('Tap area never under the hit target, whatever the UI size', () {
    const p = SizeParams();
    expect(const AppSizes(p, scale: 0.9).hit, p.hitTarget);
    // Fixed: a large UI must not grow hit areas and squeeze the calendar.
    expect(const AppSizes(p, scale: 1.25).hit, p.hitTarget);
    // Bubble height is asked of Android before any scale is known.
    expect(const AppSizes(p, scale: 1.25).bubbleHeight, 560);
    expect(const AppSizes(SizeParams(unit: 5)).bubbleHeight, 700);
  });

  test('Every new size comes from the parameters', () {
    const big = AppSizes(SizeParams(), scale: 1.2);
    const base = AppSizes(SizeParams());
    for (final (name, a, b) in [
      ('logo', big.logo, base.logo),
      ('chatLineMaxWidth', big.chatLineMaxWidth, base.chatLineMaxWidth),
      ('dialogWidth', big.dialogWidth, base.dialogWidth),
      ('miniDot', big.miniDot, base.miniDot),
      ('desktopDot', big.desktopDot, base.desktopDot),
    ]) {
      expect(a, closeTo(b * 1.2, 0.001), reason: name);
    }
  });
}
