# Changelog

Mọi thay đổi đáng chú ý của **Tick and Task** được ghi nhận tại đây theo chuẩn [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## [1.0.0] - 2026-12-25

### Phát hành mã nguồn mở công khai đầu tiên
- **Quản lý Deadline & Lịch thông minh (Android & Windows)**:
  - 5 tab: **Hôm nay**, **Lịch**, **Task**, **Project**, **Cài đặt**.
  - 4 trạng thái Task (`Mở`, `Success`, `Failed`, `Pass`), tự động tính quá hạn, lưu toàn bộ lịch sử dời deadline (`DeadlineHistory`).
  - **Nhập nhanh tiếng Việt** (`hôm nay`, `mai`, `t2`–`t7`, `cn`, `dd/mm`, `17h30`, `#project`, `#project/group`), dán nhiều dòng trên Desktop, nhận nội dung chia sẻ (`Share`) từ app khác trên Android.
  - **Tìm kiếm tiếng Việt không dấu** trên tiêu đề, ghi chú rich-text, hyperlink và tin nhắn Task.
  - **Note ngày** độc lập với Task, khoanh tròn màu trực tiếp trên Lịch và chấm màu trên Widget Lịch.
  - **Lịch âm Việt Nam** (thuật toán Hồ Ngọc Đức, nổi bật mùng 1, rằm và tháng nhuận).
  - **Project & Group theo màu** + thẻ thống kê tiến độ tuần.
- **Chi tiết Task phong phú & Chat Messenger theo Task**:
  - Ghi chú định dạng phong phú (`flutter_quill`), đính kèm nhiều hyperlink (tự lấy tiêu đề trang, kéo đổi thứ tự) và ảnh (camera/thư viện/dán `Ctrl+V`/kéo thả).
  - Khung **Chat theo Task** kiểu Messenger: ghi chú chat, tin nhắn hẹn giờ theo deadline hoặc mốc cố định, ghim tin, tách thành Task mới.
  - **Bong bóng chat Android (`packages/tick_bubble`)**: hỗ trợ Android 11+ native Bubbles và overlay nổi riêng cho các thiết bị hạn chế bong bóng hệ thống.
- **2 Widget màn hình chính Android (Native Kotlin)**:
  - Widget **Lịch** (vòng tròn chia ngăn theo trạng thái Task, chấm Note ngày, danh sách cuộn được, tick nhanh và popup thêm Task/Note không cần mở app).
  - Widget **Hôm nay** (tick hoàn thành trực tiếp, đồng bộ nền bền bỉ qua WorkManager).
- **Offline-First, Sao lưu JSON (Desktop) & Đồng bộ Google Sheets/Drive tùy chọn**:
  - Lưu cục bộ bằng SQLite (`Drift`), hỗ trợ sao lưu & khôi phục JSON gộp theo thời gian trên Windows/Desktop.
  - Đồng bộ 2 chiều theo revision + delta qua Google Sheets & Google Drive (quyền tối thiểu `drive.file`) kèm Nhật ký đồng bộ 40 lượt gần nhất.
- **Trải nghiệm Desktop Windows & Trợ năng**:
  - Bố cục thích ứng 1 / 2 / 3 cột kéo chỉnh tỉ lệ, nhớ vị trí cửa sổ, bộ phím tắt đầy đủ (`Ctrl+K`, `N`, `T`, `F2`, `Space`, `Del`, `Ctrl+Z`, `?`).
  - Hỗ trợ Light/Dark/System theme, 4 cỡ giao diện, độ tương phản đạt chuẩn WCAG AA 4.5:1 và cỡ chữ hệ thống lớn.
- **CI/CD & Open-Source**:
  - Icon gốc độc quyền cho Android & Windows.
  - GitHub Actions CI tự động kiểm tra `build_runner`, `flutter analyze`, `flutter test` và Auto-Release APK (`arm64-v8a` / `armeabi-v7a`) + Windows `x64` ZIP kèm `SHA256SUMS.txt`.

[Unreleased]: https://github.com/tugduong57/TickAndTask/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/tugduong57/TickAndTask/releases/tag/v1.0.0
