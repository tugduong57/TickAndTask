# Hướng dẫn Build, Ký ứng dụng & Tự động phát hành

Tài liệu này hướng dẫn cách build **Tick and Task** trên máy cá nhân (Android & Windows) cũng như cách vận hành pipeline tự động trên GitHub Actions.

---

## 1. Yêu cầu môi trường

- **Flutter**: `3.50.0+` (channel `stable`, Dart `>= 3.13.0`).
- **Build Android**: JDK 21 + Android SDK (đã chạy `flutter doctor --android-licenses`).
- **Build Windows**: Visual Studio 2022 với workload **"Desktop development with C++"**.

Kiểm tra nhanh môi trường:

```bash
flutter doctor
flutter pub get
```

---

## 2. Build nhanh trên Windows bằng `build.bat`

Bấm đúp **`build.bat`** ở thư mục gốc repository rồi chọn:

1. **Build APK (Android, `arm64-v8a`)** → `ban-build\TickAndTask.apk`
2. **Build EXE (Windows)** → `ban-build\TickAndTask-Windows\tick_and_task.exe`
3. **Build cả 2**

- Nếu bạn đã tạo `config\oauth.json` (xem [docs/GOOGLE_SYNC_SETUP.md](GOOGLE_SYNC_SETUP.md)), `build.bat` sẽ tự động truyền `--dart-define-from-file=config/oauth.json`.
- Nếu chưa có `config\oauth.json`, ứng dụng vẫn build và chạy **đầy đủ 100% tính năng offline** (hỗ trợ sao lưu/khôi phục JSON trên Windows/Desktop).
- Với bản Windows, **giữ nguyên các file `.dll` và thư mục `data`** nằm cùng thư mục với `tick_and_task.exe`.

---

## 3. Build thủ công bằng dòng lệnh

### Android (APK / AAB)

Bản **offline-ready** (không cần OAuth):

```bash
flutter build apk --release --split-per-abi
```

Bản **có đồng bộ Google Sheets & Drive**:

```bash
flutter build apk --release --split-per-abi --dart-define-from-file=config/oauth.json
```

File đầu ra nằm trong `build/app/outputs/flutter-apk/`:
- `app-arm64-v8a-release.apk`: đa số thiết bị Android hiện đại (từ ~2017 trở lại đây, dung lượng gọn nhất).
- `app-armeabi-v7a-release.apk`: thiết bị Android 32-bit cũ.

Để đóng gói Android App Bundle (`.aab`):

```bash
flutter build appbundle --release
```

### Windows

```bash
flutter build windows --release
# Hoặc kèm Google Sync:
flutter build windows --release --dart-define-from-file=config/oauth.json
```

File đầu ra nằm trong `build/windows/x64/runner/Release/`.

---

## 4. Ký bản Release Android bằng Keystore riêng

Mặc định, nếu chưa có `android/key.properties`, Gradle sẽ ký bằng debug keystore của máy build. Trên máy chạy CI (ephemeral runner), mỗi lượt chạy tạo một debug keystore tạm mới nên sẽ không thể cài đè giữa các bản build trừ khi dùng keystore cố định. Để cài đè cập nhật lâu dài hoặc bật Google Sign-In Android, hãy tạo keystore riêng:

1. Tạo keystore (lưu giữ an toàn, **tuyệt đối không commit**):
   ```bash
   keytool -genkey -v -keystore ~/tick_and_task_release.jks \
     -keyalg RSA -keysize 2048 -validity 10000 -alias tickandtask
   ```
2. Sao chép mẫu `android/key.properties.example` thành `android/key.properties` (đã nằm trong `.gitignore`) và điền thông tin:
   ```properties
   storeFile=/duong/dan/toi/tick_and_task_release.jks
   storePassword=YOUR_STORE_PASSWORD
   keyAlias=tickandtask
   keyPassword=YOUR_KEY_PASSWORD
   ```
3. Lấy mã SHA-1 của keystore để khai báo trong Google Cloud Console (nếu bật đồng bộ Google):
   ```bash
   keytool -list -v -keystore ~/tick_and_task_release.jks -alias tickandtask
   ```

---

## 5. Tự động build & phát hành trên GitHub Actions

