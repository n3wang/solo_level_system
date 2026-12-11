import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:hive_flutter/hive_flutter.dart';

import '../models/journal_entry_model.dart';
import '../utils/journal_service.dart';
import 'api_client.dart';
import 'auth_service.dart';

/// Publishes journal entries marked "Friends" to `/api/journal/posts`.
///
/// Offline-first: the local entry is always saved first and never depends on
/// the upload. Each publish/unpublish is queued in an untyped Hive outbox
/// keyed by entry id (so a later delete supersedes a pending publish) and
/// flushed whenever we get a chance — after queueing, on startup, on login,
/// when the Friends tab loads. Never throws.
class JournalShareService {
  JournalShareService._({ApiClient? client}) : _client = client ?? ApiClient();

  static final JournalShareService instance = JournalShareService._();

  static const _outboxBox = 'journalShare_outbox';
  static const publishedAtKey = 'publishedAt';

  final ApiClient _client;
  bool _flushing = false;

  Future<void> enqueuePublish(JournalEntryModel entry) async {
    final box = await _outbox();
    await box.put(entry.id, {'op': 'publish'});
    unawaited(flush());
  }

  Future<void> enqueueUnpublish(String entryId) async {
    final box = await _outbox();
    await box.put(entryId, {'op': 'delete'});
    unawaited(flush());
  }

  /// True while a publish for [entryId] is still waiting to upload.
  bool isPending(String entryId) {
    if (!Hive.isBoxOpen(_outboxBox)) return false;
    final op = Hive.box(_outboxBox).get(entryId);
    return op is Map && op['op'] == 'publish';
  }

  Future<void> flush() async {
    if (_flushing || !AccountSession.instance.loggedIn.value) return;
    _flushing = true;
    try {
      final box = await _outbox();
      for (final key in box.keys.toList()) {
        final op = box.get(key);
        final entryId = key.toString();
        if (op is! Map) {
          await box.delete(key);
          continue;
        }
        final outcome = op['op'] == 'delete'
            ? await _unpublish(entryId)
            : await _publish(entryId);
        if (outcome == _Outcome.retryLater) break; // offline / auth — stop.
        await box.delete(key);
      }
    } catch (_) {
      // Leave remaining ops queued.
    } finally {
      _flushing = false;
    }
  }

  Future<_Outcome> _publish(String entryId) async {
    final entry = _findEntry(entryId);
    if (entry == null) return _Outcome.done;

    String? mediaBase64;
    String? contentType;
    if (entry.isImage || entry.isAudio) {
      final path = entry.mediaPath;
      if (kIsWeb || path == null || path.isEmpty) return _Outcome.done;
      final file = File(path);
      if (!await file.exists()) return _Outcome.done;
      mediaBase64 = base64Encode(await file.readAsBytes());
      contentType = _contentTypeFor(path, isAudio: entry.isAudio);
    } else if ((entry.text ?? '').trim().isEmpty) {
      return _Outcome.done;
    }

    try {
      final response = await _client.post('/api/journal/posts', {
        'clientId': entry.id,
        'type': entry.type,
        if (entry.text != null) 'text': entry.text,
        'createdAt': entry.createdAt.toUtc().toIso8601String(),
        if (entry.durationMs != null) 'durationMs': entry.durationMs,
        if (mediaBase64 != null) 'mediaBase64': mediaBase64,
        if (contentType != null) 'mediaContentType': contentType,
      });
      if (response.statusCode >= 200 && response.statusCode < 300) {
        entry.metadata = {
          ...entry.metadata,
          publishedAtKey: DateTime.now().toIso8601String(),
        };
        if (entry.isInBox) await entry.save();
        return _Outcome.done;
      }
      // 4xx other than auth: the server will never accept it — drop.
      if (response.statusCode >= 400 &&
          response.statusCode < 500 &&
          response.statusCode != 401 &&
          response.statusCode != 403) {
        return _Outcome.done;
      }
      return _Outcome.retryLater;
    } catch (_) {
      return _Outcome.retryLater;
    }
  }

  Future<_Outcome> _unpublish(String entryId) async {
    try {
      final response = await _client.delete(
        '/api/journal/posts/${Uri.encodeComponent(entryId)}',
      );
      return response.statusCode >= 200 && response.statusCode < 300
          ? _Outcome.done
          : _Outcome.retryLater;
    } catch (_) {
      return _Outcome.retryLater;
    }
  }

  JournalEntryModel? _findEntry(String entryId) {
    if (!Hive.isBoxOpen(JournalService.boxName)) return null;
    for (final e in Hive.box<JournalEntryModel>(JournalService.boxName).values) {
      if (e.id == entryId) return e;
    }
    return null;
  }

  static String _contentTypeFor(String path, {required bool isAudio}) {
    final ext = path.split('.').last.toLowerCase();
    return switch (ext) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      'heic' => 'image/heic',
      'm4a' || 'mp4' => 'audio/mp4',
      'aac' => 'audio/aac',
      'mp3' => 'audio/mpeg',
      'wav' => 'audio/wav',
      'ogg' || 'opus' => 'audio/ogg',
      _ => isAudio ? 'audio/mp4' : 'image/jpeg',
    };
  }

  Future<Box> _outbox() async {
    if (!Hive.isBoxOpen(_outboxBox)) {
      return Hive.openBox(_outboxBox);
    }
    return Hive.box(_outboxBox);
  }
}

enum _Outcome { done, retryLater }
