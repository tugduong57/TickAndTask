import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'sizes.dart';

/// Three roles: blue is the main color (top bar, navigation, buttons,
/// selection, links), white cards on a pale blue-grey page are the
/// surfaces, and orange is the highlight, used sparingly (today).
/// Every size comes from [AppSizes], so the theme scales with the window.
class AppTheme {
  const AppTheme._();

  /// Main color; white text on it is 5.8:1.
  static const primary = Color(0xFF1565C0);

  /// Orange highlight (light theme). Use [AppColors.accent], which also
  /// has the dark-theme value, where the theme is at hand.
  static const accent = Color(0xFFE35000);

  static ThemeData light([AppSizes sizes = const AppSizes(SizeParams())]) =>
      build(Brightness.light, sizes);

  static ThemeData dark([AppSizes sizes = const AppSizes(SizeParams())]) =>
      build(Brightness.dark, sizes);

  /// [wide]: Desktop layouts, where a floating snackbar gets a fixed width
  /// instead of spanning the window.
  static ThemeData build(
    Brightness brightness,
    AppSizes z, {
    bool wide = false,
  }) {
    final colors = brightness == Brightness.light
        ? AppColors.light
        : AppColors.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: brightness,
      primary: colors.primary,
      onPrimary: colors.onPrimary,
      secondary: colors.accent,
      onSecondary: colors.onAccent,
      surface: colors.surface,
      outline: colors.outline,
    );
    final base = ThemeData(colorScheme: scheme, useMaterial3: true);
    final t = base.textTheme;
    // Type ramp from the size tokens; weights stay Material's.
    final text = t.copyWith(
      headlineMedium: t.headlineMedium?.copyWith(fontSize: z.textHuge),
      headlineSmall: t.headlineSmall?.copyWith(fontSize: z.textXxl),
      titleLarge: t.titleLarge?.copyWith(fontSize: z.textXl),
      titleMedium: t.titleMedium?.copyWith(fontSize: z.textLg),
      titleSmall: t.titleSmall?.copyWith(fontSize: z.textMd),
      bodyLarge: t.bodyLarge?.copyWith(fontSize: z.text(0.5)),
      bodyMedium: t.bodyMedium?.copyWith(fontSize: z.textMd),
      bodySmall: t.bodySmall?.copyWith(fontSize: z.textSm),
      labelLarge: t.labelLarge?.copyWith(fontSize: z.textMd),
      labelMedium: t.labelMedium?.copyWith(fontSize: z.textSm),
      labelSmall: t.labelSmall?.copyWith(fontSize: z.textXs),
    );
    RoundedRectangleBorder rounded(double r, [BorderSide? side]) =>
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(r),
          side: side ?? BorderSide.none,
        );
    return base.copyWith(
      textTheme: text,
      scaffoldBackgroundColor: colors.background,
      extensions: [colors],
      iconTheme: base.iconTheme.copyWith(size: z.iconMd),
      dividerTheme: DividerThemeData(color: colors.line, space: z.hairline),
      chipTheme: base.chipTheme.copyWith(
        side: BorderSide(color: colors.line),
        shape: rounded(z.radiusMd),
        labelStyle: text.labelLarge,
        padding: EdgeInsets.symmetric(horizontal: z.space(1)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(z.radiusMd),
        ),
        contentPadding: EdgeInsets.symmetric(
          horizontal: z.space(3),
          vertical: z.space(3),
        ),
      ),
      listTileTheme: ListTileThemeData(
        minVerticalPadding: z.space(2),
        titleTextStyle: text.bodyLarge?.copyWith(color: colors.ink),
        subtitleTextStyle: text.bodySmall?.copyWith(color: colors.inkMuted),
        iconColor: colors.inkMuted,
        contentPadding: EdgeInsets.symmetric(horizontal: z.space(4)),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: colors.surface,
        shape: rounded(z.radiusCard, BorderSide(color: colors.line)),
      ),
      // Solid blue bar with white text, under the status bar too.
      appBarTheme: AppBarTheme(
        backgroundColor: colors.bar,
        foregroundColor: colors.onBar,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: z.space(4),
        toolbarHeight: z.touch * 1.25,
        titleTextStyle: text.titleLarge?.copyWith(
          color: colors.onBar,
          fontWeight: FontWeight.w600,
        ),
        iconTheme: IconThemeData(color: colors.onBar, size: z.iconMd),
        actionsIconTheme: IconThemeData(color: colors.onBar, size: z.iconMd),
        // White status bar icons on the bar, in both themes.
        systemOverlayStyle: SystemUiOverlayStyle.light,
      ),
      dialogTheme: DialogThemeData(
        shape: rounded(z.radiusXl),
        titleTextStyle: text.titleLarge?.copyWith(
          color: colors.ink,
          fontWeight: FontWeight.w700,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(z.radiusXl)),
        ),
        backgroundColor: colors.surface,
        dragHandleSize: Size(z.space(8), z.space(1)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        shape: rounded(z.radiusLg),
        textStyle: text.bodyMedium,
      ),
      tooltipTheme: TooltipThemeData(
        textStyle: text.bodySmall?.copyWith(color: colors.surface),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        width: wide ? z.snackWidth : null,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: colors.background,
        indicatorColor: colors.primarySoft,
        minWidth: z.touch * 1.8,
        selectedIconTheme: IconThemeData(color: scheme.primary, size: z.iconLg),
        unselectedIconTheme: IconThemeData(
          color: colors.inkMuted,
          size: z.iconLg,
        ),
        selectedLabelTextStyle: text.labelMedium?.copyWith(
          color: scheme.primary,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelTextStyle: text.labelMedium?.copyWith(
          color: colors.inkMuted,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colors.surface,
        indicatorColor: colors.primarySoft,
        height: z.navBar,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => text.labelMedium?.copyWith(
            color: s.contains(WidgetState.selected)
                ? colors.primaryText
                : colors.inkMuted,
            fontWeight: s.contains(WidgetState.selected)
                ? FontWeight.w600
                : null,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(
            size: z.iconLg,
            color: s.contains(WidgetState.selected)
                ? colors.primaryText
                : colors.inkMuted,
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
          textStyle: WidgetStatePropertyAll(text.labelLarge),
          // Selected: pale blue fill, blue text; the rest white.
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected)
                ? colors.primarySoft
                : colors.surface,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled)
                ? null
                : s.contains(WidgetState.selected)
                ? colors.ink
                : colors.primaryText,
          ),
          iconColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? null : colors.primaryText,
          ),
          side: WidgetStatePropertyAll(BorderSide(color: colors.outline)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colors.primary,
          foregroundColor: colors.onPrimary,
          minimumSize: Size(z.touch, z.touch),
          textStyle: text.labelLarge,
          shape: rounded(z.radiusMd),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          // Readable blue for text (4.5:1 on the surfaces).
          foregroundColor: colors.primaryText,
          textStyle: text.labelLarge,
          shape: rounded(z.radiusMd),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.primaryText,
          textStyle: text.labelLarge,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: colors.primary,
        foregroundColor: colors.onPrimary,
        sizeConstraints: BoxConstraints.tightFor(
          width: z.touch * 1.3,
          height: z.touch * 1.3,
        ),
        shape: rounded(z.radiusCard),
        iconSize: z.iconLg,
      ),
    );
  }
}

