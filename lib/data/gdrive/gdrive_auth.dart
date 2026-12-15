import 'dart:async';
import 'dart:io';

import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:saber/data/gdrive/gdrive_config.dart';
import 'package:saber/data/prefs.dart';

/// Signs the user in with Google and hands out authorized HTTP clients
/// for the Drive API.
abstract final class GDriveAuth {
  static final log = Logger('GDriveAuth');

  /// Only files this app created are visible to it, which keeps the
  /// scope non-sensitive (no Google verification needed).
  static const scopes = <String>[drive.DriveApi.driveFileScope];

  /// Access tokens last an hour; refresh a bit before that.
  static const _tokenLifetime = Duration(minutes: 45);

  static bool get isSupported =>
      Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

  static bool get isConfigured => Platform.isAndroid
      ? GDriveConfig.serverClientId.isNotEmpty
      : GDriveConfig.appleClientId.isNotEmpty;

  static Future<void>? _initFuture;
  static Future<void> ensureInitialized() => _initFuture ??= GoogleSignIn
      .instance
      .initialize(
        clientId: Platform.isAndroid || GDriveConfig.appleClientId.isEmpty
            ? null
            : GDriveConfig.appleClientId,
        serverClientId: GDriveConfig.serverClientId.isEmpty
            ? null
            : GDriveConfig.serverClientId,
      )
      .catchError((Object e, StackTrace st) {
        _initFuture = null;
        log.severe('Failed to initialize Google Sign-In: $e', e, st);
        throw e;
      });

  static GoogleSignInAccount? _account;
  static String? _accessToken;
  static DateTime _accessTokenTime = DateTime.fromMillisecondsSinceEpoch(0);

  /// Interactive sign in. Must be called from a user action.
  /// Returns the signed-in email.
  static Future<String> signIn() async {
    await ensureInitialized();
    final account = await GoogleSignIn.instance.authenticate(
      scopeHint: scopes,
    );
    final authz = await account.authorizationClient.authorizeScopes(scopes);
    _account = account;
    _setToken(authz.accessToken);
    stows.gdriveName.value = account.displayName ?? '';
    stows.gdriveEmail.value = account.email;
    return account.email;
  }

  static Future<void> signOut() async {
    try {
      await ensureInitialized();
      await GoogleSignIn.instance.disconnect();
    } catch (e, st) {
      log.warning('Sign out failed (ignored): $e', e, st);
    }
    _account = null;
    _accessToken = null;
    stows.gdriveEmail.value = '';
    stows.gdriveName.value = '';
  }

  static void _setToken(String token) {
    _accessToken = token;
    _accessTokenTime = DateTime.now();
  }

  /// Returns a fresh access token without user interaction,
  /// or null if the user needs to sign in again.
  static Future<String?> _getAccessToken() async {
    if (_accessToken != null &&
        DateTime.now().difference(_accessTokenTime) < _tokenLifetime) {
      return _accessToken;
    }

    await ensureInitialized();

    GoogleSignInClientAuthorization? authz;
    try {
      authz = await (_account?.authorizationClient ??
              GoogleSignIn.instance.authorizationClient)
          .authorizationForScopes(scopes);
      if (authz == null) {
        // iOS/macOS need a restored user before authorizing.
        _account ??= await GoogleSignIn.instance
            .attemptLightweightAuthentication();
        authz = await _account?.authorizationClient.authorizationForScopes(
          scopes,
        );
      }
    } catch (e, st) {
      log.warning('Silent authorization failed: $e', e, st);
      return null;
    }
    if (authz == null) return null;
    _setToken(authz.accessToken);
    return authz.accessToken;
  }

  /// Call after the API returns 401 so the next request gets a new token.
  static Future<void> invalidateToken() async {
    final token = _accessToken;
    _accessToken = null;
    if (token == null) return;
    try {
      await GoogleSignIn.instance.authorizationClient.clearAuthorizationToken(
        accessToken: token,
      );
    } catch (_) {}
  }

  /// An authorized client, or null when signed out / offline auth failed.
  static Future<http.Client?> client() async {
    if (!isSupported || !isConfigured) return null;
    if (!stows.gdriveEmail.loaded) await stows.gdriveEmail.waitUntilRead();
    if (stows.gdriveEmail.value.isEmpty) return null;

    final token = await _getAccessToken();
    if (token == null) return null;
    return GoogleSignInClientAuthorization(
      accessToken: token,
    ).authClient(scopes: scopes);
  }
}
