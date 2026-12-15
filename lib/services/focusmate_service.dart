import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:solo_level_system/models/pomodoro_model.dart';
import 'package:solo_level_system/services/pomodoro_session_service.dart';
import 'package:solo_level_system/services/solo_sync_service.dart';
import 'package:solo_level_system/utils/dev_data.dart';

/// Result of a Focusmate sync pass.
class FocusmateSyncResult {
  const FocusmateSyncResult({
    this.imported = 0,
    this.skipped = 0,
    this.error,
  });

  final int imported;
  final int skipped;
  final String? error;

  bool get ok => error == null;
}

/// Focusmate public API (https://apidocs.focusmate.com/) — personal API key.
///
/// Imports completed sessions as local pomodoros (`source: focusmate`), creates
/// journal session notes, and dedupes by `clientId = focusmate:<sessionId>`.
class FocusmateService {
  FocusmateService._();
  static final FocusmateService instance = FocusmateService._();

  static const _apiBase = 'https://api.focusmate.com/v1';
  static const _keyStorage = 'focusmate_api_key';
  static const _flagsBox = 'app_init_flags';
  static const _connectedKey = 'focusmate_connected';
  static const _nameKey = 'focusmate_display_name';
  static const _lastSyncKey = 'focusmate_last_sync_iso';
  static const _initialImportDays = 30;
  static const syncInterval = Duration(minutes: 10);

  static const _secure = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  final ValueNotifier<bool> connected = ValueNotifier(false);
  final ValueNotifier<String?> displayName = ValueNotifier(null);
  final ValueNotifier<DateTime?> lastSyncAt = ValueNotifier(null);
  final ValueNotifier<bool> syncing = ValueNotifier(false);

  Timer? _periodic;
  bool _started = false;

  Future<void> restore() async {
    final key = await apiKey();
    connected.value = key != null && key.isNotEmpty && _flagBool(_connectedKey);
    displayName.value = _flagString(_nameKey);
    final raw = _flagString(_lastSyncKey);
    lastSyncAt.value = raw == null ? null : DateTime.tryParse(raw);
  }

  /// Call once after Hive is open: restore state, sync if connected, then
  /// poll every [syncInterval] while the app is alive.
  Future<void> startBackgroundSync() async {
    if (_started) return;
    _started = true;
    await restore();
    if (connected.value) {
      unawaited(syncSilently());
    }
    _periodic?.cancel();
    _periodic = Timer.periodic(syncInterval, (_) {
      unawaited(syncSilently());
    });
  }

  void dispose() {
    _periodic?.cancel();
    _periodic = null;
    _started = false;
  }

  Future<String?> apiKey() => _secure.read(key: _keyStorage);

  Future<FocusmateSyncResult> connect(String rawKey) async {
    final key = rawKey.trim();
    if (key.isEmpty) {
      return const FocusmateSyncResult(error: 'Paste your Focusmate API key');
    }
    try {
      final me = await _getJson('/me', key: key);
      final user = me['user'];
      final name = user is Map
          ? (user['name']?.toString() ?? user['email']?.toString() ?? 'Focusmate')
          : 'Focusmate';
      await _secure.write(key: _keyStorage, value: key);
      await _setFlag(_connectedKey, true);
      await _setFlag(_nameKey, name);
      connected.value = true;
      displayName.value = name;
      return syncNow(initialWindow: true);
    } catch (e) {
      return FocusmateSyncResult(error: _friendlyError(e));
    }
  }

  Future<void> disconnect() async {
    await _secure.delete(key: _keyStorage);
    await _setFlag(_connectedKey, false);
    await _setFlag(_nameKey, null);
    connected.value = false;
    displayName.value = null;
  }

  /// Quiet background sync — no-op when disconnected or already syncing.
  Future<FocusmateSyncResult> syncSilently() async {
    if (!connected.value) {
      return const FocusmateSyncResult(error: 'Not connected');
    }
    return syncNow(initialWindow: false);
  }

