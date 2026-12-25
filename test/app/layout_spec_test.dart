import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/app/layout.dart';

void main() {
  const spec = LayoutSpec();

  test('Mode follows width', () {
    expect(spec.modeFor(400, 1), LayoutMode.compact);
    expect(spec.modeFor(800, 1), LayoutMode.medium);
    expect(spec.modeFor(1280, 1), LayoutMode.expanded);
  });

  test('Larger text switches to a simpler layout sooner', () {
    expect(spec.modeFor(1100, 1), LayoutMode.expanded);
    expect(spec.modeFor(1100, 1.3), LayoutMode.medium);
    expect(spec.modeFor(700, 1.3), LayoutMode.compact);
  });

  test('Breakpoints are parameters', () {
    const custom = LayoutSpec(mediumMinWidth: 500, expandedMinWidth: 900);
    expect(custom.modeFor(550, 1), LayoutMode.medium);
    expect(custom.modeFor(950, 1), LayoutMode.expanded);
  });

  test('Panes follow ratios and fill the width', () {
    final w = spec.paneWidths(1218, [0.5, 0.25, 0.25]);
    expect(w[0], closeAs(600));
    expect(w[1], closeAs(300));
    expect(w.reduce((a, b) => a + b) + 9 * 2, closeAs(1218));
  });

  test('No pane goes under the minimum width', () {
    final w = spec.paneWidths(1018, [0.8, 0.1, 0.1]);
    expect(w[1], closeAs(spec.minPaneWidth));
    expect(w[2], closeAs(spec.minPaneWidth));
    expect(w.reduce((a, b) => a + b) + 9 * 2, closeAs(1018));
  });

  test('Scale is proportional to width within bounds', () {
    expect(spec.scaleFor(LayoutMode.expanded, 1280), 1);
    expect(spec.scaleFor(LayoutMode.expanded, 1408), closeAs(1.1));
    expect(spec.scaleFor(LayoutMode.expanded, 4000), 1.2);
    expect(spec.scaleFor(LayoutMode.compact, 200), 0.9);
  });
}

Matcher closeAs(double v) => closeTo(v, 0.01);
