import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;
import 'package:memoir/security/storage/secure_key_store.dart';
import 'package:url_launcher/url_launcher.dart';

/// Build-time OAuth configuration supplied via `--dart-define`.
/// Never hardcodes developer personal accounts or secrets into source control.
abstract final class OAuthConfig {
  static const String windowsClientId = String.fromEnvironment(
    'MEMOIR_GOOGLE_WINDOWS_CLIENT_ID',
  );
  static const String windowsClientSecret = String.fromEnvironment(
    'MEMOIR_GOOGLE_WINDOWS_CLIENT_SECRET',
  );
  static const String androidServerClientId = String.fromEnvironment(
    'MEMOIR_GOOGLE_ANDROID_SERVER_CLIENT_ID',
  );

  static const List<String> scopes = [
    drive.DriveApi.driveAppdataScope,
    'email',
  ];

  static bool get isWindowsConfigured => windowsClientId.trim().isNotEmpty;
}

class GoogleAccountIdentity {
  const GoogleAccountIdentity({
    required this.email,
    this.displayName,
  });

  final String email;
  final String? displayName;
}

class OAuthConfigurationException implements Exception {
  const OAuthConfigurationException(this.message);
  final String message;

  @override
  String toString() => message;
}

abstract interface class GoogleAuthService {
  bool get isPlatformConfigured;
  Future<GoogleAccountIdentity?> currentAccount();
  Future<GoogleAccountIdentity> signIn();
  Future<void> signOut();
  Future<http.Client?> createAuthenticatedHttpClient({bool interactive = false});
}

/// Cross-platform Google OAuth 2.0 service:
/// - Android: native `google_sign_in` v7 with `drive.appdata` scope.
/// - Windows: OAuth 2.0 Authorization Code + PKCE (S256) with local loopback redirect.
class PlatformGoogleAuthService implements GoogleAuthService {
  PlatformGoogleAuthService(this._keyStore);

  final SecureKeyStore _keyStore;
  bool _androidInitialized = false;
  GoogleSignInAccount? _androidAccount;

  @override
  bool get isPlatformConfigured {
    if (Platform.isWindows) return OAuthConfig.isWindowsConfigured;
    return true;
  }

  Future<void> _ensureAndroidInit() async {
    if (_androidInitialized) return;
    await GoogleSignIn.instance.initialize(
      serverClientId: OAuthConfig.androidServerClientId.isEmpty
          ? null
          : OAuthConfig.androidServerClientId,
    );
    _androidInitialized = true;
  }

  @override
  Future<GoogleAccountIdentity?> currentAccount() async {
    if (Platform.isAndroid) {
      try {
        await _ensureAndroidInit();
        if (_androidAccount == null &&
            OAuthConfig.androidServerClientId.isNotEmpty) {
          _androidAccount =
              await GoogleSignIn.instance.attemptLightweightAuthentication();
        }
        final acc = _androidAccount;
        if (acc != null) {
          return GoogleAccountIdentity(
            email: acc.email,
            displayName: acc.displayName,
          );
        }
        final saved = await _keyStore.loadOAuthTokens();
        final email = saved?['email'] as String?;
        if (email != null && email.isNotEmpty) {
          return GoogleAccountIdentity(
            email: email,
            displayName: saved?['displayName'] as String?,
          );
        }
        return null;
      } catch (_) {
        return null;
      }
    }

    if (Platform.isWindows) {
      final tokens = await _keyStore.loadOAuthTokens();
      if (tokens == null) return null;
      final email = tokens['email'] as String?;
      if (email == null || email.isEmpty) return null;
      return GoogleAccountIdentity(
        email: email,
        displayName: tokens['displayName'] as String?,
      );
    }
    return null;
  }

  @override
  Future<GoogleAccountIdentity> signIn() async {
    if (Platform.isAndroid) {
      await _ensureAndroidInit();
      // Credential Manager `authenticate()` requires a Web serverClientId.
      // When only an Android OAuth Client ID (package + SHA-1) is configured,
      // Play Services `AuthorizationClient.authorizeScopes` handles both
      // account selection and `drive.appdata` + `email` consent directly.
      if (OAuthConfig.androidServerClientId.isNotEmpty) {
        try {
          final account = await GoogleSignIn.instance.authenticate(
            scopeHint: OAuthConfig.scopes,
          );
          await account.authorizationClient.authorizeScopes(OAuthConfig.scopes);
          _androidAccount = account;
          await _keyStore.saveOAuthTokens({
            'email': account.email,
            'displayName': account.displayName,
            'authMode': 'android_credential_manager',
          });
          return GoogleAccountIdentity(
            email: account.email,
            displayName: account.displayName,
          );
        } on GoogleSignInException catch (e) {
          if (e.code != GoogleSignInExceptionCode.clientConfigurationError) {
            rethrow;
          }
        }
      }

      final authz = await GoogleSignIn.instance.authorizationClient
          .authorizeScopes(OAuthConfig.scopes);
      final identity = await _fetchUserInfo(authz.accessToken);
      await _keyStore.saveOAuthTokens({
        'email': identity.email,
        'displayName': identity.displayName,
        'authMode': 'android_authz_client',
      });
      return identity;
    }

    if (Platform.isWindows) {
      return _signInWindowsPkce();
    }

    throw const OAuthConfigurationException(
      'Google OAuth is supported on Android and Windows.',
    );
  }