Repository có sẵn 2 workflow trong `.github/workflows/`:

### A. `.github/workflows/ci.yml` — Kiểm tra tự động (CI)
Chạy trên mọi `push` vào `main`, mọi Pull Request, và khi bấm tay (`workflow_dispatch`):
- Kiểm tra `dart run build_runner build` đồng bộ với `lib/data/db/database.g.dart`
- Chạy `flutter analyze` (cho cả app và `packages/tick_bubble`) cùng toàn bộ `flutter test`
- Trên Pull Request: biên dịch kiểm tra cả Android (`apk --debug`) và Windows (`windows --release`)

### B. `.github/workflows/release.yml` — Auto-Build APK & Windows ZIP
- **Push code vào `main`**: tự động build `TickAndTask-<sha>-android-arm64-v8a.apk`, `TickAndTask-<sha>-android-armeabi-v7a.apk`, `TickAndTask-<sha>-windows-x64.zip`, sinh `SHA256SUMS.txt` và cập nhật tại chỗ bản **Pre-release `latest`** trên trang [GitHub Releases](https://github.com/tugduong57/TickAndTask/releases).
- **Push tag `v*.*.*`** (ví dụ `git tag -a v1.0.0 -m "v1.0.0" && git push origin v1.0.0`): tạo **Release chính thức** kèm cả file `.aab` (tự động gắn `--prerelease` nếu tag có dấu `-` như `v1.0.0-beta.1`).
- **Không cần thiết lập secret bắt buộc**: nếu chưa có secret, workflow tự động build bản **offline-ready sạch** mà không báo lỗi.

### Cấu hình Secret tùy chọn

> [!WARNING]
> **Cảnh báo bảo mật trên repository Public**: Bất kỳ ai tải file APK/EXE từ trang Releases công khai đều có thể trích xuất giá trị `--dart-define` (bao gồm `GOOGLE_DESKTOP_CLIENT_SECRET`) từ binary. **Không** nạp `OAUTH_JSON` cá nhân vào workflow phát hành công khai trừ khi bạn chủ đích vận hành ứng dụng OAuth công khai đã kiểm duyệt.
>
> Ngược lại, **keystore ký phát hành công khai** (`ANDROID_KEYSTORE_*`) có thể lưu an toàn trong GitHub Actions Secrets của repo public để mọi bản APK phát hành có chung chữ ký ổn định, giúp người dùng cài đè cập nhật không mất dữ liệu.

Thêm các secrets trong **Settings → Secrets and variables → Actions**:

| Secret | Ý nghĩa |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | File keystore release mã hóa Base64 (tùy chọn; khuyến nghị cho bản phát hành công khai ổn định) |
| `ANDROID_KEYSTORE_PASSWORD` | Mật khẩu keystore *(bắt buộc nếu đặt `ANDROID_KEYSTORE_BASE64`)* |
| `ANDROID_KEY_ALIAS` | Alias của key trong keystore *(bắt buộc nếu đặt `ANDROID_KEYSTORE_BASE64`)* |
| `ANDROID_KEY_PASSWORD` | Mật khẩu key *(bắt buộc nếu đặt `ANDROID_KEYSTORE_BASE64`)* |
| `OAUTH_JSON` | Nội dung file `config/oauth.json` *(chỉ khuyến nghị trên fork Private)* |

Cách mã hóa keystore sang Base64:
- **Linux / macOS**: `base64 -w0 ~/tick_and_task_release.jks`
- **Windows PowerShell**: `[Convert]::ToBase64String([IO.File]::ReadAllBytes("C:\path\to\release.jks")) | Set-Clipboard`

---

## 6. Mẹo xử lý lỗi Gradle 429 (Maven Central)

Nếu mạng nội bộ bị Maven Central giới hạn tốc độ (HTTP 429), tạo file `~/.gradle/init.gradle` trên máy build để dùng mirror của Google (`https://maven-central.storage-download.googleapis.com/maven2/`).

---

## 7. Kiểm tra toàn diện trước khi tạo PR / Release

Linux / macOS:
```bash
bash tool/check.sh
```

Windows PowerShell:
```powershell
powershell -ExecutionPolicy Bypass -File tool/check.ps1
```
