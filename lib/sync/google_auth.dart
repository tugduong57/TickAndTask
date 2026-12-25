import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart'
    show
        AuthorizationRequestDetails,
        ClientAuthorizationTokensForScopesParameters,
        GoogleSignInPlatform;
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/auth_io.dart' as auth;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'google_gateway.dart';
import 'oauth_config.dart';
import 'sheet_gateway.dart' show SyncAuthException;

/// Only files this app creates; the app never sees the rest of your Drive.
const googleScopes = [drive.DriveApi.driveFileScope];

/// A signed-in Google account.
class GoogleAccount {
  GoogleAccount(this.email, this._client);

  final String email;
  final Future<http.Client> Function() _client;

  /// A client with a fresh access token. Close it when done.
  Future<http.Client> client() => _client();
}

/// Sign-in per platform: Google Sign-In on Android, OAuth in the browser
/// with a loopback redirect on Windows.
abstract class GoogleAuth {
  factory GoogleAuth() => Platform.isAndroid ? _AndroidAuth() : _DesktopAuth();

  bool get isConfigured;

  /// Restores the last session without any UI; null when signed out.
  /// [email] is the account this device last used, when known.
  Future<GoogleAccount?> restore({String? email});

  Future<GoogleAccount> signIn();

  Future<void> signOut();
}

/// Credential Manager failed for a reason other than the user closing the
/// sheet: "[16] Account reauth failed", a missing credential provider...
bool isCredentialManagerFailure(GoogleSignInException e) {
  final text = '${e.description}'.toLowerCase();
  return switch (e.code) {
    GoogleSignInExceptionCode.canceled =>
      text.contains('[16]') || text.contains('reauth'),
    GoogleSignInExceptionCode.providerConfigurationError ||
    GoogleSignInExceptionCode.unknownError => true,
    _ => false,
  };
}

class _AndroidAuth implements GoogleAuth {
  static String _tokenKey(String email) => 'google_token:$email';
  static String _expiryKey(String email) => 'google_token_exp:$email';

  final _signIn = GoogleSignIn.instance;
  Future<void>? _init;

  Future<void> _ensureInit() => _init ??= _signIn.initialize(
    serverClientId: OAuthConfig.androidServerClientId.isEmpty
        ? null
        : OAuthConfig.androidServerClientId,
  );

  @override
  bool get isConfigured => true;