/// Colors with a meaning in the app, beyond the Material scheme.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.background,
    required this.surface,
    required this.surfaceMuted,
    required this.line,
    required this.ink,
    required this.inkMuted,
    required this.overdue,
    required this.overdueSoft,
    required this.closed,
    required this.success,
    required this.primary,
    required this.onPrimary,
    required this.primarySoft,
    required this.primaryText,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.accentText,
    required this.outline,
    required this.bar,
    required this.onBar,
  });

  final Color background;
  final Color surface;
  final Color surfaceMuted;
  final Color line;
  final Color ink;
  final Color inkMuted;
  final Color overdue;
  final Color overdueSoft;
  final Color closed;
  final Color success;

  /// Blue: filled buttons, selected segment; [onPrimary] on it.
  final Color primary;
  final Color onPrimary;

  /// Pale blue: selected row, navigation indicator, chips.
  final Color primarySoft;

  /// Blue for text, readable on [primarySoft] and the surfaces (4.5:1).
  final Color primaryText;

  /// Orange highlight fill: the + button, today on the calendar.
  final Color accent;
  final Color onAccent;

  /// Pale orange behind today's date chip.
  final Color accentSoft;

  /// Orange for text, readable on [accentSoft] and the surfaces (4.5:1).
  final Color accentText;

  /// Border of segmented buttons and fields.
  final Color outline;

  /// Top bar: solid blue in the light theme; [onBar] on it.
  final Color bar;
  final Color onBar;

  static const light = AppColors(
    background: Color(0xFFF1F4FB),
    surface: Color(0xFFFFFFFF),
    surfaceMuted: Color(0xFFEEF4FC),
    line: Color(0xFFD4DDE6),
    ink: Color(0xFF171E26),
    inkMuted: Color(0xFF505863),
    overdue: Color(0xFFC62828),
    overdueSoft: Color(0xFFFBE4E2),
    closed: Color(0xFF7A8597),
    success: Color(0xFF2E7D32),
    primary: AppTheme.primary,
    onPrimary: Color(0xFFFFFFFF),
    primarySoft: Color(0xFFD6E7FB),
    primaryText: AppTheme.primary,
    accent: AppTheme.accent,
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFFBE5D8),
    accentText: Color(0xFFB03E00),
    outline: Color(0xFF8A9AB1),
    bar: AppTheme.primary,
    onBar: Color(0xFFFFFFFF),
  );

  static const dark = AppColors(
    background: Color(0xFF0E1521),
    surface: Color(0xFF162030),
    surfaceMuted: Color(0xFF1F2A3C),
    line: Color(0xFF2E3A4E),
    ink: Color(0xFFEDF2FA),
    inkMuted: Color(0xFFA5B1C4),
    overdue: Color(0xFFEF7A72),
    overdueSoft: Color(0xFF3D2423),
    closed: Color(0xFF7C889E),
    success: Color(0xFF7CC47F),
    primary: Color(0xFF7FAAF6),
    onPrimary: Color(0xFF0E1521),
    primarySoft: Color(0xFF1C3052),
    primaryText: Color(0xFF9CBEF8),
    accent: Color(0xFFFF8F3F),
    onAccent: Color(0xFF0E1521),
    accentSoft: Color(0xFF3E2816),
    accentText: Color(0xFFFFAA6B),
    outline: Color(0xFF5A6A82),
    bar: Color(0xFF17305A),
    onBar: Color(0xFFEDF2FA),
  );

  static AppColors of(BuildContext context) =>
      Theme.of(context).extension<AppColors>()!;

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      background: l(background, other.background),
      surface: l(surface, other.surface),
      surfaceMuted: l(surfaceMuted, other.surfaceMuted),
      line: l(line, other.line),
      ink: l(ink, other.ink),
      inkMuted: l(inkMuted, other.inkMuted),
      overdue: l(overdue, other.overdue),
      overdueSoft: l(overdueSoft, other.overdueSoft),
      closed: l(closed, other.closed),
      success: l(success, other.success),
      primary: l(primary, other.primary),
      onPrimary: l(onPrimary, other.onPrimary),
      primarySoft: l(primarySoft, other.primarySoft),
      primaryText: l(primaryText, other.primaryText),
      accent: l(accent, other.accent),
      onAccent: l(onAccent, other.onAccent),
      accentSoft: l(accentSoft, other.accentSoft),
      accentText: l(accentText, other.accentText),
      outline: l(outline, other.outline),
      bar: l(bar, other.bar),
      onBar: l(onBar, other.onBar),
    );
  }
}

/// Colors offered for a Project or a Group. Sixteen, so the many Groups of
/// one Project can each have their own; all keep a white tick readable.
const projectPalette = [
  Color(0xFF1E66D0),
  Color(0xFF2E9E5B),
  Color(0xFF8A4FD8),
  Color(0xFFD9571C),
  Color(0xFFD23F7A),
  Color(0xFF0F9AA8),
  Color(0xFFB8860B),
  Color(0xFF6B7280),
  Color(0xFFC62828),
  Color(0xFF3949AB),
  Color(0xFF00796B),
  Color(0xFF558B2F),
  Color(0xFFEF6C00),
  Color(0xFF6D4C41),
  Color(0xFF0277BD),
  Color(0xFFAD1457),
];
