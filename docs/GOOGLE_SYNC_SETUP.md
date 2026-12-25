# Hướng dẫn cấu hình Đồng bộ Google Sheets & Drive (Tùy chọn)

**Tick and Task** hoạt động đầy đủ **100% offline** ngay khi cài đặt mà không cần đăng nhập Google (trên **Windows/Desktop**, bạn có thể xuất/nhập bản sao lưu JSON bất cứ lúc nào trong **Cài đặt → Dữ liệu**).

Nếu bạn muốn đồng bộ dữ liệu hai chiều giữa **Android** và **Windows** bằng chính **Google Sheet** và **Google Drive** của riêng mình (mô hình *Bring Your Own Google Cloud Project* — ứng dụng chỉ xin quyền tối thiểu `drive.file`, không truy cập bất kỳ file nào khác trong Drive của bạn), hãy làm theo 4 bước dưới đây.

---

## Bước 1 — Tạo Google Cloud Project & Bật API

1. Mở [Google Cloud Console](https://console.cloud.google.com/) và tạo một project mới (ví dụ: `Tick and Task`).
2. Vào **APIs & Services → Library** và bật 2 API sau:
   - **Google Sheets API**
   - **Google Drive API**

---

## Bước 2 — Cấu hình OAuth Consent Screen

1. Vào **Google Auth Platform → Branding / Audience** (hoặc **APIs & Services → OAuth consent screen**).
2. Chọn **External** (nếu dùng tài khoản Gmail cá nhân), điền tên ứng dụng (`Tick and Task`) và email liên hệ.
3. Trong mục **Scopes**, thêm:
   - `https://www.googleapis.com/auth/drive.file`
   - `email`, `profile`, `openid`
4. Trong mục **Test users** (khi app ở trạng thái Testing), thêm địa chỉ Gmail bạn sẽ dùng để đăng nhập vào app.

---

## Bước 3 — Tạo OAuth Client IDs

Vào **APIs & Services → Credentials → Create Credentials → OAuth client ID**:

1. **Desktop app** (bắt buộc cho **Windows**):
   - Application type: **Desktop app**
   - Tên: `Tick and Task Windows`
   - Lưu lại **Client ID** và **Client Secret**.
2. **Android** (bắt buộc cho **Android**):
   - Application type: **Android**
   - Package name: `com.tugduong57.tick_and_task` *(hoặc `applicationId` của riêng bạn nếu bạn đã đổi trong `android/app/build.gradle.kts`)*
   - **SHA-1 certificate fingerprint**: lấy từ keystore dùng để ký APK (xem `docs/BUILD.md` mục 4; hoặc sau khi cài APK lên máy, vào **Cài đặt → Đăng nhập Google** — nếu sai SHA-1, bấm **Chi tiết** trên thanh thông báo lỗi để xem chính xác SHA-1 của bản đang cài).
3. **Web application** *(khuyến nghị cho Android Credential Manager)*:
   - Application type: **Web application**
   - Lưu lại **Client ID** (không cần Client Secret) để điền vào `GOOGLE_SERVER_CLIENT_ID`.

---

## Bước 4 — Tạo `config/oauth.json` và Build

Sao chép file mẫu `config/oauth.example.json` thành `config/oauth.json` (file này đã nằm trong `.gitignore`, **không bao giờ commit lên Git**):

```json
{
  "GOOGLE_DESKTOP_CLIENT_ID": "YOUR_DESKTOP_CLIENT_ID.apps.googleusercontent.com",
  "GOOGLE_DESKTOP_CLIENT_SECRET": "YOUR_DESKTOP_CLIENT_SECRET",
  "GOOGLE_SERVER_CLIENT_ID": "YOUR_WEB_CLIENT_ID.apps.googleusercontent.com"
}
```

Sau đó chạy hoặc build ứng dụng kèm `--dart-define-from-file`:

```bash
# Chạy thử trên Windows
flutter run -d windows --dart-define-from-file=config/oauth.json

# Build Windows release
flutter build windows --release --dart-define-from-file=config/oauth.json

# Build Android APK release
flutter build apk --release --split-per-abi --dart-define-from-file=config/oauth.json
```

Hoặc trên Windows, chỉ cần đặt `config\oauth.json` đúng vị trí rồi bấm đúp **`build.bat`**.

---

## Cách hoạt động của đồng bộ

- Khi đăng nhập lần đầu, ứng dụng tự tạo một bảng tính tên **`Tick and Task`** và một thư mục ảnh trong Google Drive của bạn (định danh qua `appProperties`).
- Bảng tính gồm các tab: `Meta`, `Projects`, `Groups`, `Tasks`, `Links`, `Images`, `DeadlineHistory`, `Messages`, `DayNotes`.
- Mỗi lần đồng bộ chỉ đọc tab `Meta` trước (1 request); nếu không có thay đổi mới sẽ dừng ngay, tiết kiệm pin và quota API.
- Khi có xung đột giữa hai thiết bị, bản ghi có `updatedAt` mới hơn sẽ thắng.
- Bạn có thể theo dõi lịch sử 40 lần đồng bộ gần nhất trong **Cài đặt → Nhật ký đồng bộ**.
