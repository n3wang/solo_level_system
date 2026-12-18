import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:solo_level_system/models/pomodoro_model.dart';
import 'package:solo_level_system/models/project_model.dart';
import 'package:solo_level_system/models/user_settings_model.dart';
import 'package:solo_level_system/services/auth_service.dart';
import 'package:solo_level_system/services/pomodoro_session_service.dart';
import 'package:solo_level_system/services/solo_sync_service.dart';
import 'package:solo_level_system/utils/dev_data.dart';
import 'package:solo_level_system/utils/journal_service.dart';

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
  static const _minutesPerSquare = 20;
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
  bool _applyingAccount = false;
  Completer<FocusmateSyncResult>? _inflight;
  final Map<String, String> _partnerNameCache = {};
  static const _partnerNamesFlag = 'focusmate_user_names';

  Future<void> restore() async {
    await applyFromAccount();
    if (!connected.value) {
      final key = await apiKey();
      connected.value =
          key != null && key.isNotEmpty && _flagBool(_connectedKey);
      displayName.value = _flagString(_nameKey);
    }
    final raw = _flagString(_lastSyncKey);
    lastSyncAt.value = raw == null ? null : DateTime.tryParse(raw);
    if (AccountSession.instance.loggedIn.value) {
      await migrateLocalLinkToAccount();
    }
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

  Future<String?> apiKey() async {
    try {
      final stored = await _secure.read(key: _keyStorage);
      if (stored != null && stored.isNotEmpty) return stored;
    } catch (_) {}
    final settings = _liveSettings();
    if (settings != null &&
        settings.focusmateLinkState == UserSettingsModel.focusmateLinkOn &&
        settings.focusmateApiKey.isNotEmpty) {
      return settings.focusmateApiKey;
    }
    return null;
  }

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
      await _writeAccountLink(linked: true, apiKey: key, displayName: name);
      return syncNow(initialWindow: true);
    } catch (e) {
      return FocusmateSyncResult(error: _friendlyError(e));
    }
  }

  Future<void> disconnect() async {
    await clearLocal();
    await _writeAccountLink(linked: false);
  }

  /// Drop the key on this device and blank local settings fields. User
  /// disconnect also writes an account tombstone via [disconnect].
  Future<void> clearLocal() async {
    try {
      await _secure.delete(key: _keyStorage);
    } catch (_) {}
    await _setFlag(_connectedKey, false);
    await _setFlag(_nameKey, null);
    await _setFlag(_lastSyncKey, null);
    connected.value = false;
    displayName.value = null;
    lastSyncAt.value = null;
    if (!_applyingAccount) {
      await _clearAccountFieldsLocally();
    }
  }

  /// Copy a device-only link into synced settings so the next account
  /// push carries it. No-op when already stored or nothing is connected.
  Future<void> migrateLocalLinkToAccount() async {
    if (!AccountSession.instance.loggedIn.value) return;
    final settings = _liveSettings();
    if (settings != null &&
        (settings.focusmateLinkState == UserSettingsModel.focusmateLinkOn ||
            settings.focusmateLinkState == UserSettingsModel.focusmateLinkOff)) {
      return;
    }
    final key = await apiKey();
    if (key == null || key.isEmpty || !connected.value) return;
    await _writeAccountLink(
      linked: true,
      apiKey: key,
      displayName: displayName.value,
    );
  }

  /// After Solo settings sync: adopt the account's Focusmate link (or the
  /// account's disconnect) on this device.
  Future<void> applyFromAccount() async {
    if (_applyingAccount) return;
    final settings = _liveSettings();
    if (settings == null) return;
    final state = settings.focusmateLinkState;
    if (state != UserSettingsModel.focusmateLinkOn &&
        state != UserSettingsModel.focusmateLinkOff) {
      return;
    }

    _applyingAccount = true;
    try {
      if (state == UserSettingsModel.focusmateLinkOff ||
          settings.focusmateApiKey.isEmpty) {
        if (connected.value || ((await apiKey())?.isNotEmpty ?? false)) {
          await clearLocal();
        }
        return;
      }

      final incoming = settings.focusmateApiKey;
      final current = await apiKey();
      final already =
          current == incoming && connected.value && _flagBool(_connectedKey);
      if (already) {
        if (settings.focusmateDisplayName.isNotEmpty &&
            displayName.value != settings.focusmateDisplayName) {
          displayName.value = settings.focusmateDisplayName;
          await _setFlag(_nameKey, settings.focusmateDisplayName);
        }
        return;
      }

      try {
        await _secure.write(key: _keyStorage, value: incoming);
      } catch (_) {}
      await _setFlag(_connectedKey, true);
      final name = settings.focusmateDisplayName.isNotEmpty
          ? settings.focusmateDisplayName
          : 'Focusmate';
      await _setFlag(_nameKey, name);
      connected.value = true;
      displayName.value = name;
      unawaited(syncSilently());
    } catch (_) {
    } finally {
      _applyingAccount = false;
    }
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
    // Manual Sync / Connect should wait on an in-flight background pass
    // instead of failing with "Already syncing".
    final existing = _inflight;
    if (existing != null) return existing.future;

    // Claim the slot before any await: two callers racing past the check
    // above would otherwise both import and write duplicate journal entries.
    final completer = Completer<FocusmateSyncResult>();
    _inflight = completer;
    syncing.value = true;
    FocusmateSyncResult result;
    try {
      final key = await apiKey();
      if (key == null || key.isEmpty || !connected.value) {
        result = const FocusmateSyncResult(error: 'Not connected');
      } else {
        result = await _syncBody(key: key, initialWindow: initialWindow);
      }
    } catch (e) {
      result = FocusmateSyncResult(error: _friendlyError(e));
    } finally {
      syncing.value = false;
      _inflight = null;
    }
    completer.complete(result);
    return result;
  }

  Future<FocusmateSyncResult> _syncBody({
    required String key,
    required bool initialWindow,
  }) async {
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

      if (!Hive.isBoxOpen('pomodoros')) {
        return const FocusmateSyncResult(error: 'Focus data is not ready yet');
      }

      final payload = await _getJson(
        '/sessions?start=${Uri.encodeQueryComponent(_isoUtc(start))}'
        '&end=${Uri.encodeQueryComponent(_isoUtc(end))}',
        key: key,
      );
    final rawSessions = payload['sessions'];
    final sessions = <Map<String, dynamic>>[];
    if (rawSessions is List) {
      for (final raw in rawSessions) {
        if (raw is Map) {
          sessions.add(raw.map((k, v) => MapEntry(k.toString(), v)));
        }
      }
    }
    // Oldest first so day ordinals stay stable if we ever tally progress.
    sessions.sort((a, b) {
      final aStart = DateTime.tryParse(a['startTime']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final bStart = DateTime.tryParse(b['startTime']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0);
      return aStart.compareTo(bStart);
    });

    var imported = 0;
    var skipped = 0;
    var partnersUpdated = 0;
    final box = Hive.box<PomodoroModel>('pomodoros');
    final knownIds = <String>{
      for (final p in box.values)
        if (p.clientId != null && p.clientId!.isNotEmpty) p.clientId!,
      ...box.keys.whereType<String>(),
    };

    for (final map in sessions) {
      final sessionId = map['sessionId']?.toString();
      if (sessionId == null || sessionId.isEmpty) continue;

      final users = map['users'];
      if (users is! List || users.isEmpty) {
        skipped++;
        continue;
      }
      final first = users.first;
      if (first is! Map) {
        skipped++;
        continue;
      }
      final caller = first.map((k, v) => MapEntry(k.toString(), v));
      if (caller['completed'] != true) {
        skipped++;
        continue;
      }

      final pomosExist = _alreadyImported(knownIds, sessionId);
      final existingJournal =
          JournalService.findByFocusmateSessionId(sessionId);
      final partnerIds = _partnerUserIds(users);
      ({List<String> names, bool complete})? partners;
      Future<({List<String> names, bool complete})> ensurePartners() async {
        return partners ??= await _resolvePartnerNames(key, partnerIds);
      }

      if (existingJournal != null &&
          existingJournal.isSession &&
          !JournalService.focusmatePartnersResolved(existingJournal)) {
        final resolved = await ensurePartners();
        if (resolved.complete || resolved.names.isNotEmpty) {
          await JournalService.setFocusmatePartners(
            existingJournal,
            names: resolved.names,
            ids: partnerIds,
            resolved: resolved.complete,
          );
          partnersUpdated++;
        }
      }
      if (pomosExist && existingJournal != null) {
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

      final title = _sessionTitle(map, caller);
      final project = _projectFromTitle(title);

      // One blue square per 20 minutes (60 min → 3). Leftover minutes
      // stay on the last square so totals still match the FM duration.
      if (!pomosExist) {
        final squareCount = _squareCount(minutes);
        final chunkMinutes = _chunkMinutes(minutes, squareCount);

        final recent =
            DateTime.now().difference(startTime) <= const Duration(hours: 3);
        final earn = recent && !initialWindow;

        for (var i = 0; i < squareCount; i++) {
          final clientId = 'focusmate:$sessionId:$i';
          final dayNumber = _dayCount(box, startTime) + 1;
          await PomodoroSessionService().recordCompletedSession(
            minutesSpent: chunkMinutes[i],
            dayPomodoroNumber: dayNumber,
            sessionStartTime:
                startTime.add(Duration(minutes: i * _minutesPerSquare)),
            project: project,
            source: PomodoroModel.sourceFocusmate,
            clientId: clientId,
            journalSource: 'focus',
            grantCardsAndPoints: earn && i == 0,
            recordUserProgress: earn && i == 0,
            pushCloud: false,
            writeJournal: false,
          );
          knownIds.add(clientId);
        }
      }

      if (existingJournal == null) {
        final resolved = await ensurePartners();
        final journalSession = await JournalService.addSessionCompleted(
          id: JournalService.focusmateJournalId(sessionId),
          minutes: minutes,
          projectName: project?.name,
          source: 'focus',
          accentColorHex: project?.color,
          createdAt: startTime,
          focusmateSessionId: sessionId,
          focusmateTitle: title,
          focusmatePartnerNames: resolved.names,
          focusmatePartnerIds: partnerIds,
          focusmatePartnersResolved: resolved.complete,
        );
        if (title != null && title.isNotEmpty) {
          await JournalService.addText(
            id: JournalService.focusmateJournalId(sessionId, task: true),
            text: '$title · $minutes min',
            source: 'focus',
            parentSessionId: journalSession.id,
            asTask: true,
            createdAt: startTime,
            focusmateSessionId: sessionId,
          );
        }
      }
      imported++;
    }

    if (imported > 0 || partnersUpdated > 0) {
      SoloSyncService.instance.schedulePush();
      unawaited(SoloSyncService.instance.syncNow());
      SoloSyncService.instance.revision.value++;
    }

    final now = DateTime.now().toUtc();
    await _setFlag(_lastSyncKey, now.toIso8601String());
    lastSyncAt.value = now;
    return FocusmateSyncResult(imported: imported, skipped: skipped);
  }
  static bool _alreadyImported(Set<String> knownIds, String sessionId) {
    final prefix = 'focusmate:$sessionId';
    return knownIds.contains(prefix) ||
        knownIds.any((id) => id == prefix || id.startsWith('$prefix:'));
  }

  /// Calling user is `users[0]`. Everyone after that is a colleague.
  static List<String> _partnerUserIds(List<dynamic> users) {
    final ids = <String>[];
    for (var i = 1; i < users.length; i++) {
      final raw = users[i];
      if (raw is! Map) continue;
      final id = raw['userId']?.toString().trim() ?? '';
      if (id.isNotEmpty) ids.add(id);
    }
    return ids;
  }

  /// `GET /users/:userId` is the public name. Session payloads only have ids.
  Future<({List<String> names, bool complete})> _resolvePartnerNames(
    String key,
    List<String> ids,
  ) async {
    if (ids.isEmpty) return (names: const <String>[], complete: true);
    final stored = _loadPartnerNameCache();
    final names = <String>[];
    var complete = true;
    var dirty = false;
    for (final id in ids) {
      final known = _partnerNameCache[id] ?? stored[id];
      if (known != null) {
        _partnerNameCache[id] = known;
        if (known.isNotEmpty) names.add(known);
        continue;
      }
      try {
        final payload = await _getJson(
          '/users/${Uri.encodeComponent(id)}',
          key: key,
        );
        final user = payload['user'];
        final name = user is Map ? (user['name']?.toString().trim() ?? '') : '';
        _partnerNameCache[id] = name;
        stored[id] = name;
        dirty = true;
        if (name.isNotEmpty) names.add(name);
      } catch (_) {
        complete = false;
      }
    }
    if (dirty) await _setFlag(_partnerNamesFlag, stored);
    return (names: names, complete: complete);
  }

  Map<String, String> _loadPartnerNameCache() {
    if (!Hive.isBoxOpen(_flagsBox)) return {};
    final raw = Hive.box(_flagsBox).get(_partnerNamesFlag);
    if (raw is! Map) return {};
    return {
      for (final entry in raw.entries)
        if (entry.key != null && entry.value is String)
          entry.key.toString(): entry.value as String,
    };
  }

  /// Session intention / "task" — Focusmate has no separate tasks API.
  static String? _sessionTitle(
    Map<String, dynamic> session,
    Map<String, dynamic> caller,
  ) {
    for (final raw in [
      session['title'],
      caller['sessionTitle'],
    ]) {
      final text = raw?.toString().trim();
      if (text != null && text.isNotEmpty) return text;
    }
    return null;
  }

  /// Title contains a project name — brackets optional.
  /// `ERPNext work 1`, `[ERPNext] work 1`, and `work ERPNext` all match.
  static ProjectModel? _projectFromTitle(String? title) {
    final raw = title?.trim();
    if (raw == null || raw.isEmpty) return null;
    if (!Hive.isBoxOpen('projects')) return null;
    final haystack = raw.toLowerCase();
    ProjectModel? best;
    for (final p in Hive.box<ProjectModel>('projects').values) {
      final name = p.name.trim();
      if (name.length < 2) continue;
      final needle = name.toLowerCase();
      if (!_titleMentionsProject(haystack, needle)) continue;
      if (best == null || name.length > best.name.length) best = p;
    }
    return best;
  }

  static bool _titleMentionsProject(String titleLower, String projectLower) {
    if (titleLower == projectLower) return true;
    if (titleLower.contains(projectLower)) return true;
    final escaped = RegExp.escape(projectLower);
    return RegExp(
      '(^|[^a-z0-9])$escaped([^a-z0-9]|\$)',
      caseSensitive: false,
    ).hasMatch(titleLower);
  }

  static int _squareCount(int minutes) {
    final n = minutes ~/ _minutesPerSquare;
    return n < 1 ? 1 : n;
  }

  static List<int> _chunkMinutes(int minutes, int squares) {
    if (squares <= 1) return [minutes];
    final chunks = List<int>.filled(squares, _minutesPerSquare);
    chunks[squares - 1] = minutes - (_minutesPerSquare * (squares - 1));
    if (chunks.last < 1) chunks[squares - 1] = _minutesPerSquare;
    return chunks;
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

  static String _isoUtc(DateTime value) {
    final utc = value.toUtc();
    final raw = utc.toIso8601String();
    return raw.endsWith('Z') ? raw : '${raw}Z';
  }

  String _friendlyError(Object e) {
    final text = e.toString();
    if (text.contains('401') || text.contains('403')) {
      return 'Invalid Focusmate API key';
    }
    if (text.contains('429')) {
      return 'Focusmate is busy — try again in a minute';
    }
    if (text.contains('SocketException') ||
        text.contains('Timeout') ||
        text.contains('Failed host lookup')) {
      return 'Could not reach Focusmate';
    }
    if (text.contains('HiveError')) {
      return 'Could not save Focusmate sessions';
    }
    return 'Focusmate error';
  }

  UserSettingsModel? _liveSettings() {
    if (!Hive.isBoxOpen('userSettings')) return null;
    return Hive.box<UserSettingsModel>('userSettings').get('settings');
  }

  Future<void> _writeAccountLink({
    required bool linked,
    String? apiKey,
    String? displayName,
  }) async {
    if (_applyingAccount) return;
    if (!Hive.isBoxOpen('userSettings')) return;
    final box = Hive.box<UserSettingsModel>('userSettings');
    final settings = box.get('settings') ?? UserSettingsModel();
    settings.focusmateLinkState = linked
        ? UserSettingsModel.focusmateLinkOn
        : UserSettingsModel.focusmateLinkOff;
    settings.focusmateApiKey = linked ? (apiKey ?? '') : '';
    settings.focusmateDisplayName = linked ? (displayName ?? '') : '';
    if (settings.isInBox) {
      await settings.save();
    } else {
      await box.put('settings', settings);
    }
    if (AccountSession.instance.loggedIn.value) {
      SoloSyncService.instance.schedulePush();
    }
  }

  Future<void> _clearAccountFieldsLocally() async {
    if (!Hive.isBoxOpen('userSettings')) return;
    final box = Hive.box<UserSettingsModel>('userSettings');
    final settings = box.get('settings');
    if (settings == null) return;
    if (settings.focusmateApiKey.isEmpty &&
        settings.focusmateDisplayName.isEmpty &&
        settings.focusmateLinkState.isEmpty) {
      return;
    }
    settings.focusmateApiKey = '';
    settings.focusmateDisplayName = '';
    settings.focusmateLinkState = '';
    if (settings.isInBox) {
      await settings.save();
    } else {
      await box.put('settings', settings);
    }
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
