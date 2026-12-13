import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../config/app_environment.dart';
import 'api_client.dart';
import 'profile_service.dart';
import 'solo_sync_service.dart';
import 'journal_share_service.dart';
import 'token_store.dart';

class AccountSession {
  AccountSession._();
  static final AccountSession instance = AccountSession._();

  final ValueNotifier<bool> loggedIn = ValueNotifier(false);
  final ValueNotifier<String?> email = ValueNotifier(null);
  final ValueNotifier<String?> handle = ValueNotifier(null);
  final ValueNotifier<bool> rememberMe = ValueNotifier(true);

  /// 'google' or 'email' for the current session; empty when unknown.
  final ValueNotifier<String> provider = ValueNotifier('');
  final ValueNotifier<String?> displayName = ValueNotifier(null);
  final ValueNotifier<String?> photoUrl = ValueNotifier(null);

  Future<void> restore() async {
    rememberMe.value = await TokenStore.rememberMe();
    email.value = await TokenStore.email();
    handle.value = await TokenStore.cachedHandle();
    final token = await TokenStore.accessToken();
    loggedIn.value = token != null && token.isNotEmpty;
    await reloadProfile();
  }

  Future<void> reloadProfile() async {
    final profile = await TokenStore.accountProfile();
    provider.value = profile['provider'] ?? '';
    displayName.value = _nonEmpty(profile['displayName']);
    photoUrl.value = _nonEmpty(profile['photoUrl']);
  }

  static String? _nonEmpty(String? s) => (s == null || s.isEmpty) ? null : s;
}