  Future<void> _cacheToken(String email, String token) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final exp = DateTime.now()
          .toUtc()
          .add(const Duration(minutes: 50))
          .millisecondsSinceEpoch;
      await prefs.setString(_tokenKey(email), token);
      await prefs.setInt(_expiryKey(email), exp);
    } on Object {
      // Ignore storage errors in tests or restricted contexts.
    }
  }

  Future<String?> _cachedToken(String email) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final token = prefs.getString(_tokenKey(email));
      final exp = prefs.getInt(_expiryKey(email));
      if (token == null || exp == null) return null;
      if (DateTime.now().toUtc().millisecondsSinceEpoch >= exp) return null;
      return token;
    } on Object {
      return null;
    }
  }

  /// An access token for [email] without any UI. Uses Android's
  /// AuthorizationClient directly, which needs no Activity, and caches
  /// tokens so headless background isolates can still sync when Play
  /// Services cannot attach to an Activity.
  Future<String?> _silentToken(String email) async {
    try {
      await _ensureInit();
      final data = await GoogleSignInPlatform.instance
          .clientAuthorizationTokensForScopes(
            ClientAuthorizationTokensForScopesParameters(
              request: AuthorizationRequestDetails(
                scopes: googleScopes,
                userId: null,
                email: email,
                promptIfUnauthorized: false,
              ),
            ),
          );
      final token = data?.accessToken;
      if (token != null && token.isNotEmpty) {
        await _cacheToken(email, token);
        return token;
      }
    } on Object {
      // Fall back to cached token if headless isolate call fails.
    }
    return _cachedToken(email);
  }

  GoogleAccount _account(String email, Future<String> Function() token) =>
      GoogleAccount(email, () async {
        final accessToken = await token();
        return auth.authenticatedClient(
          http.Client(),
          auth.AccessCredentials(
            auth.AccessToken(
              'Bearer',
              accessToken,
              // Tokens last an hour; a new client is built for each sync.
              DateTime.now().toUtc().add(const Duration(minutes: 50)),
            ),
            null,
            googleScopes,
          ),
        );
      });

  Future<String> _requireToken(String email) async {
    final token = await _silentToken(email);
    if (token == null) {
      throw const SyncAuthException(
        'Google cần bạn đăng nhập lại: vào Cài đặt, bấm Đăng nhập.',
      );
    }
    return token;
  }

  @override
  Future<GoogleAccount?> restore({String? email}) async {
    if (email != null) {
      // Remembered account: ask for a token straight away, no UI.
      if (await _silentToken(email) != null) {
        return _account(email, () => _requireToken(email));
      }
    }
    // Needs an Activity; returns null in the background.
    try {
      await _ensureInit();
      final user = await _signIn.attemptLightweightAuthentication();
      if (user == null) return null;
      await _silentToken(user.email);
      return _account(user.email, () => _requireToken(user.email));
    } on Object {
      return null;
    }
  }

  @override
  Future<GoogleAccount> signIn() async {
    await _ensureInit();
    try {
      final user = await _signIn.authenticate(scopeHint: googleScopes);
      final authz = await user.authorizationClient.authorizeScopes(
        googleScopes,
      );
      if (authz.accessToken.isNotEmpty) {
        await _cacheToken(user.email, authz.accessToken);
      }
      return _account(user.email, () => _requireToken(user.email));
    } on GoogleSignInException catch (e) {
      if (!isCredentialManagerFailure(e)) rethrow;
      // Android's Credential Manager refused (e.g. "[16] Account reauth
      // failed"). The app only needs Drive access, which Google can grant
      // without it: ask for the scope directly, then read the email.
      return _signInByAuthorization();
    }
  }

  /// Sign-in without Credential Manager: Google's account picker and
  /// consent screen for the Drive scope, then the email from Drive.
  Future<GoogleAccount> _signInByAuthorization() async {
    final data = await GoogleSignInPlatform.instance
        .clientAuthorizationTokensForScopes(
          ClientAuthorizationTokensForScopesParameters(
            request: AuthorizationRequestDetails(
              scopes: googleScopes,
              userId: null,
              email: null,
              promptIfUnauthorized: true,
            ),
          ),
        );
    final token = data?.accessToken;
    if (token == null) {
      throw const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
        description: 'Chưa cấp quyền Google Drive cho app.',
      );
    }
    final client = auth.authenticatedClient(
      http.Client(),
      auth.AccessCredentials(
        auth.AccessToken(
          'Bearer',
          token,
          DateTime.now().toUtc().add(const Duration(minutes: 50)),
        ),
        null,
        googleScopes,
      ),
    );
    final String email;
    try {
      email = await GoogleSheetGateway.accountEmail(client);
    } finally {
      client.close();
    }
    await _cacheToken(email, token);
    return _account(email, () => _requireToken(email));
  }

  @override
  Future<void> signOut() async {
    await _ensureInit();
    await _signIn.disconnect();
  }
}

class _DesktopAuth implements GoogleAuth {
  static const _storageKey = 'google_credentials';
  final _storage = const FlutterSecureStorage();

  auth.ClientId get _clientId => auth.ClientId(
    OAuthConfig.desktopClientId,
    OAuthConfig.desktopClientSecret,
  );

  @override
  bool get isConfigured => OAuthConfig.desktopClientId.isNotEmpty;

  Future<GoogleAccount> _account(auth.AccessCredentials credentials) async {
    var current = credentials;
    Future<http.Client> client() async {
      final c = auth.autoRefreshingClient(_clientId, current, http.Client());
      c.credentialUpdates.listen((updated) async {
        current = updated;
        await _save(updated);
      });
      return c;
    }

    final c = await client();
    try {
      final email = await GoogleSheetGateway.accountEmail(c);
      return GoogleAccount(email, client);
    } finally {
      c.close();
    }
  }

  Future<void> _save(auth.AccessCredentials c) =>
      _storage.write(key: _storageKey, value: jsonEncode(c.toJson()));

  @override
  Future<GoogleAccount?> restore({String? email}) async {
    if (!isConfigured) return null;
    final saved = await _storage.read(key: _storageKey);
    if (saved == null) return null;
    final credentials = auth.AccessCredentials.fromJson(
      jsonDecode(saved) as Map<String, dynamic>,
    );
    if (credentials.refreshToken == null) return null;
    return _account(credentials);
  }

  @override
  Future<GoogleAccount> signIn() async {
    if (!isConfigured) {
      throw StateError(
        'Chưa cấu hình OAuth client. Xem config/oauth.example.json.',
      );
    }
    final base = http.Client();
    try {
      final credentials = await auth.obtainAccessCredentialsViaUserConsent(
        _clientId,
        googleScopes,
        base,
        (url) => launchUrl(Uri.parse(url)),
      );
      await _save(credentials);
      return await _account(credentials);
    } finally {
      base.close();
    }
  }

  @override
  Future<void> signOut() => _storage.delete(key: _storageKey);
}