  @override
  Future<void> signOut() async {
    if (Platform.isAndroid) {
      await _keyStore.clearOAuthTokens();
      try {
        await _ensureAndroidInit();
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
      _androidAccount = null;
      return;
    }
    if (Platform.isWindows) {
      await _keyStore.clearOAuthTokens();
    }
  }

  @override
  Future<http.Client?> createAuthenticatedHttpClient({
    bool interactive = false,
  }) async {
    if (Platform.isAndroid) {
      await _ensureAndroidInit();
      if (_androidAccount == null &&
          OAuthConfig.androidServerClientId.isNotEmpty) {
        try {
          _androidAccount =
              await GoogleSignIn.instance.attemptLightweightAuthentication();
        } catch (_) {}
      }
      final account = _androidAccount;
      if (account != null) {
        final authz = await account.authorizationClient.authorizationForScopes(
              OAuthConfig.scopes,
            ) ??
            (interactive
                ? await account.authorizationClient.authorizeScopes(
                    OAuthConfig.scopes,
                  )
                : null);
        if (authz == null) return null;
        return _BearerAuthHttpClient(authz.accessToken);
      }

      final saved = await _keyStore.loadOAuthTokens();
      final savedEmail = saved?['email'] as String?;
      if (savedEmail == null && !interactive) return null;

      final tokenData = await GoogleSignInPlatform.instance
          .clientAuthorizationTokensForScopes(
            ClientAuthorizationTokensForScopesParameters(
              request: AuthorizationRequestDetails(
                scopes: OAuthConfig.scopes,
                userId: null,
                email: savedEmail,
                promptIfUnauthorized: interactive,
              ),
            ),
          );
      if (tokenData == null) return null;
      return _BearerAuthHttpClient(tokenData.accessToken);
    }

    if (Platform.isWindows) {
      final accessToken = await _getValidWindowsAccessToken();
      if (accessToken == null) return null;
      return _BearerAuthHttpClient(accessToken);
    }

    return null;
  }

  Future<GoogleAccountIdentity> _fetchUserInfo(String accessToken) async {
    final userInfoResp = await http.get(
      Uri.https('www.googleapis.com', '/oauth2/v2/userinfo'),
      headers: {'Authorization': 'Bearer $accessToken'},
    );
    String email = 'Connected Google Account';
    String? displayName;
    if (userInfoResp.statusCode == 200) {
      final info = jsonDecode(userInfoResp.body) as Map<String, dynamic>;
      email = (info['email'] as String?) ?? email;
      displayName = info['name'] as String?;
    }
    return GoogleAccountIdentity(email: email, displayName: displayName);
  }

  Future<GoogleAccountIdentity> _signInWindowsPkce() async {
    if (!OAuthConfig.isWindowsConfigured) {
      throw const OAuthConfigurationException(
        'Windows Google OAuth Client ID is not configured in this build. '
        'Supply --dart-define=MEMOIR_GOOGLE_WINDOWS_CLIENT_ID=... when building, '
        'or follow the Google Cloud setup guide in docs/GOOGLE_OAUTH_SETUP.md.',
      );
    }

    final verifier = _generateCodeVerifier();
    final digest = await Sha256().hash(utf8.encode(verifier));
    final challenge = base64UrlEncode(digest.bytes).replaceAll('=', '');
    final stateToken = _generateCodeVerifier(length: 32);

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    // Google Desktop OAuth clients registered with "http://localhost" in Cloud
    // Console accept loopback redirects on any port via the loopback IP or the
    // "localhost" hostname.  Use "localhost" to match the registered URI exactly.
    final redirectUri = 'http://localhost:${server.port}/oauth2callback';

    try {
      final authUri = Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
        'client_id': OAuthConfig.windowsClientId,
        'redirect_uri': redirectUri,
        'response_type': 'code',
        'scope': OAuthConfig.scopes.join(' '),
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
        'state': stateToken,
        'access_type': 'offline',
        'prompt': 'consent',
      });

      final launched = await launchUrl(
        authUri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        throw const OAuthConfigurationException(
          'Could not open browser for Google sign-in.',
        );
      }

      final request = await _waitForOAuthCallback(server);

      final params = request.uri.queryParameters;
      final error = params['error'];
      final code = params['code'];
      final returnedState = params['state'];

      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.html;
      request.response.write(
        error != null
            ? '<html><body style="font-family:sans-serif;background:#12171B;color:#F7FBFD;padding:48px;">'
                '<h2>Sign-in cancelled</h2><p>You can close this browser tab and return to MEMOIR.</p></body></html>'
            : '<html><body style="font-family:sans-serif;background:#12171B;color:#F7FBFD;padding:48px;">'
                '<h2>MEMOIR connected</h2><p>You can close this browser tab and return to MEMOIR.</p></body></html>',
      );
      await request.response.close();

      if (error != null) {
        throw OAuthConfigurationException('Google sign-in declined: $error');
      }
      if (code == null || returnedState != stateToken) {
        throw const OAuthConfigurationException(
          'Invalid OAuth callback state.',
        );
      }

      final tokenBody = <String, String>{
        'client_id': OAuthConfig.windowsClientId,
        'code': code,
        'code_verifier': verifier,
        'grant_type': 'authorization_code',
        'redirect_uri': redirectUri,
      };
      if (OAuthConfig.windowsClientSecret.isNotEmpty) {
        tokenBody['client_secret'] = OAuthConfig.windowsClientSecret;
      }

      final tokenResponse = await http.post(
        Uri.https('oauth2.googleapis.com', '/token'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: tokenBody,
      );

      if (tokenResponse.statusCode != 200) {
        String detail = 'Failed to exchange Google authorization code.';
        try {
          final errJson =
              jsonDecode(tokenResponse.body) as Map<String, dynamic>;
          final errCode = errJson['error'] as String?;
          final errDesc = errJson['error_description'] as String?;
          if (errDesc != null && errDesc.isNotEmpty) {
            detail = 'Google OAuth error ($errCode): $errDesc';
          } else if (errCode != null && errCode.isNotEmpty) {
            detail = 'Google OAuth error: $errCode';
          }
        } catch (_) {}
        throw OAuthConfigurationException(detail);
      }

      final tokenJson = jsonDecode(tokenResponse.body) as Map<String, dynamic>;
      final accessToken = tokenJson['access_token'] as String;
      final refreshToken = tokenJson['refresh_token'] as String?;
      final expiresIn = (tokenJson['expires_in'] as int?) ?? 3600;
      final expiresAtUtc = DateTime.now()
          .toUtc()
          .add(Duration(seconds: expiresIn - 60))
          .toIso8601String();

      final userInfoResp = await http.get(
        Uri.https('www.googleapis.com', '/oauth2/v2/userinfo'),
        headers: {'Authorization': 'Bearer $accessToken'},
      );
      String email = 'Connected Google Account';
      String? displayName;
      if (userInfoResp.statusCode == 200) {
        final info = jsonDecode(userInfoResp.body) as Map<String, dynamic>;
        email = (info['email'] as String?) ?? email;
        displayName = info['name'] as String?;
      }

      await _keyStore.saveOAuthTokens({
        'accessToken': accessToken,
        'refreshToken': refreshToken,
        'expiresAtUtc': expiresAtUtc,
        'email': email,
        'displayName': displayName,
      });

      return GoogleAccountIdentity(email: email, displayName: displayName);
    } finally {
      await server.close(force: true);
    }
  }

