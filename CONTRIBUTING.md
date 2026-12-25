# Đóng góp cho Tick and Task / Contributing

Cảm ơn bạn đã quan tâm đến việc đóng góp cho **Tick and Task**! Mọi báo lỗi, đề xuất cải tiến và Pull Request đều rất được hoan nghênh.

*Contributions, bug reports, and Pull Requests are welcome!*

---

## 1. Thiết lập môi trường phát triển

- **Flutter**: `3.50.0+` (channel `stable`, Dart `>= 3.13.0`).
- **Windows**: Visual Studio 2022 với workload *Desktop development with C++*.
- **Android**: JDK 21 + Android SDK (`flutter doctor --android-licenses`).

```bash
git clone https://github.com/tugduong57/TickAndTask.git
cd TickAndTask
flutter pub get
flutter test
```

## 2. Sinh mã & Công cụ hỗ trợ

- **Thay đổi bảng SQLite (`lib/data/db/tables.dart`)**:
  ```bash
  dart run build_runner build
  ```
  Nhớ commit kèm file `lib/data/db/database.g.dart` đã sinh (CI sẽ kiểm tra bằng `git diff --exit-code`).
- **Tạo lại layout XML cho Widget Lịch Android**:
  ```bash
  python3 tool/widget/gen_calendar_layout.py
  ```
- **Tạo lại bộ Icon Android & Windows**:
  ```bash
  python3 tool/icon/gen_icons.py
  ```
- **Cập nhật bộ ảnh chụp giao diện (golden screenshots)**:
  ```bash
  flutter test tool/screenshots --update-goldens
  python3 tool/gallery/build_gallery.py
  ```

## 3. Kiểm tra trước khi gửi Pull Request

Chạy bộ kiểm tra cục bộ:

```bash
# Linux / macOS
bash tool/check.sh

# Windows PowerShell
powershell -ExecutionPolicy Bypass -File tool/check.ps1
```

Bộ kiểm tra xác nhận:
1. `flutter pub get` thành công.
2. `lib/data/db/database.g.dart` khớp 100% với `tables.dart`.
3. `flutter analyze` (cả ứng dụng chính và `packages/tick_bubble`) không có cảnh báo hay lỗi (`0 issues`).
4. Toàn bộ `flutter test` đều xanh (bao gồm kiểm thử độ tương phản WCAG 4.5:1, kích thước chạm 48 dp, và cỡ chữ hệ thống ×1.3 / ×1.6).

## 4. Quy tắc mã nguồn & Bảo mật

- Tuân thủ `analysis_options.yaml` (`flutter_lints`, `prefer_single_quotes`, `always_declare_return_types`, `unawaited_futures`) và [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).
- Mọi thao tác ghi dữ liệu phải đi qua `Repository` (`lib/data/repository.dart`) để tự động cập nhật `updatedAt` và cờ `dirty`.
- **Tuyệt đối không commit** `config/oauth.json`, `android/key.properties`, file `.jks`/`.keystore`, `.env`, khóa cá nhân, SHA-1 cá nhân hoặc dữ liệu thật của người dùng.
- Viết commit message rõ ràng theo quy ước Conventional Commits (`feat:`, `fix:`, `docs:`, `test:`, `refactor:`, `chore:`).
