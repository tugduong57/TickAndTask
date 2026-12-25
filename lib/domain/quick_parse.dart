/// Fast Input: "Nộp báo cáo t6 17h #công ty" → title, Deadline, Project.
///
/// Recognised anywhere in the text, case and accents as typed:
/// - Day: `hôm nay`, `hnay`, `mai`, `ngày mai`, `ngày kia`, `mốt`,
///   `t2`…`t7`, `thứ 2`…`thứ 7`, `cn`, `chủ nhật`, `dd/mm`, `dd/mm/yyyy`.
///   A weekday means its next occurrence, today included.
/// - Time: `17h`, `17h30`, `17:30`, `9g`, `9 giờ`. A time alone means today,
///   or tomorrow when that time has already passed.
/// - Project: `#tên`, matched to the start of a Project name; Group:
///   `#project/group`, matched among that Project's Groups.
///
/// Relative days count only in lower case, since a capitalised "Mai" is
/// usually a name. The sheet shows what was recognised and lets the user
/// turn it off.
library;

import '../core/dates.dart';

class QuickParse {
  const QuickParse({
    required this.title,
    this.date,
    this.time,
    this.projectId,
    this.groupId,
    this.matched = const [],
  });

  /// Text with the recognised parts removed.
  final String title;
  final String? date;
  final String? time;
  final String? projectId;
  final String? groupId;

  /// The recognised fragments, as typed, for highlighting.
  final List<String> matched;

  bool get found => date != null || time != null || projectId != null;
}

const _weekdays = {
  't2': 1, 'thứ 2': 1, 'thứ hai': 1, //
  't3': 2, 'thứ 3': 2, 'thứ ba': 2,
  't4': 3, 'thứ 4': 3, 'thứ tư': 3,
  't5': 4, 'thứ 5': 4, 'thứ năm': 4,
  't6': 5, 'thứ 6': 5, 'thứ sáu': 5,
  't7': 6, 'thứ 7': 6, 'thứ bảy': 6,
  'cn': 7, 'chủ nhật': 7,
};

const _relative = {
  'hôm nay': 0,
  'hnay': 0,
  'ngày mai': 1,
  'mai': 1,
  'ngày kia': 2,
  'mốt': 2,
};

String _escape(String s) => RegExp.escape(s);

/// Word boundary that understands Vietnamese letters.
const _b = r'(?<![\p{L}\p{N}])';
const _e = r'(?![\p{L}\p{N}])';