  Future<String?> _getValidWindowsAccessToken() async {
    final tokens = await _keyStore.loadOAuthTokens();
    if (tokens == null) return null;
    final accessToken = tokens['accessToken'] as String?;
    final refreshToken = tokens['refreshToken'] as String?;
    final expiresAtRaw = tokens['expiresAtUtc'] as String?;
    final expiresAt =
        expiresAtRaw != null ? DateTime.tryParse(expiresAtRaw)?.toUtc() : null;

    if (accessToken != null &&
        expiresAt != null &&
        DateTime.now().toUtc().isBefore(expiresAt)) {
      return accessToken;
    }

    if (refreshToken == null ||
        refreshToken.isEmpty ||
        !OAuthConfig.isWindowsConfigured) {
      return null;
    }

    final body = <String, String>{
      'client_id': OAuthConfig.windowsClientId,
      'refresh_token': refreshToken,
      'grant_type': 'refresh_token',
    };
    if (OAuthConfig.windowsClientSecret.isNotEmpty) {
      body['client_secret'] = OAuthConfig.windowsClientSecret;
    }

    final resp = await http.post(
      Uri.https('oauth2.googleapis.com', '/token'),
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: body,
    );
    if (resp.statusCode != 200) {
      return null;
    }
    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    final nextAccess = json['access_token'] as String;
    final expiresIn = (json['expires_in'] as int?) ?? 3600;
    await _keyStore.saveOAuthTokens({
      ...tokens,
      'accessToken': nextAccess,
      'expiresAtUtc': DateTime.now()
          .toUtc()
          .add(Duration(seconds: expiresIn - 60))
          .toIso8601String(),
    });
    return nextAccess;
  }

  Future<HttpRequest> _waitForOAuthCallback(HttpServer server) async {
    return () async {
      await for (final req in server) {
        if (req.uri.path == '/oauth2callback') {
          return req;
        }
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
      }
      throw TimeoutException('OAuth loopback server closed before callback.');
    }()
        .timeout(
          const Duration(minutes: 3),
          onTimeout: () => throw TimeoutException('Google sign-in timed out.'),
        );
  }

  String _generateCodeVerifier({int length = 64}) {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final rng = Random.secure();
    return List.generate(length, (_) => chars[rng.nextInt(chars.length)])
        .join();
  }
}

class _BearerAuthHttpClient extends http.BaseClient {
  _BearerAuthHttpClient(this._accessToken);

  final String _accessToken;
  final http.Client _inner = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers['Authorization'] = 'Bearer $_accessToken';
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}