class AuthService {
  AuthService({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;

  Future<void> register(String email, String password) async {
    await _authPost('/api/auth/register', {
      'email': email.trim(),
      'password': password,
    });
  }

  Future<void> login(String email, String password) async {
    await _authPost('/api/auth/login', {
      'email': email.trim(),
      'password': password,
    });
  }

  /// google_sign_in has no Windows/Linux implementation.
  static bool get googleSignInSupported {
    if (kIsWeb) return true;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
        return true;
      default:
        return false;
    }
  }

  static GoogleSignIn? _googleClient;

  static GoogleSignIn _google() {
    final webClientId = AppEnvironment.googleServerClientId;
    return _googleClient ??= GoogleSignIn(
      scopes: const ['email', 'profile'],
      // Web: the Web client id *is* the client. Mobile: it is the audience of
      // the ID token (serverClientId); without it Android returns no idToken.
      clientId: kIsWeb && webClientId.isNotEmpty ? webClientId : null,
      serverClientId: !kIsWeb && webClientId.isNotEmpty ? webClientId : null,
    );
  }

  /// Picks a Google account, then signs in to the API with its ID token.
  /// The API creates the account on first use, so there is no separate
  /// "sign up with Google" step.
  Future<void> loginWithGoogle() async {
    if (!googleSignInSupported) {
      throw ApiException(
        'Google sign-in is not available on this device. Use email instead.',
      );
    }
    final google = _google();

    GoogleSignInAccount? account;
    try {
      // Drop any cached Google session so the account picker always shows
      // and a previous, half-finished attempt cannot get in the way.
      try {
        await google.signOut();
      } catch (_) {}
      // No timeout: choosing an account / consenting can take a while.
      account = await google.signIn();
    } on PlatformException catch (e) {
      debugPrint('Google signIn failed: ${e.code} ${e.message}');
      throw ApiException(_describeGooglePlatformError(e));
    }
    if (account == null) {
      throw ApiException('Google sign-in cancelled');
    }

    String? idToken;
    try {
      final auth = await account.authentication.timeout(
        AppEnvironment.apiTimeout,
      );
      idToken = auth.idToken;
    } on TimeoutException {
      throw ApiException('Google did not respond. Try again.', offline: true);
    } on PlatformException catch (e) {
      debugPrint('Google authentication failed: ${e.code} ${e.message}');
      throw ApiException(_describeGooglePlatformError(e));
    }
    if (idToken == null || idToken.isEmpty) {
      throw ApiException(
        'Google did not return an ID token. Check that '
        'AppEnvironment.googleServerClientId is the Web OAuth client id.',
      );
    }

    try {
      await _authPost(
        '/api/auth/google',
        {'idToken': idToken},
        fallbackEmail: account.email,
      );
    } on ApiException catch (e) {
      try {
        await google.signOut();
      } catch (_) {}
      if (e.offline) {
        throw ApiException(
          'Signed in to Google, but the server at '
          '${AppEnvironment.apiBaseUrl} is unreachable.',
          offline: true,
        );
      }
      rethrow;
    }
    await TokenStore.setAccountProfile(
      provider: 'google',
      displayName: account.displayName,
      photoUrl: account.photoUrl,
    );
    await AccountSession.instance.reloadProfile();
  }

  static String _describeGooglePlatformError(PlatformException e) {
    final detail = '${e.code} ${e.message ?? ''}';
    if (e.code == GoogleSignIn.kSignInCanceledError ||
        detail.contains('12501')) {
      return 'Google sign-in cancelled';
    }
    if (e.code == GoogleSignIn.kNetworkError || detail.contains(': 7')) {
      return 'No network connection for Google sign-in';
    }
    if (detail.contains(': 10')) {
      // DEVELOPER_ERROR: no Android OAuth client matches this package + SHA-1.
      return 'Google rejected this app build (error 10). Register an Android '
          'OAuth client for this package and signing SHA-1 in the same '
          'Google Cloud project as the Web client.';
    }
    if (detail.contains('12500')) {
      return 'Google sign-in failed (12500). Check the OAuth consent screen '
          'and support email in Google Cloud.';
    }
    return 'Google sign-in failed: ${e.message ?? e.code}';
  }

  Future<void> logout() async {
    final refresh = await TokenStore.refreshToken();
    try {
      if (refresh != null) {
        await _client.post('/api/auth/logout', {'refreshToken': refresh});
      }
    } catch (_) {}
    if (AccountSession.instance.provider.value == 'google' &&
        googleSignInSupported) {
      try {
        await _google().signOut();
      } catch (_) {}
    }
    await TokenStore.clearAccountProfile();
    await AccountSession.instance.reloadProfile();
    final remember = await TokenStore.rememberMe();
    await TokenStore.clearSession(keepCachedEmail: remember);
    TokenStore.skipDevAutoLoginThisSession = true;
    AccountSession.instance.loggedIn.value = false;
    AccountSession.instance.email.value = remember
        ? await TokenStore.email()
        : null;
    AccountSession.instance.handle.value = remember
        ? await TokenStore.cachedHandle()
        : null;
  }

  /// Silent restore + developer auto-login. Never throws.
  Future<void> ensureStartupSession() async {
    if (const bool.fromEnvironment('FLUTTER_TEST')) return;
    try {
      await AccountSession.instance.restore();
      if (AccountSession.instance.loggedIn.value) {
        await _refreshStoredSession();
        unawaited(SoloSyncService.instance.retryOutbox());
        unawaited(_refreshCachedProfile());
        unawaited(JournalShareService.instance.flush());
        return;
      }
      if (await TokenStore.rememberMe()) {
        final restored = await _trySilentGoogleRestore();
        if (restored) {
          unawaited(SoloSyncService.instance.onLoggedIn());
          return;
        }
      }
      if (TokenStore.skipDevAutoLoginThisSession) return;
      if (!AppEnvironment.isTest) return;
      if (!await TokenStore.rememberMe()) return;
      await _loginOrRegisterDev();
      unawaited(SoloSyncService.instance.onLoggedIn());
    } catch (_) {}
  }

  /// Refresh access token from the persisted refresh token so cold starts
  /// keep a live session instead of looking signed-in with a dead JWT.
  Future<void> _refreshStoredSession() async {
    final refresh = await TokenStore.refreshToken();
    if (refresh == null || refresh.isEmpty) return;
    try {
      final response = await _client.post('/api/auth/refresh', {
        'refreshToken': refresh,
      });
      if (response.statusCode < 200 || response.statusCode >= 300) return;
      final data = decodeJsonMap(response.body);
      final access = data['accessToken']?.toString() ?? '';
      if (access.isEmpty) return;
      await TokenStore.save(
        accessToken: access,
        refreshToken: data['refreshToken']?.toString() ?? refresh,
        email: data['email']?.toString() ?? (await TokenStore.email() ?? ''),
      );
      AccountSession.instance.loggedIn.value = true;
      AccountSession.instance.email.value = await TokenStore.email();
    } catch (_) {}
  }

  /// When API tokens were lost but Google still has a silent session, reconnect.
  Future<bool> _trySilentGoogleRestore() async {
    if (!googleSignInSupported) return false;
    try {
      final account = await _google().signInSilently();
      if (account == null) return false;
      final auth = await account.authentication.timeout(
        AppEnvironment.apiTimeout,
      );
      final idToken = auth.idToken;
      if (idToken == null || idToken.isEmpty) return false;
      await _authPost(
        '/api/auth/google',
        {'idToken': idToken},
        fallbackEmail: account.email,
      );
      await TokenStore.setAccountProfile(
        provider: 'google',
        displayName: account.displayName,
        photoUrl: account.photoUrl,
      );
      await AccountSession.instance.reloadProfile();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _loginOrRegisterDev() async {
    try {
      await login(
        AppEnvironment.devAccountEmail,
        AppEnvironment.devAccountPassword,
      );
    } on ApiException catch (e) {
      if (e.statusCode != 401 && e.statusCode != 400) rethrow;
      try {
        await register(
          AppEnvironment.devAccountEmail,
          AppEnvironment.devAccountPassword,
        );
      } catch (_) {
        await login(
          AppEnvironment.devAccountEmail,
          AppEnvironment.devAccountPassword,
        );
      }
    }
  }

  Future<void> _refreshCachedProfile() async {
    try {
      final handle = await ProfileService.instance.fetchHandle();
      if (handle != null && handle.isNotEmpty) {
        await TokenStore.setCachedHandle(handle);
        AccountSession.instance.handle.value = handle;
      }
    } catch (_) {}
  }

  Future<void> _authPost(
    String path,
    Map<String, dynamic> body, {
    String? fallbackEmail,
  }) async {
    final response = await _client.post(path, body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final map = decodeJsonMap(response.body);
      final error = map['error']?.toString() ??
          (map['errors'] is List
              ? (map['errors'] as List).join(', ')
              : 'Auth failed');
      throw ApiException(
        error.isEmpty ? 'Auth failed' : error,
        statusCode: response.statusCode,
      );
    }
    final data = decodeJsonMap(response.body);
    await TokenStore.save(
      accessToken: data['accessToken']?.toString() ?? '',
      refreshToken: data['refreshToken']?.toString() ?? '',
      email: _firstNonEmpty([
        data['email']?.toString(),
        body['email']?.toString(),
        fallbackEmail,
      ]),
    );
    TokenStore.skipDevAutoLoginThisSession = false;
    AccountSession.instance.loggedIn.value = true;
    AccountSession.instance.email.value = await TokenStore.email();
    AccountSession.instance.rememberMe.value = await TokenStore.rememberMe();
    if (body.containsKey('password')) {
      await TokenStore.setAccountProfile(provider: 'email');
      await AccountSession.instance.reloadProfile();
    }
    unawaited(_refreshCachedProfile());
    unawaited(JournalShareService.instance.flush());
  }

  static String _firstNonEmpty(List<String?> values) {
    for (final v in values) {
      if (v != null && v.isNotEmpty) return v;
    }
    return '';
  }
}
