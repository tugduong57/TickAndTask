/// Vietnamese labels. Written by hand so they work without loading intl
/// date symbols, including in background isolates.
library;

import 'dates.dart';

const weekdayShort = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

const _weekdayLong = [
  'Thứ Hai',
  'Thứ Ba',
  'Thứ Tư',
  'Thứ Năm',
  'Thứ Sáu',
  'Thứ Bảy',
  'Chủ Nhật',
];

String _two(int n) => n.toString().padLeft(2, '0');

/// T2 ... CN for [weekday] 1..7.
String weekdayLabel(int weekday) => weekdayShort[weekday - 1];

/// 12/11
String formatDayMonth(DateTime d) => '${_two(d.day)}/${_two(d.month)}';

/// 12/11/2026
String formatDate(DateTime d) => '${formatDayMonth(d)}/${d.year}';

/// T5, 12/11
String formatShortDay(DateTime d) =>
    '${weekdayLabel(d.weekday)}, ${formatDayMonth(d)}';

/// Thứ Năm, 12/11/2026
String formatLongDay(DateTime d) =>
    '${_weekdayLong[d.weekday - 1]}, ${formatDate(d)}';

/// T5, 12/11/2026 · 17:00  /  T5, 12/11/2026  /  Không hạn
String formatDeadline(String? date, String? time, {bool withYear = true}) {
  if (date == null) return 'Không hạn';
  final d = parseDateKey(date);
  final day = withYear
      ? '${weekdayLabel(d.weekday)}, ${formatDate(d)}'
      : formatShortDay(d);
  return time == null ? day : '$day · $time';
}

/// History values are `yyyy-MM-dd` or `yyyy-MM-dd HH:mm`.
String formatHistoryDeadline(String? value) {
  if (value == null) return 'Không hạn';
  final parts = value.split(' ');
  return formatDeadline(parts[0], parts.length > 1 ? parts[1] : null);
}

String formatTime(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

/// Đồng bộ lần cuối: 08:32, or 12/11 08:32 when not today.
String formatSyncTime(DateTime at, DateTime now) => isSameDay(at, now)
    ? formatTime(at)
    : '${formatDayMonth(at)} ${formatTime(at)}';

String monthTitle(DateTime month) => 'Tháng ${month.month}';
