import 'dart:async';
import 'dart:io';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis_auth/googleapis_auth.dart' as auth;
import 'package:http/http.dart' as http;

import 'google_auth.dart' show isCredentialManagerFailure;
import 'sheet_gateway.dart';

/// A sync failure in plain Vietnamese, for the status line and the log.
String describeSyncError(Object e) => switch (e) {
  SyncOfflineException() => 'Không có mạng, sẽ thử lại khi có mạng.',
  SyncQuotaException() => 'Google tạm giới hạn số lần gọi, sẽ thử lại sau.',
  SyncAuthException(:final message) => message,
  SocketException() ||
  http.ClientException() ||
  TimeoutException() => 'Không kết nối được Google, sẽ thử lại sau.',
  _ => 'Lỗi đồng bộ, sẽ thử lại sau.',
};

/// What went wrong while signing in, and the original error for "Chi tiết".
({String text, String? detail}) describeSignInError(Object e) {
  final text = switch (e) {
    GoogleSignInException(code: GoogleSignInExceptionCode.canceled)
        when isCredentialManagerFailure(e) =>
      'Google không xác nhận được tài khoản (mã 16). Thường do SHA-1 của bản '
          'cài không khớp client Android trong Google Cloud, hoặc tài khoản '
          'Google trên máy cần đăng nhập lại trong Cài đặt Android. '
          'Bấm Chi tiết để xem SHA-1.',
    GoogleSignInException(code: GoogleSignInExceptionCode.canceled) =>
      'Đã hủy đăng nhập.',
    GoogleSignInException(code: GoogleSignInExceptionCode.interrupted) =>
      'Đăng nhập bị gián đoạn, hãy thử lại.',
    GoogleSignInException(
      code: GoogleSignInExceptionCode.clientConfigurationError ||
          GoogleSignInExceptionCode.providerConfigurationError,
    ) =>
      'Cấu hình Google chưa đúng (SHA-1, package name hoặc client Web). '
          'Xem docs/GOOGLE_SYNC_SETUP.md.',
    GoogleSignInException(code: GoogleSignInExceptionCode.unknownError) =>
      'Google từ chối đăng nhập. Thường do SHA-1 của bản cài không khớp '
          'client Android trong Google Cloud. Bấm Chi tiết để xem SHA-1.',
    GoogleSignInException(code: GoogleSignInExceptionCode.uiUnavailable) =>
      'Không mở được màn hình đăng nhập Google, hãy thử lại.',
    auth.UserConsentException() => 'Chưa cấp quyền cho app trong trình duyệt.',
    StateError(:final message) => message,
    SocketException() ||
    http.ClientException() ||
    TimeoutException() => 'Không có mạng, hãy kiểm tra kết nối rồi thử lại.',
    _ => 'Không đăng nhập được Google.',
  };
  final detail = '$e';
  return (text: text, detail: detail == text ? null : detail);
}
