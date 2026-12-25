import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/core/lunar.dart';

void main() {
  test('Tết Nguyên Đán falls on mùng 1 tháng Giêng', () {
    // Known Tết dates.
    expect(toLunar(DateTime(2024, 2, 10)), const LunarDate(1, 1, 2024));
    expect(toLunar(DateTime(2025, 1, 29)), const LunarDate(1, 1, 2025));
    expect(toLunar(DateTime(2026, 2, 17)), const LunarDate(1, 1, 2026));
    expect(toLunar(DateTime(2027, 2, 6)), const LunarDate(1, 1, 2027));
  });

  test('Days before Tết belong to the previous lunar year', () {
    expect(toLunar(DateTime(2026, 2, 16)), const LunarDate(29, 12, 2025));
  });

  test('Rằm tháng Tám (Trung thu) and a leap month', () {
    expect(toLunar(DateTime(2025, 10, 6)), const LunarDate(15, 8, 2025));
    // 2025 has a leap 6th month starting 2025-07-25.
    expect(
      toLunar(DateTime(2025, 7, 25)),
      const LunarDate(1, 6, 2025, leap: true),
    );
    expect(toLunar(DateTime(2025, 6, 25)), const LunarDate(1, 6, 2025));
  });

  test('Cell label shows the month on mùng 1', () {
    expect(const LunarDate(1, 8, 2025).cellLabel, '1/8');
    expect(const LunarDate(1, 6, 2025, leap: true).cellLabel, '1/6n');
    expect(const LunarDate(15, 8, 2025).cellLabel, '15');
    expect(const LunarDate(15, 8, 2025).isNotable, isTrue);
    expect(const LunarDate(14, 8, 2025).isNotable, isFalse);
  });
}