QuickParse parseQuick(
  String input,
  DateTime now, {
  Map<String, String> projects = const {},
  Map<String, ({String projectId, String name})> groups = const {},
}) {
  var text = input;
  final matched = <String>[];
  String? date;
  String? time;
  String? projectId;
  String? groupId;

  String? take(RegExp re, String? Function(RegExpMatch m) read) {
    final m = re.firstMatch(text);
    if (m == null) return null;
    final value = read(m);
    if (value == null) return null;
    matched.add(m.group(0)!.trim());
    text = text.replaceRange(m.start, m.end, ' ');
    return value;
  }

  final today = dateOnly(now);

  // dd/mm or dd/mm/yyyy
  date = take(
    RegExp('$_b(\\d{1,2})/(\\d{1,2})(?:/(\\d{4}))?$_e', unicode: true),
    (m) {
      final d = int.parse(m.group(1)!);
      final mo = int.parse(m.group(2)!);
      if (d < 1 || d > 31 || mo < 1 || mo > 12) return null;
      var year = m.group(3) == null ? today.year : int.parse(m.group(3)!);
      var day = DateTime(year, mo, d);
      if (day.day != d) return null; // 31/02
      // Without a year, a date already past means next year.
      if (m.group(3) == null && day.isBefore(today)) {
        year++;
        day = DateTime(year, mo, d);
      }
      return dateKey(day);
    },
  );

  // Longest phrases first so "ngày mai" wins over "mai".
  if (date == null) {
    final words = _relative.keys.toList()..sort((a, b) => b.length - a.length);
    for (final w in words) {
      // Lower case only: "Mai" with a capital is a name, not tomorrow.
      date = take(
        RegExp('$_b${_escape(w)}$_e', unicode: true),
        (_) => dateKey(addDays(today, _relative[w]!)),
      );
      if (date != null) break;
    }
  }
  if (date == null) {
    final words = _weekdays.keys.toList()..sort((a, b) => b.length - a.length);
    for (final w in words) {
      date = take(
        // "cn" only in lower case: "CN" is usually an abbreviation
        // (công nghệ, chi nhánh), not Sunday.
        RegExp('$_b${_escape(w)}$_e', caseSensitive: w == 'cn', unicode: true),
        (_) {
          final diff = (_weekdays[w]! - today.weekday + 7) % 7;
          return dateKey(addDays(today, diff));
        },
      );
      if (date != null) break;
    }
  }

  // 17h, 17h30, 17:30, 9g, 9 giờ
  time = take(
    RegExp(
      '$_b(\\d{1,2})\\s*(?:h|g|giờ|:)\\s*(\\d{2})?$_e',
      caseSensitive: false,
      unicode: true,
    ),
    (m) {
      final h = int.parse(m.group(1)!);
      final min = m.group(2) == null ? 0 : int.parse(m.group(2)!);
      if (h > 23 || min > 59) return null;
      return timeKey(h, min);
    },
  );

  // #project or #project/group
  if (projects.isNotEmpty) {
    final m = RegExp(
      r'#([\p{L}\p{N}_\- ]+)(?:/([\p{L}\p{N}_\- ]*))?',
      unicode: true,
    ).firstMatch(text);
    if (m != null) {
      final rawProject = m.group(1)!;
      final typed = rawProject.trim().toLowerCase();
      final best = _bestName(typed, projects);
      if (best != null) {
        projectId = best;
        final name = projects[best]!.toLowerCase();
        // Remove "#" plus the matching part only, keep any words after it.
        final len = typed.startsWith(name) ? name.length : typed.length;
        final start = m.start;
        var end = m.start + 1 + rawProject.indexOf(rawProject.trim()) + len;
        final rawGroup = m.group(2);
        if (rawGroup != null) {
          final slash = m.start + 1 + rawProject.length;
          final typedGroup = rawGroup.trim().toLowerCase();
          final inProject = {
            for (final g in groups.entries)
              if (g.value.projectId == best) g.key: g.value.name,
          };
          final g = typedGroup.isEmpty
              ? null
              : _bestName(typedGroup, inProject);
          if (g != null) {
            groupId = g;
            final gName = inProject[g]!.toLowerCase();
            final gLen = typedGroup.startsWith(gName)
                ? gName.length
                : typedGroup.length;
            end = slash + 1 + rawGroup.indexOf(rawGroup.trim()) + gLen;
          } else {
            // "#cty/" or an unknown Group: drop the slash, keep the words.
            end = slash + 1;
          }
        }
        matched.add(text.substring(start, end).trim());
        text = text.replaceRange(start, end, ' ');
      }
    }
  }

  if (time != null && date == null) {
    final (h, m) = parseTimeKey(time);
    final at = DateTime(today.year, today.month, today.day, h, m);
    date = dateKey(at.isAfter(now) ? today : addDays(today, 1));
  }

  final title = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return QuickParse(
    title: title,
    date: date,
    time: time,
    projectId: projectId,
    groupId: groupId,
    matched: matched,
  );
}

/// Longest name that [typed] starts with, or that starts with [typed].
String? _bestName(String typed, Map<String, String> names) {
  String? best;
  var bestLen = 0;
  for (final e in names.entries) {
    final name = e.value.toLowerCase();
    if ((typed.startsWith(name) || name.startsWith(typed)) &&
        name.length > bestLen) {
      best = e.key;
      bestLen = name.length;
    }
  }
  return best;
}

final _bullet = RegExp(r'^\s*(?:[-*•–]|\d+[.)]|\[[ xX]?\])\s+');

/// Pasted text → one Task title per line: blank lines dropped, list
/// markers ("- ", "• ", "1. ", "[ ] ") removed.
List<String> splitPastedLines(String text) => [
  for (final line in text.split(RegExp(r'\r?\n')))
    if (line.replaceFirst(_bullet, '').trim() case final t when t.isNotEmpty) t,
];

/// Text shared from another app, split into a Task title and a link: the
/// first web address becomes the link; the subject, or else the rest of
/// the text, becomes the title.
({String title, String? link}) parseShared(String text, {String? subject}) {
  final match = RegExp(r'https?://\S+').firstMatch(text);
  final link = match?.group(0)?.replaceFirst(RegExp(r'[).,;!?]+$'), '');
  var rest = match == null
      ? text
      : text.replaceRange(match.start, match.end, ' ');
  rest = rest.replaceAll(RegExp(r'\s+'), ' ').trim();
  var title = (subject?.trim().isNotEmpty ?? false) ? subject!.trim() : rest;
  if (title.length > 200) title = '${title.substring(0, 199)}…';
  return (title: title, link: link);
}
