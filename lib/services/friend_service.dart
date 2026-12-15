import 'dart:async';
import 'dart:io';

import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'api_client.dart';
import 'guild_service.dart' show decodeJsonList;

class FriendActionResult {
  FriendActionResult({this.data, this.error});

  final Map<String, dynamic>? data;
  final String? error;

  bool get success => error == null;
}

class FriendInvite {
  FriendInvite({required this.code});

  final String code;
}

/// Bare friend code. A pasted invite URL keeps only its last path segment.
String normalizeFriendCode(String raw) {
  var value = raw.trim();
  if (value.isEmpty) return value;
  final uri = Uri.tryParse(value);
  if (uri != null && uri.hasScheme && uri.pathSegments.isNotEmpty) {
    value = uri.pathSegments.last;
  } else {
    final slash = value.lastIndexOf('/');
    if (slash >= 0 && slash < value.length - 1) {
      value = value.substring(slash + 1);
    }
  }
  final query = value.indexOf('?');
  if (query >= 0) value = value.substring(0, query);
  return value.trim();
}

/// Wraps `/api/friends/*` — a 1:1 friends graph (instant mutual add via a
/// friend code or QR). Patterned on [GuildService]: adding/removing needs
/// connectivity, while the friend list and friend detail are cached in an
/// untyped Hive box so the screens still render the last-known state offline.
class FriendService {
  FriendService({ApiClient? client}) : _client = client ?? ApiClient();

  static final FriendService instance = FriendService();

  final ApiClient _client;
  static const _cacheBox = 'friend_cache';
  static const _listKey = '__mine__';
  static const _inviteKey = '__invite__';

