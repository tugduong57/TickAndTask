/// Date helpers. Deadlines are local calendar dates, stored as `yyyy-MM-dd`.
library;

typedef Clock = DateTime Function();

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String _two(int n) => n.toString().padLeft(2, '0');

String dateKey(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

DateTime parseDateKey(String key) {
  final parts = key.split('-');
  return DateTime(
    int.parse(parts[0]),
    int.parse(parts[1]),
    int.parse(parts[2]),
  );
}

String timeKey(int hour, int minute) => '${_two(hour)}:${_two(minute)}';

/// Returns (hour, minute) from `HH:mm`.
(int, int) parseTimeKey(String key) {
  final parts = key.split(':');
  return (int.parse(parts[0]), int.parse(parts[1]));
}

DateTime addDays(DateTime d, int days) =>
    DateTime(d.year, d.month, d.day + days);

/// Whole calendar days from [from] to [to]; positive when [to] is later.
int daysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// First day of the week holding [d].
DateTime startOfWeek(DateTime d, {required bool mondayFirst}) {
  final weekday = d.weekday; // 1 = Monday ... 7 = Sunday
  final offset = mondayFirst ? weekday - 1 : weekday % 7;
  return addDays(dateOnly(d), -offset);
}

/// "Thứ 2 tới": the next Monday strictly after [d].
DateTime nextMonday(DateTime d) {
  final days = 8 - d.weekday;
  return addDays(dateOnly(d), days == 0 ? 7 : days);
}

/// Days shown in the month grid: whole weeks covering the month.
List<DateTime> monthGridDays(DateTime month, {required bool mondayFirst}) {
  final first = DateTime(month.year, month.month);
  final last = DateTime(month.year, month.month + 1, 0);
  final start = startOfWeek(first, mondayFirst: mondayFirst);
  final end = addDays(startOfWeek(last, mondayFirst: mondayFirst), 6);
  return [for (var d = start; !d.isAfter(end); d = addDays(d, 1)) d];
}

/// ISO 8601 week number.
int isoWeekNumber(DateTime d) {
  final thursday = addDays(dateOnly(d), 4 - d.weekday);
  final firstThursday = DateTime(thursday.year, 1, 1);
  return daysBetween(firstThursday, thursday) ~/ 7 + 1;
}

int toMs(DateTime d) => d.toUtc().millisecondsSinceEpoch;

DateTime fromMs(int ms) =>
    DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
