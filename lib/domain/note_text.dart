import 'dart:convert';

/// Plain text of a Note, for search. Notes are Quill Delta JSON; anything
/// that does not parse as Delta is treated as plain text.
String noteToPlainText(String note) {
  final trimmed = note.trimLeft();
  if (!trimmed.startsWith('[')) return note;
  try {
    final ops = jsonDecode(trimmed) as List;
    final buffer = StringBuffer();
    for (final op in ops) {
      final insert = (op as Map)['insert'];
      if (insert is String) buffer.write(insert);
    }
    return buffer.toString().trimRight();
  } on FormatException {
    return note;
  } on TypeError {
    return note;
  }
}
