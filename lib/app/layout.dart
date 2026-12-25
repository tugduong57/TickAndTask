import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// How the window is split.
enum LayoutMode {
  /// One pane at a time with bottom tabs (phone).
  compact,

  /// Two panes side by side.
  medium,

  /// Three panes: Lịch | List Task | Chi tiết.
  expanded,
}

/// Every number the responsive layout depends on, in one place.
///
/// Breakpoints and pane minimums are in logical pixels at size 1 and are
/// multiplied by the text scale and the UI size picked in Cài đặt, so larger
/// text switches to a simpler layout sooner instead of squeezing it. Pane
/// sizes are ratios of the available width, clamped by [minPaneWidth]; the
/// user can drag the dividers and the ratios they choose are saved per
/// layout. Component sizes live in AppSizes (sizes.dart).
@immutable
class LayoutSpec {
  const LayoutSpec({
    this.mediumMinWidth = 600,
    this.expandedMinWidth = 1000,
    this.minPaneWidth = 260,
    this.referenceWidths = const {
      LayoutMode.compact: 400,
      LayoutMode.medium: 800,
      LayoutMode.expanded: 1280,
    },
    this.scaleRange = (0.9, 1.2),
    this.defaultRatios = const {
      'today.expanded': [0.55, 0.45],
      'calendar.medium': [0.56, 0.44],
      'calendar.expanded': [0.48, 0.26, 0.26],
      'tasks.expanded': [0.55, 0.45],
    },
    this.contentMaxWidth = 760,
    this.minWindow = const Size(480, 560),
  });

  final double mediumMinWidth;
  final double expandedMinWidth;

  /// No pane gets narrower than this, whatever the ratio.
  final double minPaneWidth;

  /// Width at which [scale] is 1 for each mode.
  final Map<LayoutMode, double> referenceWidths;

  /// Lower and upper bound of [scale].
  final (double, double) scaleRange;

  /// Pane ratios before the user drags anything, by layout id.
  final Map<String, List<double>> defaultRatios;

  /// Single-pane content (settings, project list) is centred up to this width.
  final double contentMaxWidth;

  /// Smallest Desktop window: one phone-like column still fits.
  final Size minWindow;

  /// [sizeScale] is text scale × UI size; only enlargements move the
  /// breakpoints, so a small UI size does not cram three panes.
  LayoutMode modeFor(double width, double sizeScale) {
    final s = math.max(1.0, sizeScale);
    if (width >= expandedMinWidth * s) return LayoutMode.expanded;
    if (width >= mediumMinWidth * s) return LayoutMode.medium;
    return LayoutMode.compact;
  }

  /// Spacing multiplier: proportional to the window width relative to the
  /// mode's reference width, within [scaleRange].
  double scaleFor(LayoutMode mode, double width) {
    final ratio = width / referenceWidths[mode]!;
    return ratio.clamp(scaleRange.$1, scaleRange.$2);
  }

  /// Splits [total] by [ratios], keeping each pane at least [minPaneWidth]
  /// × [scale], with [divider] between panes. Panes that cannot fit at the
  /// minimum share the space evenly.
  List<double> paneWidths(
    double total,
    List<double> ratios, {
    double divider = 9,
    double scale = 1,
  }) {
    final minPaneWidth = this.minPaneWidth * scale;
    final dividerWidth = divider;
    final n = ratios.length;
    final available = total - dividerWidth * (n - 1);
    if (available <= minPaneWidth * n) {
      return List.filled(n, math.max(0, available / n));
    }
    final sum = ratios.fold<double>(0, (a, b) => a + b);
    final widths = [for (final r in ratios) available * r / sum];
    // Raise panes under the minimum, taking the space from the others in
    // proportion to how much room they have above it.
    for (var pass = 0; pass < n; pass++) {
      final deficit = widths.fold<double>(
        0,
        (a, w) => a + math.max(0, minPaneWidth - w),
      );
      if (deficit <= 0.01) break;
      final slack = widths.fold<double>(
        0,
        (a, w) => a + math.max(0, w - minPaneWidth),
      );
      for (var i = 0; i < n; i++) {
        if (widths[i] < minPaneWidth) {
          widths[i] = minPaneWidth;
        } else {
          widths[i] -= deficit * (widths[i] - minPaneWidth) / slack;
        }
      }
    }
    return widths;
  }
}

/// Mode and spec for the current window, available to every widget.
class LayoutScope extends InheritedWidget {
  const LayoutScope({
    super.key,
    required this.spec,
    required this.mode,
    required super.child,
  });

  final LayoutSpec spec;
  final LayoutMode mode;

  static LayoutScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LayoutScope>()!;

  static LayoutScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LayoutScope>();

  @override
  bool updateShouldNotify(LayoutScope old) =>
      old.mode != mode || old.spec != spec;
}

extension LayoutContext on BuildContext {
  LayoutMode get layoutMode =>
      LayoutScope.maybeOf(this)?.mode ?? LayoutMode.compact;

  bool get isCompact => layoutMode == LayoutMode.compact;

  bool get isExpanded => layoutMode == LayoutMode.expanded;
}
