import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_flutter/hive_flutter.dart';

class TokenStore {
  static const _accessKey = 'solo_access_token';
  static const _refreshKey = 'solo_refresh_token';
  static const _emailKey = 'solo_email';
  static const _handleKey = 'solo_handle';
  static const _rememberKey = 'solo_remember_me';
  static const _providerKey = 'solo_auth_provider';
  static const _nameKey = 'solo_display_name';
  static const _photoKey = 'solo_photo_url';
  static const _hiveBox = 'account_session';

  /// Encrypted SharedPreferences on Android; DPAPI / keychain elsewhere.
  static const _secure = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static String? _memAccess;
  static String? _memRefresh;
  static String? _memEmail;
  static bool skipDevAutoLoginThisSession = false;

  static Future<void> save({
    required String accessToken,
    required String refreshToken,
    required String email,
  }) async {
    _memAccess = accessToken;
    _memRefresh = refreshToken;
    _memEmail = email;
    skipDevAutoLoginThisSession = false;
    final remember = await rememberMe();
    if (!remember) {
      await _deletePersistedTokens();
      return;
    }
    // Pin the preference so cold starts keep restoring this device session.
    final box = await _box();
    await box.put(_rememberKey, 'true');
    await _writePersisted(_accessKey, accessToken);
    await _writePersisted(_refreshKey, refreshToken);
    await _writePersisted(_emailKey, email);
  }

  static Future<String?> accessToken() async {
    if (_memAccess != null && _memAccess!.isNotEmpty) return _memAccess;
    if (!await rememberMe()) return null;
    final value = await _read(_accessKey);
    if (value != null && value.isNotEmpty) _memAccess = value;
    return value;
  }

  static Future<String?> refreshToken() async {
    if (_memRefresh != null && _memRefresh!.isNotEmpty) return _memRefresh;
    if (!await rememberMe()) return null;
    final value = await _read(_refreshKey);
    if (value != null && value.isNotEmpty) _memRefresh = value;
    return value;
  }

  static Future<String?> email() async {
    if (_memEmail != null && _memEmail!.isNotEmpty) return _memEmail;
    final value = await _read(_emailKey);
    if (value != null && value.isNotEmpty) _memEmail = value;
    return value;
  }

  static Future<String?> cachedHandle() async {
    return _read(_handleKey);
  }

  static Future<void> setCachedHandle(String handle) async {
    await _writePersisted(_handleKey, handle);
  }

  /// How the current session signed in ('google' / 'email') plus the
  /// Google display name and photo. Not secret; shown in Settings → Integrations.
  static Future<Map<String, String>> accountProfile() async {
    final out = <String, String>{};
    for (final key in const [_providerKey, _nameKey, _photoKey]) {
      final value = await _hiveRead(key);
      if (value != null && value.isNotEmpty) out[key] = value;
    }
    return {
      'provider': out[_providerKey] ?? '',
      'displayName': out[_nameKey] ?? '',
      'photoUrl': out[_photoKey] ?? '',
    };
  }

  static Future<void> setAccountProfile({
    required String provider,
    String? displayName,
    String? photoUrl,
  }) async {
    final box = await _box();
    await box.put(_providerKey, provider);
    await box.put(_nameKey, displayName ?? '');
    await box.put(_photoKey, photoUrl ?? '');
  }

  static Future<void> clearAccountProfile() async {
    final box = await _box();
    await box.delete(_providerKey);
    await box.delete(_nameKey);
    await box.delete(_photoKey);
  }

  /// Default on: missing key means remember this device.
  static Future<bool> rememberMe() async {
    final raw = await _hiveRead(_rememberKey);
    if (raw == null) return true;
    return raw == 'true' || raw == '1';
  }

  static Future<void> setRememberMe(bool value) async {
    final box = await _box();
    await box.put(_rememberKey, value ? 'true' : 'false');
    if (!value) {
      await _deletePersistedTokens();
    } else if (_memAccess != null &&
        _memAccess!.isNotEmpty &&
        _memRefresh != null &&
        _memRefresh!.isNotEmpty) {
      await save(
        accessToken: _memAccess!,
        refreshToken: _memRefresh!,
        email: _memEmail ?? '',
      );
    }
  }

  /// Secure storage first, then Hive fallback (same keys dual-written on save).
  static Future<String?> _read(String key) async {
    if (!kIsWeb) {
      try {
        final value = await _secure.read(key: key);
        if (value != null && value.isNotEmpty) return value;
      } catch (_) {}
    }
    return _hiveRead(key);
  }

  /// Always mirror into Hive so a flaky secure store cannot drop the session
  /// on the next cold start. Prefer encrypted secure storage when available.
  static Future<void> _writePersisted(String key, String value) async {
    if (!kIsWeb) {
      try {
        await _secure.write(key: key, value: value);
      } catch (_) {}
    }
    final box = await _box();
    await box.put(key, value);
  }

  static Future<void> _deletePersistedTokens() async {
    if (!kIsWeb) {
      try {
        await _secure.delete(key: _accessKey);
        await _secure.delete(key: _refreshKey);
      } catch (_) {}
    }
    final box = await _box();
    await box.delete(_accessKey);
    await box.delete(_refreshKey);
  }

  static Future<void> clearSession({bool keepCachedEmail = false}) async {
    _memAccess = null;
    _memRefresh = null;
    if (!keepCachedEmail) {
      _memEmail = null;
    }
    await _deletePersistedTokens();
    if (!keepCachedEmail) {
      if (!kIsWeb) {
        try {
          await _secure.delete(key: _emailKey);
          await _secure.delete(key: _handleKey);
        } catch (_) {}
      }
      final box = await _box();
      await box.delete(_emailKey);
      await box.delete(_handleKey);
    }
  }

  static Future<void> clear() async {
    await clearSession(keepCachedEmail: false);
    final box = await _box();
    await box.clear();
  }

  /// Test / logout helper: drop in-memory tokens without touching disk.
  @visibleForTesting
  static void clearMemory() {
    _memAccess = null;
    _memRefresh = null;
    _memEmail = null;
  }

  static Future<Box> _box() async {
    if (!Hive.isBoxOpen(_hiveBox)) {
      return Hive.openBox(_hiveBox);
    }
    return Hive.box(_hiveBox);
  }

  static Future<String?> _hiveRead(String key) async {
    try {
      final box = await _box();
      final value = box.get(key);
      return value?.toString();
    } catch (_) {
      return null;
    }
  }
}

String jsonBody(Map<String, dynamic> map) => jsonEncode(map);
