import '../core/dates.dart';
import 'db/database.dart';
import 'repository.dart';

/// Sample data matching the mockups, placed around [today]. Used by the
/// screenshot report and by "Tạo dữ liệu mẫu" in debug builds.
///
/// Returns the id of "Nộp báo cáo tuần", the Task shown in Chi tiết Task.
Future<String> seedDemoData(
  Repository repo,
  DateTime today, {
  List<(String path, int width, int height)> images = const [],
}) async {
  final company = await repo.createProject('Công ty', 0xFF1E66D0);
  final personal = await repo.createProject('Cá nhân', 0xFF2E9E5B);
  final app = await repo.createProject('App mobile', 0xFF8A4FD8);
  final meetings = await repo.createGroup(company, 'Họp', 0xFFD9571C);
  final money = await repo.createGroup(company, 'Tài chính', 0xFF0F9AA8);

  String day(int offset) => dateKey(addDays(today, offset));

  Future<String> add(
    String title,
    int? offset, {
    String? project,
    String? group,
    String? time,
    TaskStatus? status,
  }) async {
    final id = await repo.createTask(
      title: title,
      deadlineDate: offset == null ? null : day(offset),
      deadlineTime: time,
      projectId: project,
      groupId: group,
    );
    if (status != null) await repo.setStatus([id], status);
    return id;
  }

  // Overdue.
  await add('Gửi thư mời hội thảo', -6, project: company);
  await add('Gia hạn domain', -2, project: personal);

  // Today.
  final report = await add('Nộp báo cáo tuần', -1, project: company);
  await repo.changeDeadline([report], day(0), '17:00');
  await repo.addLink(
    report,
    'https://drive.google.com/report-t11',
    title: 'Báo cáo T11',
  );
  await repo.addLink(
    report,
    'https://docs.google.com/template',
    title: 'Mẫu báo cáo',
  );
  const note =
      '[{"insert":"Gửi trước 17h, kèm số liệu tuần 45.\\nNhớ CC chị Lan.\\n"}]';
  await repo.setNote(
    report,
    note,
    'Gửi trước 17h, kèm số liệu tuần 45.\nNhớ CC chị Lan.',
  );
  for (final (path, w, h) in images) {
    await repo.addImage(
      report,
      id: path.split('/').last.split('.').first,
      localPath: path,
      width: w,
      height: h,
    );
  }
  final contract = await add('Gửi hợp đồng cho khách', 0, project: company);
  await repo.addLink(contract, 'https://docs.google.com/contract');
  await add(
    'Họp kick-off dự án',
    0,
    project: company,
    group: meetings,
    time: '09:00',
    status: TaskStatus.success,
  );

  // Rest of the month, as on the Desktop mockup.
  await add(
    'Đặt vé công tác',
    -9,
    project: company,
    status: TaskStatus.success,
  );
  await add('Gửi biên bản', -7, project: company, status: TaskStatus.success);
  await add(
    'Đối soát thanh toán',
    -7,
    project: personal,
    status: TaskStatus.pass,
  );
  await add('Họp nhóm', -3, project: app, status: TaskStatus.success);
  await add('Review thiết kế', 1, project: app);
  await add('Hóa đơn điện', 4, project: personal);
  await add('Viết đề xuất', 6, project: company);
  await add('Gọi nhà cung cấp', 6, project: company, time: '10:30');
  await add('Demo khách hàng', 8, project: app, time: '14:00');
  await add('Nộp thuế GTGT', 13, project: company, group: money);
  await add('Chốt ngân sách', 18, project: company, group: money);
  await add('Báo cáo tháng', 18, project: company);
  await add(
    'Họp tổng kết',
    18,
    project: company,
    group: meetings,
    time: '16:00',
  );
  await add('Sao lưu ảnh', 18, project: personal);

  // Messages to self around the report's Deadline, plus Messenger self-chat notes.
  final day0 = dateOnly(today);
  await repo.addChatMessage(
    report,
    'Đã lấy bảng doanh thu Q4 từ phòng kế toán',
    pinned: true,
    at: DateTime(day0.year, day0.month, day0.day, 9, 15),
  );
  await repo.addChatMessage(
    report,
    'Nhớ kiểm tra lại cột tỷ lệ chuyển đổi trước khi xuất PDF',
    at: DateTime(day0.year, day0.month, day0.day, 9, 30),
  );
  await repo.addMessage(
    report,
    body: 'Xuất số liệu tuần 45 từ hệ thống trước',
    mode: MessageMode.deadline,
    offsetMinutes: -180,
  );
  await repo.addMessage(
    report,
    body: 'Gửi xong thì báo chị Lan',
    mode: MessageMode.deadline,
    offsetMinutes: 30,
  );

  // A Task that keeps slipping, for the weekly review.
  final proposal = await add('Cập nhật hồ sơ năng lực', 0, project: company);
  for (final d in [1, 3, 5]) {
    await repo.changeDeadline([proposal], day(d), null);
  }

  // Notes ngày: days circled on the calendar, not Tasks.
  await repo.setDayNote(day(4), 'Sinh nhật mẹ, mua hoa', 0xFFD23F7A);
  await repo.setDayNote(day(10), 'Nghỉ phép, đi Đà Lạt', 0xFF0F9AA8);

  // Không hạn.
  await add('Đọc tài liệu Flutter', null, project: app);
  await add('Tìm chỗ sửa máy lọc nước', null);
  return report;
}
