import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:tick_and_task/sync/google_auth.dart';
import 'package:tick_and_task/sync/sync_errors.dart';

void main() {
  const reauth = GoogleSignInException(
    code: GoogleSignInExceptionCode.canceled,
    description: '[16] Account reauth failed.',
  );
  const userClosed = GoogleSignInException(
    code: GoogleSignInExceptionCode.canceled,
    description: 'activity is cancelled by the user.',
  );

  test('"[16] Account reauth failed" is a Credential Manager failure', () {
    expect(isCredentialManagerFailure(reauth), isTrue);
    // Closing the sheet is the user's choice: no second prompt.
    expect(isCredentialManagerFailure(userClosed), isFalse);
    expect(
      isCredentialManagerFailure(
        const GoogleSignInException(
          code: GoogleSignInExceptionCode.providerConfigurationError,
        ),
      ),
      isTrue,
    );
  });

  test('The error says what to check instead of "Đã hủy"', () {
    expect(describeSignInError(reauth).text, contains('mã 16'));
    expect(describeSignInError(reauth).text, contains('SHA-1'));
    expect(describeSignInError(userClosed).text, 'Đã hủy đăng nhập.');
  });
}
