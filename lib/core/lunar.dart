/// Vietnamese lunar calendar (âm lịch), after Hồ Ngọc Đức's algorithm
/// (https://www.informatik.uni-leipzig.de/~duc/amlich/), computed for the
/// UTC+7 time zone as used in Việt Nam.
library;

import 'dart:math' as math;

/// A lunar date. [leap] marks a leap month (tháng nhuận).
class LunarDate {
  const LunarDate(this.day, this.month, this.year, {this.leap = false});

  final int day;
  final int month;
  final int year;
  final bool leap;

  /// Short label for a calendar cell: "1/8" on mùng 1, else the day.
  String get cellLabel => day == 1 ? '1/$month${leap ? 'n' : ''}' : '$day';

  /// Mùng 1 and rằm (15).
  bool get isNotable => day == 1 || day == 15;

  @override
  bool operator ==(Object other) =>
      other is LunarDate &&
      other.day == day &&
      other.month == month &&
      other.year == year &&
      other.leap == leap;

  @override
  int get hashCode => Object.hash(day, month, year, leap);

  @override
  String toString() => '$day/$month${leap ? ' nhuận' : ''}/$year';
}

const _timeZone = 7.0;

int _int(double d) => d.floor();

/// Julian day number of a Gregorian date.
int jdFromDate(int dd, int mm, int yy) {
  final a = (14 - mm) ~/ 12;
  final y = yy + 4800 - a;
  final m = mm + 12 * a - 3;
  var jd =
      dd + (153 * m + 2) ~/ 5 + 365 * y + y ~/ 4 - y ~/ 100 + y ~/ 400 - 32045;
  if (jd < 2299161) {
    jd = dd + (153 * m + 2) ~/ 5 + 365 * y + y ~/ 4 - 32083;
  }
  return jd;
}

/// Day number of the k-th new moon after 1900-01-01 13:52 UTC.
int _newMoonDay(int k) {
  final t = k / 1236.85;
  final t2 = t * t;
  final t3 = t2 * t;
  const dr = math.pi / 180;
  var jd1 = 2415020.75933 + 29.53058868 * k + 0.0001178 * t2 - 0.000000155 * t3;
  jd1 += 0.00033 * math.sin((166.56 + 132.87 * t - 0.009173 * t2) * dr);
  final m = 359.2242 + 29.10535608 * k - 0.0000333 * t2 - 0.00000347 * t3;
  final mpr = 306.0253 + 385.81691806 * k + 0.0107306 * t2 + 0.00001236 * t3;
  final f = 21.2964 + 390.67050646 * k - 0.0016528 * t2 - 0.00000239 * t3;
  var c1 =
      (0.1734 - 0.000393 * t) * math.sin(m * dr) +
      0.0021 * math.sin(2 * dr * m);
  c1 = c1 - 0.4068 * math.sin(mpr * dr) + 0.0161 * math.sin(dr * 2 * mpr);
  c1 = c1 - 0.0004 * math.sin(dr * 3 * mpr);
  c1 = c1 + 0.0104 * math.sin(dr * 2 * f) - 0.0051 * math.sin(dr * (m + mpr));
  c1 =
      c1 -
      0.0074 * math.sin(dr * (m - mpr)) +
      0.0004 * math.sin(dr * (2 * f + m));
  c1 =
      c1 -
      0.0004 * math.sin(dr * (2 * f - m)) -
      0.0006 * math.sin(dr * (2 * f + mpr));
  c1 =
      c1 +
      0.0010 * math.sin(dr * (2 * f - mpr)) +
      0.0005 * math.sin(dr * (2 * mpr + m));
  final double deltat;
  if (t < -11) {
    deltat =
        0.001 +
        0.000839 * t +
        0.0002261 * t2 -
        0.00000845 * t3 -
        0.000000081 * t * t3;
  } else {
    deltat = -0.000278 + 0.000265 * t + 0.000262 * t2;
  }
  final jdNew = jd1 + c1 - deltat;
  return _int(jdNew + 0.5 + _timeZone / 24);
}

/// Sun longitude sector (0..11) at the start of day [jdn].
int _sunLongitude(int jdn) {
  final t = (jdn - 2451545.5 - _timeZone / 24) / 36525;
  final t2 = t * t;
  const dr = math.pi / 180;
  final m = 357.52910 + 35999.05030 * t - 0.0001559 * t2 - 0.00000048 * t * t2;
  final l0 = 280.46645 + 36000.76983 * t + 0.0003032 * t2;
  var dl = (1.914600 - 0.004817 * t - 0.000014 * t2) * math.sin(dr * m);
  dl =
      dl +
      (0.019993 - 0.000101 * t) * math.sin(dr * 2 * m) +
      0.000290 * math.sin(dr * 3 * m);
  var l = (l0 + dl) * dr;
  l = l - math.pi * 2 * _int(l / (math.pi * 2));
  return _int(l / math.pi * 6);
}

/// Day of the new moon that starts lunar month 11 of [yy].
int _lunarMonth11(int yy) {
  final off = jdFromDate(31, 12, yy) - 2415021;
  final k = _int(off / 29.530588853);
  var nm = _newMoonDay(k);
  if (_sunLongitude(nm) >= 9) nm = _newMoonDay(k - 1);
  return nm;
}

int _leapMonthOffset(int a11) {
  final k = _int((a11 - 2415021.076998695) / 29.530588853 + 0.5);
  var last = 0;
  var i = 1;
  var arc = _sunLongitude(_newMoonDay(k + i));
  do {
    last = arc;
    i++;
    arc = _sunLongitude(_newMoonDay(k + i));
  } while (arc != last && i < 14);
  return i - 1;
}

/// The lunar date of a Gregorian [date].
LunarDate toLunar(DateTime date) {
  final dd = date.day, mm = date.month, yy = date.year;
  final dayNumber = jdFromDate(dd, mm, yy);
  final k = _int((dayNumber - 2415021.076998695) / 29.530588853);
  var monthStart = _newMoonDay(k + 1);
  if (monthStart > dayNumber) monthStart = _newMoonDay(k);
  var a11 = _lunarMonth11(yy);
  var b11 = a11;
  int lunarYear;
  if (a11 >= monthStart) {
    lunarYear = yy;
    a11 = _lunarMonth11(yy - 1);
  } else {
    lunarYear = yy + 1;
    b11 = _lunarMonth11(yy + 1);
  }
  final lunarDay = dayNumber - monthStart + 1;
  final diff = (monthStart - a11) ~/ 29;
  var leap = false;
  var lunarMonth = diff + 11;
  if (b11 - a11 > 365) {
    final leapMonthDiff = _leapMonthOffset(a11);
    if (diff >= leapMonthDiff) {
      lunarMonth = diff + 10;
      if (diff == leapMonthDiff) leap = true;
    }
  }
  if (lunarMonth > 12) lunarMonth -= 12;
  if (lunarMonth >= 11 && diff < 4) lunarYear -= 1;
  return LunarDate(lunarDay, lunarMonth, lunarYear, leap: leap);
}
