import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/core/text.dart';
import 'package:tick_and_task/domain/quick_parse.dart';
import 'package:tick_and_task/features/common/undo.dart';

void main() {
  test('fold removes Vietnamese diacritics, keeping length', () {
    expect(fold('Báo cáo ĐỊNH kỳ'), 'bao cao dinh ky');
    expect(fold('Nộp thuế GTGT').length, 'Nộp thuế GTGT'.length);
    expect(fold('Gửi hợp đồng'), contains('hop dong'));
  });

  test('"CN" in capitals is an abbreviation, "cn" is Sunday', () {
    final now = DateTime(2026, 11, 12, 9, 41);
    expect(parseQuick('Báo cáo CN', now).date, isNull);
    expect(parseQuick('Đi chợ cn', now).date, '2026-11-15');
    expect(parseQuick('Họp T6', now).date, '2026-11-13');
  });

  test('Undo steps back through several actions', () async {
    final log = <int>[];
    final u = UndoController();
    for (var i = 1; i <= 3; i++) {
      u.push(() async => log.add(i));
    }
    await u.undo();
    await u.undo();
    expect(log, [3, 2]);
    expect(u.canUndo, isTrue);
  });

  test('A Snackbar undoes its own action, not the latest', () async {
    final log = <String>[];
    final u = UndoController();
    Future<void> a() async => log.add('a');
    u.push(a);
    u.push(() async => log.add('b'));
    await u.undoThis(a);
    await u.undoThis(a); // only once
    expect(log, ['a']);
  });

  test('Undo history is bounded', () {
    final u = UndoController();
    for (var i = 0; i < 50; i++) {
      u.push(() async {});
    }
    var n = 0;
    while (u.canUndo) {
      u.undo();
      n++;
    }
    expect(n, UndoController.depth);
  });
}
