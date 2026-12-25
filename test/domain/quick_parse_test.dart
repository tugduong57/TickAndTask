import 'package:flutter_test/flutter_test.dart';
import 'package:tick_and_task/domain/quick_parse.dart';

void main() {
  // Thứ Năm 12/11/2026, 09:41.
  final now = DateTime(2026, 11, 12, 9, 41);
  const projects = {'p1': 'Công ty', 'p2': 'Cá nhân', 'p3': 'App mobile'};

  QuickParse p(String s) => parseQuick(s, now, projects: projects);

  test('Weekday and time', () {
    final r = p('Nộp báo cáo t6 17h');
    expect(r.title, 'Nộp báo cáo');
    expect(r.date, '2026-11-13');
    expect(r.time, '17:00');
  });

  test('Same weekday means today', () {
    expect(p('Họp t5').date, '2026-11-12');
    expect(p('Họp thứ 4').date, '2026-11-18');
    expect(p('Đi chợ chủ nhật').date, '2026-11-15');
  });

  test('Relative days, longest phrase first', () {
    expect(p('Gọi điện ngày mai').date, '2026-11-13');
    expect(p('Gọi điện mai').date, '2026-11-13');
    expect(p('Gọi điện ngày kia').date, '2026-11-14');
    expect(p('Gọi điện hôm nay').title, 'Gọi điện');
  });

  test('Dates with and without year', () {
    expect(p('Nộp thuế 20/11').date, '2026-11-20');
    expect(p('Gia hạn 05/01').date, '2027-01-05');
    expect(p('Gia hạn 05/01/2028').date, '2028-01-05');
    expect(p('Sai 31/02').date, isNull);
  });

  test('Times', () {
    expect(p('Họp 9h30 t2').time, '09:30');
    expect(p('Họp 14:15 mai').time, '14:15');
    expect(p('Gọi 8 giờ t3').time, '08:00');
    expect(p('Không phải giờ 25h').time, isNull);
  });

  test('A time alone is today, or tomorrow once passed', () {
    expect(p('Uống thuốc 21h').date, '2026-11-12');
    expect(p('Uống thuốc 8h').date, '2026-11-13');
  });

  test('Project by # prefix', () {
    final r = p('Viết đề xuất #công t6');
    expect(r.projectId, 'p1');
    expect(r.title, 'Viết đề xuất');
    expect(p('Đọc tài liệu #app mobile').projectId, 'p3');
    expect(p('Không có #xyz').projectId, isNull);
  });

  test('Group by #project/group', () {
    const groups = {
      'g1': (projectId: 'p1', name: 'Báo cáo'),
      'g2': (projectId: 'p1', name: 'Họp'),
      'g3': (projectId: 'p2', name: 'Báo cáo'),
    };
    QuickParse g(String s) =>
        parseQuick(s, now, projects: projects, groups: groups);

    final r = g('Nộp báo cáo t6 #công ty/báo cáo');
    expect(r.projectId, 'p1');
    expect(r.groupId, 'g1');
    expect(r.title, 'Nộp báo cáo');
    expect(r.date, '2026-11-13');

    // Start of the name is enough, and the Group is looked up in the
    // Project only.
    expect(g('Chuẩn bị #công/họp').groupId, 'g2');
    expect(g('Viết #cá nhân/báo').groupId, 'g3');
    // Words after the Group stay in the title.
    final w = g('#công ty/họp tổng kết');
    expect(w.groupId, 'g2');
    expect(w.title, 'tổng kết');
    // Unknown or empty Group: the Project still counts.
    final u = g('Gọi điện #công ty/xyz');
    expect(u.projectId, 'p1');
    expect(u.groupId, isNull);
    expect(u.title, 'Gọi điện xyz');
    expect(g('Gọi điện #công ty/').title, 'Gọi điện');
    // A Group of another Project does not match.
    expect(g('A #app mobile/họp').groupId, isNull);
    // Without a slash there is no Group.
    expect(g('A #công ty').groupId, isNull);
  });

  test('Plain text is left alone', () {
    final r = p('Mua quà sinh nhật');
    expect(r.found, isFalse);
    expect(r.title, 'Mua quà sinh nhật');
    // Capitalised "Mai" is a name.
    expect(p('Gửi email cho Mai Anh').date, isNull);
    // Inside a word is not a day either.
    expect(p('Mua maitake').date, isNull);
  });
}
