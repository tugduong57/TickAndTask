import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// The few numbers every size in the UI is derived from.
///
/// Change one of these and the whole app follows: the type ramp, icons,
/// corners, tap targets and every component size are computed from them in
/// [AppSizes]. No widget writes a pixel value of its own.
@immutable
class SizeParams {
  const SizeParams({
    this.unit = 4,
    this.bodyText = 14,
    this.typeRatio = 1.18,
    this.icon = 20,
    this.radius = 10,
    this.touchTarget = 44,
    this.hitTarget = 48,
  });

  /// Spacing grid: `space(n)` is `n × unit`.
  final double unit;

  /// Body text size; the type ramp steps up and down from here.
  final double bodyText;

  /// Ratio between two steps of the type ramp.
  final double typeRatio;

  /// Standard icon size.
  final double icon;

  /// Standard corner radius (cards, inputs).
  final double radius;

  /// Visual size of buttons, tick boxes and rows; scales with the UI.
  final double touchTarget;

  /// Least area that reacts to a tap, whatever the UI size (Android's
  /// accessibility guideline). Visuals may be smaller; the hit area is not.
  final double hitTarget;
}

/// UI density chosen in Cài đặt: spacing only, text keeps its size.
enum Density {
  comfortable('Thoáng', 1),
  compact('Gọn', 0.8);

  const Density(this.label, this.factor);

  final String label;
  final double factor;
}

/// Overall size chosen in Cài đặt, multiplied with the window scale.
enum UiSize {
  small('Nhỏ', 0.9),
  medium('Vừa', 1),
  large('Lớn', 1.12),
  xlarge('Rất lớn', 1.25);

  const UiSize(this.label, this.factor);

  final String label;
  final double factor;
}

/// Every size used by widgets, computed from [SizeParams] and a scale.
///
/// [scale] = window scale (proportional to the window width, see
/// LayoutSpec.scaleFor) × the size picked in Cài đặt. [density] only
/// affects spacing.
@immutable
class AppSizes {
  const AppSizes(this.params, {this.scale = 1, this.density = 1});

  final SizeParams params;
  final double scale;
  final double density;

  double get _u => params.unit * scale;

  // ------------------------------------------------------------ spacing

  /// Spacing on the grid: `space(4)` is 16 at scale 1.
  double space(double n) => n * _u * density;

  /// Hairlines stay one physical-ish pixel whatever the scale.
  double get hairline => 1;

  // ------------------------------------------------------------ type ramp

  /// Step 0 is body text; each step multiplies by `typeRatio`.
  double text(double step) =>
      params.bodyText * math.pow(params.typeRatio, step) * scale;

  double get textXs => text(-2); // ~10: dots "+n", tiny counters
  double get textSm => text(-1); // ~12: meta lines, captions
  double get textMd => text(0); // 14: body
  double get textLg => text(1); // ~16.5: list titles, card titles
  double get textXl => text(2); // ~19.5: sheet titles
  double get textXxl => text(3); // ~23: page titles
  double get textHuge => text(4); // ~27: Desktop page titles

  // ------------------------------------------------------------ icons

  double get iconXs => params.icon * 0.65 * scale; // inline meta icons
  double get iconSm => params.icon * 0.85 * scale;
  double get iconMd => params.icon * scale;
  double get iconLg => params.icon * 1.2 * scale;
  double get iconXl => params.icon * 2 * scale; // empty states

  // ------------------------------------------------------------ corners

  double get radiusSm => params.radius * 0.5 * scale;
  double get radiusMd => params.radius * 0.8 * scale;
  double get radiusLg => params.radius * 1.2 * scale;
  double get radiusXl => params.radius * 2 * scale; // sheets
  double get radiusCard => params.radius * 1.6 * scale; // grouped cards

  // ------------------------------------------------------------ targets

  double get touch => params.touchTarget * scale;

  // ------------------------------------------------------------ components

  /// Tick box square; its tap area is [touch].
  double get tickBox => params.icon * 1.1 * scale;

  /// Status dots in phone calendar cells.
  double get dot => _u * 1.25;

  /// Status dots in Desktop calendar cells.
  double get desktopDot => _u * 2;

  /// Day number badge in calendar cells.
  double get dayBadge => textMd * 1.75;

  /// Most dots shown in one phone calendar cell or mini month before "+n".
  int get calendarMaxLines => 3;

  /// Calendar header shows the Project filter as a chip from this width.
  double get calendarHeaderWide => _u * 140;

  /// Week number column when "Hiện số tuần" is on.
  double get weekNumberColumn => _u * 7;

  /// Fling speed (px/s) that counts as a swipe to change month or week.
  double get swipeVelocity => 300 * scale;

  /// Rows of the week strip and the mini month.
  double get weekStripRow => touch * 1.1;
  double get miniDayRow => touch * 0.87;

  /// Project color square.
  double get projectDot => _u * 2;

  /// Image thumbnails in Chi tiết Task.
  double get thumbnail => _u * 22;

  /// Note toolbar buttons.
  double get toolButton => touch * 0.78;

  /// Color swatches when creating a Project.
  double get swatch => touch * 0.8;

  /// Slim title bar on Desktop.
  double get topBar => touch * 0.92;

  /// Bottom navigation bar on phones.
  double get navBar => touch * 1.45;

  /// Thin progress bar under the day title.
  double get progressBar => _u;

  /// Draggable pane divider hit area.
  double get divider => _u * 2.25;

  /// Floating snackbar width on wide windows.
  double get snackWidth => _u * 110;

  /// Width of content dialogs (sync log).
  double get dialogWidth => _u * 110;

  /// Least tap area of a small control ([SizeParams.hitTarget]). Not
  /// scaled: a larger UI already makes controls bigger, and growing the
  /// hit area with it would push layouts (the month title) for nothing.
  double get hit => params.hitTarget;

  /// App logo in headers (welcome, chat bubble).
  double get logo => iconLg * 1.3;

  /// Widest a chat line in the bubble may grow.
  double get chatLineMaxWidth => _u * 72;

  /// Height Android gives the expanded chat bubble, in dp (unscaled: the
  /// bubble is sized before the app knows the UI size).
  double get bubbleHeight => params.unit * 140;

  /// Small dots in the mini month of Đổi Deadline.
  double get miniDot => dot * 0.8;

  /// Height of the horizontal filter chip row.
  double get chipRow => touch;

  /// Least height of the Note editor.
  double get noteMinHeight => _u * 24;
}

extension SizesContext on BuildContext {
  /// Sizes for the current window and settings; defaults outside the app.
  AppSizes get sizes =>
      dependOnInheritedWidgetOfExactType<SizesScope>()?.sizes ??
      const AppSizes(SizeParams());

  /// Shorthand for `sizes.space(n)`.
  double space(double n) => sizes.space(n);
}

class SizesScope extends InheritedWidget {
  const SizesScope({super.key, required this.sizes, required super.child});

  final AppSizes sizes;

  @override
  bool updateShouldNotify(SizesScope old) =>
      old.sizes.scale != sizes.scale ||
      old.sizes.density != sizes.density ||
      old.sizes.params != sizes.params;
}