  /// Import completed Focusmate sessions.
  ///
  /// [initialWindow]: last 30 days from now. Otherwise from last sync (or 30
  /// days if never synced), through now.
  Future<FocusmateSyncResult> syncNow({bool initialWindow = false}) async {
    if (syncing.value) {
      return const FocusmateSyncResult(error: 'Already syncing');
    }
    final key = await apiKey();
    if (key == null || key.isEmpty || !connected.value) {
      return const FocusmateSyncResult(error: 'Not connected');
    }

    syncing.value = true;
    try {
      final end = DateTime.now().toUtc();
      DateTime start;
      if (initialWindow || lastSyncAt.value == null) {
        start = end.subtract(const Duration(days: _initialImportDays));
      } else {
        // Overlap a little so we don't miss sessions that completed around
        // the previous watermark.
        start = lastSyncAt.value!.toUtc().subtract(const Duration(hours: 2));
        final floor = end.subtract(const Duration(days: _initialImportDays));
        if (start.isBefore(floor)) start = floor;
      }

      final payload = await _getJson(
        '/sessions?start=${Uri.encodeQueryComponent(start.toIso8601String())}'
        '&end=${Uri.encodeQueryComponent(end.toIso8601String())}',
        key: key,
      );
      final rawSessions = payload['sessions'];
      final sessions = rawSessions is List ? rawSessions : const [];

      var imported = 0;
      var skipped = 0;
      final box = Hive.box<PomodoroModel>('pomodoros');

      for (final raw in sessions) {
        if (raw is! Map) continue;
        final map = raw.map((k, v) => MapEntry(k.toString(), v));
        final sessionId = map['sessionId']?.toString();
        if (sessionId == null || sessionId.isEmpty) continue;

        final users = map['users'];
        if (users is! List || users.isEmpty) continue;
        final first = users.first;
        if (first is! Map) continue;
        final caller = first.map((k, v) => MapEntry(k.toString(), v));
        if (caller['completed'] != true) {
          skipped++;
          continue;
        }

        final clientId = 'focusmate:$sessionId';
        if (box.containsKey(clientId) ||
            box.values.any((p) => p.clientId == clientId)) {
          skipped++;
          continue;
        }

        final startTime =
            DateTime.tryParse(map['startTime']?.toString() ?? '')?.toLocal() ??
            DateTime.now();
        final durationMs = map['duration'] is num
            ? (map['duration'] as num).toInt()
            : int.tryParse('${map['duration']}') ?? 0;
        var minutes = (durationMs / 60000).round();
        if (minutes < 1) minutes = 25;

        final dayNumber = _dayCount(box, startTime) + 1;
        // Historical backfill: track + journal, no card dump. Recent sessions
        // (ended in the last 3h) earn like a normal focus finish.
        final recent = DateTime.now().difference(startTime) <=
            const Duration(hours: 3);
        await PomodoroSessionService().recordCompletedSession(
          minutesSpent: minutes,
          dayPomodoroNumber: dayNumber,
          sessionStartTime: startTime,
          source: PomodoroModel.sourceFocusmate,
          clientId: clientId,
          journalSource: 'focus',
          grantCardsAndPoints: recent && !initialWindow,
        );
        imported++;
      }

      final now = DateTime.now().toUtc();
      await _setFlag(_lastSyncKey, now.toIso8601String());
      lastSyncAt.value = now;
      // Refresh timer squares / today counts without waiting on cloud pull.
      if (imported > 0) SoloSyncService.instance.revision.value++;
      return FocusmateSyncResult(imported: imported, skipped: skipped);
    } catch (e) {
      return FocusmateSyncResult(error: _friendlyError(e));
    } finally {
      syncing.value = false;
    }
  }

  int _dayCount(Box<PomodoroModel> box, DateTime day) {
    return box.values.where((session) {
      if (!DevData.keepVisible(projectId: session.project_id)) return false;
      final start = session.startTime.toLocal();
      return start.year == day.year &&
          start.month == day.month &&
          start.day == day.day;
    }).length;
  }

  Future<Map<String, dynamic>> _getJson(
    String path, {
    required String key,
  }) async {
    final uri = Uri.parse('$_apiBase$path');
    final response = await http
        .get(uri, headers: {'X-API-KEY': key, 'Accept': 'application/json'})
        .timeout(const Duration(seconds: 20));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('Focusmate HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) {
      return decoded.map((k, v) => MapEntry(k.toString(), v));
    }
    return <String, dynamic>{};
  }

  String _friendlyError(Object e) {
    final text = e.toString();
    if (text.contains('401') || text.contains('403')) {
      return 'Invalid Focusmate API key';
    }
    if (text.contains('SocketException') || text.contains('Timeout')) {
      return 'Could not reach Focusmate';
    }
    return 'Focusmate error';
  }

  Future<Box> _flags() async {
    if (!Hive.isBoxOpen(_flagsBox)) {
      return Hive.openBox(_flagsBox);
    }
    return Hive.box(_flagsBox);
  }

  bool _flagBool(String key) {
    if (!Hive.isBoxOpen(_flagsBox)) return false;
    return Hive.box(_flagsBox).get(key, defaultValue: false) == true;
  }

  String? _flagString(String key) {
    if (!Hive.isBoxOpen(_flagsBox)) return null;
    final v = Hive.box(_flagsBox).get(key);
    if (v is String && v.isNotEmpty) return v;
    return null;
  }

  Future<void> _setFlag(String key, Object? value) async {
    final box = await _flags();
    if (value == null) {
      await box.delete(key);
    } else {
      await box.put(key, value);
    }
  }
}
