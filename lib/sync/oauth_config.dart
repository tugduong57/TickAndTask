/// OAuth client ids, passed at build time so no secret is committed:
///
/// ```
/// flutter run --dart-define-from-file=config/oauth.json
/// ```
///
/// See config/oauth.example.json.
abstract final class OAuthConfig {
  /// "Desktop app" OAuth client, used on Windows.
  static const desktopClientId = String.fromEnvironment(
    'GOOGLE_DESKTOP_CLIENT_ID',
  );

  /// Google treats a Desktop client secret as public, but it still stays
  /// out of the repository.
  static const desktopClientSecret = String.fromEnvironment(
    'GOOGLE_DESKTOP_CLIENT_SECRET',
  );

  /// Optional "Web application" client id. Android sign-in works without
  /// it; some devices need it for Google Sign-In to start.
  static const androidServerClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
  );
}
