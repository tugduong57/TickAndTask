# Chính sách Bảo mật (Security Policy)

## Báo cáo lỗ hổng bảo mật / Reporting a Vulnerability

Nếu bạn phát hiện lỗ hổng bảo mật trong **Tick and Task**, vui lòng **không** mở Issue công khai. Thay vào đó, hãy sử dụng tính năng **Report a vulnerability** (GitHub Private Vulnerability Reporting) tại tab **Security** của repository này.

*If you discover a security vulnerability in **Tick and Task**, please do **not** open a public issue. Use GitHub Private Vulnerability Reporting under the **Security** tab instead.*

Vui lòng cung cấp / Please include:
- Mô tả chi tiết lỗ hổng và mức độ ảnh hưởng (*Description and impact*).
- Các bước tái hiện tối thiểu (*Minimal reproduction steps*).
- Phiên bản ứng dụng và hệ điều hành (*App version & OS — Android / Windows*).

---

## Kiến trúc Quyền riêng tư & Dữ liệu / Privacy & Data Architecture

1. **Offline-first, không có máy chủ trung gian**:
   - Toàn bộ dữ liệu (Task, Project, Group, Note ngày, Tin nhắn, Lịch sử đổi hạn) được lưu cục bộ trong SQLite trên thiết bị của bạn.
   - Ứng dụng không gửi dữ liệu phân tích (analytics/telemetry) và không kết nối tới máy chủ của tác giả.
2. **Quyền truy cập Google tối thiểu (`drive.file`) & Lưu trữ Token**:
   - Khi bạn tự cấu hình đồng bộ Google Sheets & Drive, ứng dụng chỉ yêu cầu scope `https://www.googleapis.com/auth/drive.file` — nghĩa là ứng dụng **chỉ** truy cập bảng tính và thư mục ảnh do chính nó tạo ra, không thể đọc hay liệt kê các file khác trong Google Drive của bạn.
   - **Trên Windows**: thông tin xác thực OAuth được lưu bằng `flutter_secure_storage` (Windows Credential Manager).
   - **Trên Android**: việc ủy quyền OAuth do **Google Play Services (`AuthorizationClient`)** quản lý; ứng dụng lưu thêm bộ đệm access token ngắn hạn (50 phút) trong `SharedPreferences` riêng tư của ứng dụng để tác vụ đồng bộ nền (`WorkManager` headless isolate) có thể đồng bộ khi app không mở.
3. **Không đóng gói secret vào bản phát hành công khai**:
   - File `config/oauth.json`, `android/key.properties` và các keystore ký APK đều nằm trong `.gitignore` và không bao giờ được commit.
   - Các bản build tự động công khai mặc định chạy ở chế độ **offline-ready** (không nhúng OAuth client credentials). Nếu bạn tự fork để bật đồng bộ Google cá nhân, hãy giữ fork ở chế độ **Private** trước khi nạp secret `OAUTH_JSON` vào GitHub Actions.
