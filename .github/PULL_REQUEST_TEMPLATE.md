## Mô tả thay đổi
<!-- Tóm tắt ngắn gọn thay đổi và lý do -->

## Loại thay đổi
- [ ] Sửa lỗi (`fix`)
- [ ] Tính năng mới (`feat`)
- [ ] Cải thiện UI/UX hoặc hiệu năng
- [ ] Tài liệu / CI (`docs`, `chore`)

## Danh sách kiểm tra (Checklist)
- [ ] Đã chạy `bash tool/check.sh` (hoặc `tool/check.ps1`): `flutter analyze` 0 lỗi và toàn bộ `flutter test` pass.
- [ ] Nếu sửa `lib/data/db/tables.dart`, đã chạy `dart run build_runner build` và commit kèm `database.g.dart`.
- [ ] Không commit bất kỳ secret, token, `config/oauth.json`, `android/key.properties`, keystore hay dữ liệu cá nhân nào.
- [ ] Nếu thay đổi UI đáng kể, đã kiểm tra giao diện ở chế độ Sáng/Tối và cỡ chữ lớn.
