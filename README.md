<div align="center">

<img src="tool/icon/app_icon.png" alt="Tick and Task Logo" width="96" height="96">

# Tick and Task

**Ứng dụng quản lý deadline & công việc cá nhân offline-first cho Android và Windows, xây dựng bằng Flutter.**

[![CI](https://github.com/tugduong57/TickAndTask/actions/workflows/ci.yml/badge.svg)](https://github.com/tugduong57/TickAndTask/actions/workflows/ci.yml)
[![Release](https://github.com/tugduong57/TickAndTask/actions/workflows/release.yml/badge.svg)](https://github.com/tugduong57/TickAndTask/releases)
[![Flutter](https://img.shields.io/badge/Flutter-3.50-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Platforms](https://img.shields.io/badge/Platforms-Android%20%7C%20Windows-2E7D32)](#tải-về-và-cài-đặt)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

[English Version (README.en.md)](README.en.md) · [Tải bản cài đặt](https://github.com/tugduong57/TickAndTask/releases) · [Hướng dẫn Build](docs/BUILD.md) · [Đồng bộ Google](docs/GOOGLE_SYNC_SETUP.md)

</div>

---

## Giới thiệu

**Tick and Task** được thiết kế xoay quanh **Lịch deadline** và nhịp làm việc thực tế hằng ngày giữa máy tính **Windows** và điện thoại **Android**:

- **Hoạt động 100% offline ngay sau khi cài**: dữ liệu lưu cục bộ bằng SQLite (`Drift`), không quảng cáo, không theo dõi, không phụ thuộc máy chủ bên thứ ba.
- **Tùy chọn đồng bộ qua chính Google Sheets & Google Drive của bạn**: dữ liệu hoàn toàn thuộc quyền kiểm soát của bạn với quyền tối thiểu `drive.file`.
- **Thiết kế tối ưu riêng cho cả Desktop lẫn Mobile**: giao diện 3 cột kéo chỉnh kèm bộ phím tắt đầy đủ trên Windows; widget màn hình chính native Kotlin và bong bóng chat hẹn giờ trên Android.

---

## Ảnh chụp giao diện

### Desktop (Windows — Bố cục 3 cột & Chat theo Task)

<table>
  <tr>
    <td><img src="docs/screenshots/desktop_01_lich_3_cot.png" alt="Lịch 3 cột trên Desktop" /></td>
    <td><img src="docs/screenshots/desktop_21_chat_messenger_task.png" alt="Chat Messenger theo Task trên Desktop" /></td>
  </tr>
  <tr>
    <td align="center"><sub><b>Lịch 3 cột</b>: Lịch tháng · Danh sách việc trong ngày · Chi tiết Task</sub></td>
    <td align="center"><sub><b>Chat theo Task</b>: Ghi chú kiểu Messenger, tin nhắn hẹn giờ & ghim tin</sub></td>
  </tr>
</table>

### Mobile (Android — Hôm nay, Lịch, Widget màn hình chính & Bong bóng chat)

<table>
  <tr>
    <td><img src="docs/screenshots/mobile_01_hom_nay.png" alt="Tab Hôm nay trên Android" /></td>
    <td><img src="docs/screenshots/mobile_04_lich.png" alt="Tab Lịch với Note ngày trên Android" /></td>
    <td><img src="docs/screenshots/mobile_35_widget_lich_mo_phong.png" alt="Widget Lịch màn hình chính Android" /></td>
    <td><img src="docs/screenshots/mobile_18_bong_bong_chat.png" alt="Bong bóng chat hẹn giờ trên Android" /></td>
  </tr>
  <tr>
    <td align="center"><sub><b>Tab Hôm nay</b></sub></td>
    <td align="center"><sub><b>Lịch & Note ngày</b></sub></td>
    <td align="center"><sub><b>Widget Lịch</b></sub></td>
    <td align="center"><sub><b>Bong bóng chat</b></sub></td>
  </tr>
</table>

> Sau khi clone repo, bạn có thể mở cục bộ `docs/screenshots/index.html` trong trình duyệt để xem đầy đủ 57 ảnh chụp giao diện (Sáng/Tối, Lịch âm, Project/Group, phím tắt...).

---

## Tính năng nổi bật

### Quản lý Deadline & Lịch thông minh
- **5 tab rõ ràng**: **Hôm nay** (tập trung việc trong ngày), **Lịch** (nhìn tổng quan tháng & dải tuần), **Task** (lọc & tìm kiếm toàn bộ, kèm badge quá hạn), **Project** (nhóm việc & thống kê tuần), **Cài đặt**.
- **4 trạng thái rõ ràng**: `Mở`, `Success`, `Failed`, `Pass`; tự động đánh dấu việc quá hạn, yêu cầu thao tác chủ động khi dời hạn và lưu toàn bộ **Lịch sử đổi Deadline**.
- **Project & Group theo màu**: chia mỗi Project thành nhiều Group có thứ tự và màu riêng.
- **Note ngày**: ghi chú cho cả ngày (độc lập với Task), hiển thị bằng vòng khoanh màu trực tiếp trên Lịch và chấm màu trên Widget Lịch.
- **Lịch âm Việt Nam**: tùy chọn bật/tắt ngày âm dưới ô ngày (nổi bật mùng 1, rằm 15 và tháng nhuận).
- **Nhập nhanh tiếng Việt**: gõ tự nhiên như `Nộp báo cáo t6 17h30 #công ty/báo cáo` hoặc `Họp nhóm mai 9h` — tự nhận ngày, giờ, Project và Group.
- **Tìm kiếm tiếng Việt không dấu**: tìm tức thì trên tiêu đề Task, ghi chú rich-text, hyperlink và tin nhắn trong Task (`Ctrl+K` trên Desktop).

### Chi tiết Task phong phú & Chat kiểu Messenger
- **Ghi chú Rich-text** (`flutter_quill`), nhiều **Hyperlink** (tự động lấy tiêu đề trang, kéo thả `⋮⋮` đổi thứ tự) và nhiều **Ảnh đính kèm** (camera/thư viện, dán `Ctrl+V`, kéo thả, nén cục bộ và lưu về thư viện).
- **Chat theo từng Task**: chuyển nhanh giữa `[Thông tin | Chat]` để ghi chú luồng công việc, ghim tin quan trọng, **hẹn tin nhắn** theo mốc deadline hoặc giờ cố định, và tách một tin nhắn thành Task mới.
- **Hoàn tác thông minh (Grouped Undo)**: gộp thao tác hoàn thành/xóa liên tiếp và hỗ trợ `Ctrl+Z` tới 20 bước.

### Tối ưu sâu cho Android
- **2 Widget màn hình chính (Native Kotlin)**:
  - **Widget Lịch**: vòng tròn chia ngăn theo trạng thái Task, chấm Note ngày, danh sách cuộn được, tick hoàn thành trực tiếp và cửa sổ nổi **+** thêm Task / sửa Note ngày mà không cần mở app.
  - **Widget Hôm nay**: xem và tick nhanh việc trong ngày, đồng bộ bền bỉ qua `WorkManager`.
- **Bong bóng chat (`packages/tick_bubble`)**: hỗ trợ Android 11+ Bubbles và cơ chế bong bóng nổi riêng trên các máy Android hạn chế bong bóng hệ thống; có thể bật bong bóng trực tiếp từ màn hình chi tiết Task.
- **Nhắc nhở & Bản tin sáng**: thông báo chính xác trước hạn 1 ngày, đúng giờ deadline, tin nhắn hẹn giờ và bản tin sáng hằng ngày (hỗ trợ nút **Success** ngay trên thông báo).
- **Chia sẻ nhanh vào app**: chọn *Chia sẻ (Share)* đường link hoặc văn bản từ Chrome/ứng dụng khác để tạo Task điền sẵn.

### Tối ưu sâu cho Desktop (Windows)
- **Bố cục 1 / 2 / 3 cột thích ứng**: kéo thả chia tỉ lệ các cột (`ResizablePanes`) và tự nhớ kích thước/vị trí cửa sổ qua mỗi lần mở.
- **Bộ phím tắt đầy đủ**: `Ctrl+K` (bảng lệnh & tìm kiếm), `N` (thêm Task), `T` (về hôm nay), phím mũi tên (đổi ngày), `Space` (hoàn thành), `F2` (đổi tên nhanh), `Ctrl+click` (chọn nhiều Task & kéo thả vào ngày trên lịch), `Del` (xóa), `Ctrl+Z` (hoàn tác), `?` (xem phím tắt).
- **Dán nhiều dòng thành nhiều Task**: dán danh sách công việc nhiều dòng để tạo hàng loạt trong một lần.

### Dữ liệu, Trợ năng & Đồng bộ
- **Sao lưu & Khôi phục JSON (Windows/Desktop)**: xuất/nhập toàn bộ dữ liệu bất cứ lúc nào trong **Cài đặt → Dữ liệu** (tự gộp theo mốc `updatedAt`, an toàn khi phục hồi).
- **Đồng bộ Google Sheets & Drive (tùy chọn)**: đồng bộ 2 chiều tiết kiệm quota (revision + delta), hỗ trợ đồng bộ nền, tách riêng CSDL theo từng tài khoản và có **Nhật ký đồng bộ** 40 lượt gần nhất.
- **Trợ năng & Giao diện**: chế độ Sáng / Tối / Theo hệ thống, 4 cỡ giao diện, độ tương phản đạt chuẩn WCAG AA 4.5:1 và kiểm thử ở cỡ chữ hệ thống lớn (×1.3, ×1.6).

---

## Tải về và cài đặt

Truy cập trang **[GitHub Releases](https://github.com/tugduong57/TickAndTask/releases)** để tải bản build tự động mới nhất:

| Nền tảng | File tải về | Cách dùng |
|---|---|---|
| **Android** (64-bit, đa số máy từ 2017+) | `TickAndTask-*-android-arm64-v8a.apk` | Tải về điện thoại và mở để cài đặt |
| **Android** (32-bit cũ) | `TickAndTask-*-android-armeabi-v7a.apk` | Tải về điện thoại và mở để cài đặt |
| **Windows** (64-bit) | `TickAndTask-*-windows-x64.zip` | Giải nén toàn bộ vào một thư mục và chạy `tick_and_task.exe` *(giữ nguyên các file `.dll` và thư mục `data` bên cạnh)* |
| **Kiểm tra toàn vẹn** | `SHA256SUMS.txt` | Đối chiếu mã băm SHA-256 của file tải về |

> [!NOTE]
> - Các bản phát hành công khai được build ở chế độ **offline-ready** (không nhúng thông tin OAuth cá nhân vào binary công khai để đảm bảo bảo mật). Trên Android, nút *Đăng nhập Google* sẽ cần bạn tự build kèm Google Cloud Android OAuth client & SHA-1 của riêng mình (xem [docs/GOOGLE_SYNC_SETUP.md](docs/GOOGLE_SYNC_SETUP.md)).
> - Nếu bản APK trên GitHub Releases được ký bằng khóa debug tạm thời (chưa cấu hình secret `ANDROID_KEYSTORE_BASE64`), mỗi lần build mới sẽ có chữ ký khác nhau — để cài đè cập nhật lâu dài trên Android không mất dữ liệu, hãy tự build với keystore cố định theo [docs/BUILD.md](docs/BUILD.md).

---

## Bắt đầu nhanh cho lập trình viên

### Yêu cầu
- **Flutter `3.50.0+`** (Dart `>= 3.13.0`, channel `stable`)
- **Windows**: Visual Studio 2022 với workload *Desktop development with C++*
- **Android**: JDK 17 + Android SDK (`flutter doctor --android-licenses`)

### Chạy cục bộ (Offline)

```bash
git clone https://github.com/tugduong57/TickAndTask.git
cd TickAndTask
flutter pub get
flutter test
flutter run -d windows   # hoặc -d android
```

### Chạy kèm Đồng bộ Google Sheets & Drive (Tùy chọn)

Sao chép `config/oauth.example.json` thành `config/oauth.json`, điền OAuth Client ID của riêng bạn theo hướng dẫn tại [docs/GOOGLE_SYNC_SETUP.md](docs/GOOGLE_SYNC_SETUP.md), sau đó chạy:

```bash
flutter run -d windows --dart-define-from-file=config/oauth.json
```

### Build nhanh trên Windows

Bấm đúp **`build.bat`** ở thư mục gốc để build nhanh APK Android (`arm64-v8a`) và/hoặc thư mục EXE Windows (xuất ra thư mục `ban-build/`). Xem chi tiết lệnh build, ký release keystore và GitHub Actions tại [docs/BUILD.md](docs/BUILD.md).

### Kiểm tra chất lượng mã nguồn

```bash
# Linux / macOS
bash tool/check.sh

# Windows PowerShell
powershell -ExecutionPolicy Bypass -File tool/check.ps1
```

---

## Cấu trúc mã nguồn

| Thư mục | Vai trò |
|---|---|
| `lib/app/` | `MaterialApp`, bảng màu/theme, `LayoutSpec`, khung thích ứng 1/2/3 cột, `ResizablePanes` |
| `lib/core/` | Xử lý ngày giờ, định dạng, lịch âm Việt Nam (`lunar.dart`), chuẩn hóa tìm kiếm không dấu |
| `lib/data/` | SQLite/Drift schema (`tables.dart`, `database.dart`), `Repository`, sao lưu JSON (Desktop), cài đặt, đa tài khoản |
| `lib/domain/` | Quy tắc nghiệp vụ Task, phân tích nhập nhanh tiếng Việt (`quick_parse.dart`), tin nhắn, thống kê tuần |
| `lib/features/` | Giao diện từng màn hình: `today`, `calendar`, `day`, `tasks`, `detail` (thông tin + chat), `projects`, `bubble`, `settings`, `help` |
| `lib/reminders/` | Lập lịch nhắc nhở, bản tin sáng và tin nhắn hẹn giờ (Android) |
| `lib/background/` | Đồng bộ nền (`WorkManager`), xử lý nút trên thông báo và hàng đợi tick từ widget |
| `lib/sync/` | Engine đồng bộ 2 chiều Google Sheets (revision + delta) & Google Drive (`drive.file`), Nhật ký đồng bộ |
| `lib/widget/` & `android/` | Dữ liệu & mã native Kotlin cho 2 widget màn hình chính (**Lịch** & **Hôm nay**) cùng popup `QuickAddActivity` / `DayTasksActivity` |
| `packages/tick_bubble/` | Plugin Android (Java): bong bóng chat Android 11+ & floating overlay dự phòng, nhận Android Share Intent |
| `tool/` | Script kiểm tra (`check.sh`/`check.ps1`), sinh icon (`tool/icon/gen_icons.py`), sinh layout widget (`tool/widget/gen_calendar_layout.py`), bộ chụp screenshot & gallery |

---

## Ghi nhận & Giấy phép

- Thuật toán tính **Lịch âm Việt Nam** (`lib/core/lunar.dart`) dựa trên công trình của tác giả **Hồ Ngọc Đức**.
- Dự án được phát hành theo giấy phép **[MIT License](LICENSE)**.
- Xem thêm: [CONTRIBUTING.md](CONTRIBUTING.md) · [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md) · [SECURITY.md](SECURITY.md) · [CHANGELOG.md](CHANGELOG.md).
