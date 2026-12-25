import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app/sizes.dart';

/// Per-device settings. Not synced: each device keeps its own layout,
/// theme and reminder choices.
@immutable
class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.mondayFirst = true,
    this.showWeekNumbers = false,
    this.remindDayBefore = true,
    this.remindOnTime = true,
    this.reminderMinutes = 8 * 60,
    this.paneRatios = const {},
    this.uiSize = UiSize.medium,
    this.density = Density.comfortable,
    this.scaleWithWindow = true,
    this.showClosedInTaskTab = false,
    this.digestEnabled = true,
    this.digestMinutes = 8 * 60,
    this.onboarded = false,
    this.bubbles = true,
    this.lunar = false,
    this.backgroundSyncMinutes = 15,
  });

  final ThemeMode themeMode;
  final bool mondayFirst;
  final bool showWeekNumbers;
  final bool remindDayBefore;
  final bool remindOnTime;

  /// Reminder time for Tasks without a time, minutes after midnight.
  final int reminderMinutes;

  /// Pane ratios the user dragged to, by layout id.
  final Map<String, List<double>> paneRatios;

  /// Overall UI size, on top of the window scale.
  final UiSize uiSize;
  final Density density;

  /// Sizes grow and shrink with the window width (within LayoutSpec bounds).
  final bool scaleWithWindow;

  /// Tab Task: Đã đóng group expanded.
  final bool showClosedInTaskTab;

  /// Bản tin sáng: one notification with the day's count, at
  /// [digestMinutes] after midnight. Runs alongside per-Task reminders.
  final bool digestEnabled;
  final int digestMinutes;

  /// The first-run welcome has been seen.
  final bool onboarded;

  /// Android: scheduled messages arrive as a chat bubble (when Android
  /// allows bubbles for the app), not only as a notification.
  final bool bubbles;

  /// Lunar dates on the calendar.
  final bool lunar;

  /// Android background sync interval in minutes (minimum 15 for WorkManager).
  final int backgroundSyncMinutes;

  AppSettings copyWith({
    ThemeMode? themeMode,
    bool? mondayFirst,
    bool? showWeekNumbers,
    bool? remindDayBefore,
    bool? remindOnTime,
    int? reminderMinutes,
    Map<String, List<double>>? paneRatios,
    UiSize? uiSize,
    Density? density,
    bool? scaleWithWindow,
    bool? showClosedInTaskTab,
    bool? digestEnabled,
    int? digestMinutes,
    bool? onboarded,
    bool? bubbles,
    bool? lunar,
    int? backgroundSyncMinutes,
  }) => AppSettings(
    themeMode: themeMode ?? this.themeMode,
    mondayFirst: mondayFirst ?? this.mondayFirst,
    showWeekNumbers: showWeekNumbers ?? this.showWeekNumbers,
    remindDayBefore: remindDayBefore ?? this.remindDayBefore,
    remindOnTime: remindOnTime ?? this.remindOnTime,
    reminderMinutes: reminderMinutes ?? this.reminderMinutes,
    paneRatios: paneRatios ?? this.paneRatios,
    uiSize: uiSize ?? this.uiSize,
    density: density ?? this.density,
    scaleWithWindow: scaleWithWindow ?? this.scaleWithWindow,
    showClosedInTaskTab: showClosedInTaskTab ?? this.showClosedInTaskTab,
    digestEnabled: digestEnabled ?? this.digestEnabled,
    digestMinutes: digestMinutes ?? this.digestMinutes,
    onboarded: onboarded ?? this.onboarded,
    bubbles: bubbles ?? this.bubbles,
    lunar: lunar ?? this.lunar,
    backgroundSyncMinutes: backgroundSyncMinutes ?? this.backgroundSyncMinutes,
  );

  Map<String, Object?> toJson() => {
    'themeMode': themeMode.name,
    'mondayFirst': mondayFirst,
    'showWeekNumbers': showWeekNumbers,
    'remindDayBefore': remindDayBefore,
    'remindOnTime': remindOnTime,
    'reminderMinutes': reminderMinutes,
    'paneRatios': paneRatios,
    'uiSize': uiSize.name,
    'density': density.name,
    'scaleWithWindow': scaleWithWindow,
    'showClosedInTaskTab': showClosedInTaskTab,
    'digestEnabled': digestEnabled,
    'digestMinutes': digestMinutes,
    'onboarded': onboarded,
    'bubbles': bubbles,
    'lunar': lunar,
    'backgroundSyncMinutes': backgroundSyncMinutes,
  };

  factory AppSettings.fromJson(Map<String, Object?> json) {
    const d = AppSettings();
    return AppSettings(
      themeMode: ThemeMode.values.asNameMap()[json['themeMode']] ?? d.themeMode,
      mondayFirst: json['mondayFirst'] as bool? ?? d.mondayFirst,
      showWeekNumbers: json['showWeekNumbers'] as bool? ?? d.showWeekNumbers,
      remindDayBefore: json['remindDayBefore'] as bool? ?? d.remindDayBefore,
      remindOnTime: json['remindOnTime'] as bool? ?? d.remindOnTime,
      reminderMinutes: json['reminderMinutes'] as int? ?? d.reminderMinutes,
      uiSize: UiSize.values.asNameMap()[json['uiSize']] ?? d.uiSize,
      density: Density.values.asNameMap()[json['density']] ?? d.density,
      scaleWithWindow: json['scaleWithWindow'] as bool? ?? d.scaleWithWindow,
      showClosedInTaskTab:
          json['showClosedInTaskTab'] as bool? ?? d.showClosedInTaskTab,
      digestEnabled: json['digestEnabled'] as bool? ?? d.digestEnabled,
      digestMinutes: json['digestMinutes'] as int? ?? d.digestMinutes,
      onboarded: json['onboarded'] as bool? ?? d.onboarded,
      bubbles: json['bubbles'] as bool? ?? d.bubbles,
      lunar: json['lunar'] as bool? ?? d.lunar,
      backgroundSyncMinutes:
          json['backgroundSyncMinutes'] as int? ?? d.backgroundSyncMinutes,
      paneRatios: {
        for (final e
            in (json['paneRatios'] as Map<String, Object?>? ?? {}).entries)
          e.key: [for (final v in e.value as List) (v as num).toDouble()],
      },
    );
  }

  static const _key = 'settings';

  static AppSettings load(SharedPreferences prefs) {
    final raw = prefs.getString(_key);
    if (raw == null) return const AppSettings();
    try {
      return AppSettings.fromJson(jsonDecode(raw) as Map<String, Object?>);
    } on FormatException {
      return const AppSettings();
    }
  }

  Future<void> save(SharedPreferences prefs) =>
      prefs.setString(_key, jsonEncode(toJson()));
}