  Future<List<Map<String, dynamic>>> fetchMine() async {
    try {
      final response = await _client.get('/api/friends/mine');
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final list = decodeJsonList(response.body);
        final box = await _cache();
        await box.put(_listKey, list);
        return list;
      }
    } catch (_) {}
    final box = await _cache();
    final cached = box.get(_listKey);
    if (cached is List) {
      return cached
          .whereType<Map>()
          .map((e) => _stringKeys(e))
          .toList();
    }
    return const [];
  }

  Future<FriendInvite?> fetchInvite() => _inviteFrom('GET', '/api/friends/invite');

  Future<FriendInvite?> resetInvite() => _inviteFrom('POST', '/api/friends/invite/reset');

  Future<FriendInvite?> _inviteFrom(String method, String path) async {
    final box = await _cache();
    try {
      final response = method == 'GET'
          ? await _client.get(path)
          : await _client.post(path);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final code = decodeJsonMap(response.body)['code']?.toString();
        if (code != null && code.isNotEmpty) {
          await box.put(_inviteKey, code);
          return FriendInvite(code: code);
        }
      }
    } catch (_) {}
    // A reset must not fall back to the old (now invalid) code.
    if (method != 'GET') return null;
    final cached = box.get(_inviteKey);
    return cached is String && cached.isNotEmpty ? FriendInvite(code: cached) : null;
  }

  /// [codeOrLink] may be a bare friend code or an older invite link.
  Future<FriendActionResult> join(String codeOrLink) async {
    final code = normalizeFriendCode(codeOrLink);
    if (code.isEmpty) {
      return FriendActionResult(error: 'Enter a friend code.');
    }
    try {
      final response = await _client.post('/api/friends/join', {
        'code': code,
      });
      return _resultFrom(response);
    } catch (_) {
      return FriendActionResult(error: 'No connection to server.');
    }
  }

  Future<Map<String, dynamic>?> fetchDetail(String friendUserId) async {
    final box = await _cache();
    try {
      final response = await _client.get('/api/friends/${Uri.encodeComponent(friendUserId)}');
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final data = decodeJsonMap(response.body);
        await box.put(friendUserId, data);
        return data;
      }
      if (response.statusCode == 404) {
        await box.delete(friendUserId);
        return null;
      }
    } catch (_) {}
    final cached = box.get(friendUserId);
    return cached is Map ? _stringKeys(cached) : null;
  }

  /// Sharing flags I control toward each friend, as the server names them.
  /// Adding a new kind of sharing = a server field + an entry here (and a
  /// column in FriendSharingTable).
  static const sharingFields = [
    'shareFocusSessions',
    'shareWorkoutSessions',
    'shareJournal',
    'shareProjectNames',
  ];

  /// Updates what I share with one friend. Only the flags passed change.
  Future<bool> updateSharing(
    String friendUserId, {
    bool? shareFocusSessions,
    bool? shareWorkoutSessions,
    bool? shareJournal,
    bool? shareProjectNames,
  }) =>
      updateSharingFields(friendUserId, {
        if (shareFocusSessions != null) 'shareFocusSessions': shareFocusSessions,
        if (shareWorkoutSessions != null) 'shareWorkoutSessions': shareWorkoutSessions,
        if (shareJournal != null) 'shareJournal': shareJournal,
        if (shareProjectNames != null) 'shareProjectNames': shareProjectNames,
      });

  /// Partial update for one friend, keyed by [sharingFields] names.
  Future<bool> updateSharingFields(
    String friendUserId,
    Map<String, bool> changes,
  ) async {
    if (changes.isEmpty) return true;
    try {
      final response = await _client.put(
        '/api/friends/${Uri.encodeComponent(friendUserId)}/sharing',
        changes,
      );
      final ok = response.statusCode >= 200 && response.statusCode < 300;
      if (ok) await _patchCachedSharing({friendUserId}, changes);
      return ok;
    } catch (_) {
      return false;
    }
  }

  /// Same change for every friend, or for [friendUserIds] only.
  Future<bool> updateSharingForAll(
    Map<String, bool> changes, {
    List<String>? friendUserIds,
  }) async {
    if (changes.isEmpty) return true;
    try {
      final response = await _client.put('/api/friends/sharing', {
        ...changes,
        if (friendUserIds != null) 'friendUserIds': friendUserIds,
      });
      final ok = response.statusCode >= 200 && response.statusCode < 300;
      if (ok) await _patchCachedSharing(friendUserIds?.toSet(), changes);
      return ok;
    } catch (_) {
      return false;
    }
  }

  /// Keeps the cached friend list and details in step with a sharing change,
  /// so screens show the new values offline. [ids] null means everyone.
  Future<void> _patchCachedSharing(Set<String>? ids, Map<String, bool> changes) async {
    final box = await _cache();
    Map<String, dynamic> patch(Map<String, dynamic> friend) {
      final current = friend['mySharing'];
      return {
        ...friend,
        'mySharing': {
          if (current is Map) ...current.map((k, v) => MapEntry(k.toString(), v)),
          ...changes,
        },
      };
    }

    final cached = box.get(_listKey);
    if (cached is List) {
      await box.put(_listKey, [
        for (final raw in cached.whereType<Map>())
          () {
            final friend = _stringKeys(raw);
            final id = friend['userId']?.toString();
            return ids == null || ids.contains(id) ? patch(friend) : friend;
          }(),
      ]);
    }
    final detailIds = ids ??
        box.keys
            .whereType<String>()
            .where((k) => !k.startsWith('__') && !k.contains(':'))
            .toList();
    for (final id in detailIds) {
      final detail = box.get(id);
      if (detail is Map) await box.put(id, patch(_stringKeys(detail)));
    }
  }

  /// The friend's journal entries shared with friends (newest first).
  /// Cached so the list still shows offline.
  Future<List<Map<String, dynamic>>> fetchJournal(String friendUserId) async {
    final box = await _cache();
    final key = 'journal:$friendUserId';
    try {
      final response = await _client.get(
        '/api/friends/${Uri.encodeComponent(friendUserId)}/journal?limit=50',
      );
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final list = decodeJsonList(response.body);
        await box.put(key, list);
        return list;
      }
    } catch (_) {}
    final cached = box.get(key);
    if (cached is List) {
      return cached.whereType<Map>().map(_stringKeys).toList();
    }
    return const [];
  }

  /// Local file for a shared photo/clip, downloaded once and reused offline.
  /// Returns null if it isn't cached and can't be fetched right now.
  Future<String?> mediaFile(
    String friendUserId,
    String postId, {
    String? contentType,
  }) async {
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/friend_media',
    );
    final ext = _extFor(contentType);
    final file = File('${dir.path}/$postId$ext');
    if (await file.exists() && await file.length() > 0) return file.path;
    try {
      final response = await _client.get(
        '/api/friends/${Uri.encodeComponent(friendUserId)}/journal/$postId/media',
      );
      if (response.statusCode < 200 || response.statusCode >= 300) return null;
      await dir.create(recursive: true);
      await file.writeAsBytes(response.bodyBytes, flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  static String _extFor(String? contentType) => switch (contentType) {
        'image/png' => '.png',
        'image/webp' => '.webp',
        'image/gif' => '.gif',
        'image/heic' => '.heic',
        'audio/mp4' => '.m4a',
        'audio/aac' => '.aac',
        'audio/mpeg' => '.mp3',
        'audio/wav' => '.wav',
        'audio/ogg' => '.ogg',
        _ => (contentType ?? '').startsWith('audio/') ? '.m4a' : '.jpg',
      };

  Future<bool> remove(String friendUserId) async {
    try {
      final response = await _client.delete('/api/friends/${Uri.encodeComponent(friendUserId)}');
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final box = await _cache();
        await box.delete(friendUserId);
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  FriendActionResult _resultFrom(http.Response response) {
    final body = decodeJsonMap(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return FriendActionResult(
        error: body['error']?.toString() ?? 'Something went wrong.',
      );
    }
    return FriendActionResult(data: body);
  }

  static Map<String, dynamic> _stringKeys(Map map) =>
      map.map((k, v) => MapEntry(k.toString(), v));

  Future<Box> _cache() async {
    if (!Hive.isBoxOpen(_cacheBox)) {
      return Hive.openBox(_cacheBox);
    }
    return Hive.box(_cacheBox);
  }
}
