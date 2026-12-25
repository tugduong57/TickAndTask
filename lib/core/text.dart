/// Vietnamese-aware text helpers.
library;

const _from =
    'àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ';
const _to =
    'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';

final _map = {for (var i = 0; i < _from.length; i++) _from[i]: _to[i]};

/// Lower case without diacritics: "Báo cáo ĐỊNH kỳ" → "bao cao dinh ky".
/// One character in, one character out, so match positions found in the
/// folded text are valid in the original.
String fold(String s) {
  final lower = s.toLowerCase();
  final out = StringBuffer();
  for (var i = 0; i < lower.length; i++) {
    final c = lower[i];
    out.write(_map[c] ?? c);
  }
  return out.toString();
}
