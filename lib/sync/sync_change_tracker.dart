import 'package:hive/hive.dart';

import 'sync_hash.dart';

/// How a collection's records resolve conflicts on the server.
///
/// - [record]: the newer `updatedAt` wins the whole record (sessions, journal).
/// - [field]: every field carries its own stamp in `fieldUpdatedAt`, so
///   concurrent edits to different fields both survive (settings, projects).
enum SyncGranularity { record, field }

/// Key/value storage for sync metadata. Hive in the app, a map in tests.
abstract class SyncMetaStore {
  Map<String, dynamic>? read(String key);
  Future<void> write(String key, Map<String, dynamic> value);
  Iterable<String> get keys;
  Future<void> clear();
}

class HiveSyncMetaStore implements SyncMetaStore {
  HiveSyncMetaStore(this._box);

  static const boxName = 'soloSync_meta';

  static Future<HiveSyncMetaStore> open() async {
    final box = Hive.isBoxOpen(boxName)
        ? Hive.box(boxName)
        : await Hive.openBox(boxName);
    return HiveSyncMetaStore(box);
  }

  final Box _box;

  @override
  Map<String, dynamic>? read(String key) {
    final raw = _box.get(key);
    if (raw is! Map) return null;
    return _deepStringKeys(raw);
  }

  @override
  Future<void> write(String key, Map<String, dynamic> value) =>
      _box.put(key, value);

  @override
  Iterable<String> get keys => _box.keys.map((k) => k.toString());

  @override
  Future<void> clear() => _box.clear();

  static Map<String, dynamic> _deepStringKeys(Map raw) => raw.map(
        (k, v) => MapEntry(k.toString(), v is Map ? _deepStringKeys(v) : v),
      );
}

class MemorySyncMetaStore implements SyncMetaStore {
  final Map<String, Map<String, dynamic>> _data = {};

  @override
  Map<String, dynamic>? read(String key) => _data[key];

  @override
  Future<void> write(String key, Map<String, dynamic> value) async =>
      _data[key] = value;

  @override
  Iterable<String> get keys => _data.keys;

  @override
  Future<void> clear() async => _data.clear();
}

/// A local record as it should go on the wire, plus whether the server
/// still needs it.
class SyncObservation {
  SyncObservation({
    required this.id,
    required this.payload,
    required this.hash,
    required this.dirty,
  });

  final String id;

  /// Record data plus `updatedAt` (and `fieldUpdatedAt` for field-level).
  final Map<String, dynamic> payload;

  /// Content hash at observation time; pass it back to [SyncChangeTracker.markAcked].
  final String hash;

  /// True when this version hasn't been acknowledged by the server.
  final bool dirty;
}

/// Detects local changes by content, without hooks at every write site.
///
/// For each record it remembers the content hash, when it last changed
/// (`t`), the per-field hashes and stamps for field-level collections (`f`),
/// and the hash the server last acknowledged (`a`). Observing a record
/// compares its current hash with the remembered one: unchanged records keep
/// their old stamp (so a device that didn't touch a setting never claims to
/// have changed it), changed records and fields get "now".
///
/// Records the server sent are recorded with the server's stamps and marked
/// acknowledged, so applying them never echoes them back.
class SyncChangeTracker {
  SyncChangeTracker(this.store, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  static const updatedAtKey = 'updatedAt';
  static const fieldUpdatedAtKey = 'fieldUpdatedAt';
  static const _metaPrefix = 'r|';
  static const _stateKey = '__state';

  final SyncMetaStore store;
  final DateTime Function() _clock;

  static String _key(String collection, String id) => '$_metaPrefix$collection|$id';

  /// Strips sync stamps from a record map.
  static Map<String, dynamic> clean(Map<String, dynamic> data) => {
        for (final e in data.entries)
          if (e.key != updatedAtKey && e.key != fieldUpdatedAtKey) e.key: e.value,
      };

  /// Observe the current local version of a record.
  ///
  /// [firstSeenAt] stamps a record this device has never tracked before
  /// (fresh install or upgrade). Use the record's natural time (session
  /// start, entry creation), or the epoch for documents like settings, so
  /// old local data never overrides newer edits from other devices.
  Future<SyncObservation> observe({
    required String collection,
    required String id,
    required Map<String, dynamic> data,
    required SyncGranularity granularity,
    DateTime? firstSeenAt,
  }) async {
    final body = clean(data);
    final hash = SyncHash.of(body);
    final key = _key(collection, id);
    final meta = store.read(key);
    final now = _clock().toUtc();

    Map<String, dynamic> next;
    if (meta == null) {
      final stamp = (firstSeenAt ?? now).toUtc().toIso8601String();
      next = {
        'h': hash,
        't': stamp,
        if (granularity == SyncGranularity.field)
          'f': {
            for (final e in body.entries) e.key: [SyncHash.of(e.value), stamp],
          },
      };
      await store.write(key, next);
    } else if (meta['h'] != hash) {
      final stamp = now.toIso8601String();
      next = {...meta, 'h': hash, 't': stamp};
      if (granularity == SyncGranularity.field) {
        final old = _fieldMeta(meta);
        next['f'] = {
          for (final e in body.entries)
            e.key: () {
              final fieldHash = SyncHash.of(e.value);
              final previous = old[e.key];
              return previous != null && previous[0] == fieldHash
                  ? previous
                  : [fieldHash, stamp];
            }(),
        };
      }
      await store.write(key, next);
    } else {
      next = meta;
    }

    final payload = <String, dynamic>{...body, updatedAtKey: next['t']};
    if (granularity == SyncGranularity.field) {
      payload[fieldUpdatedAtKey] = {
        for (final e in _fieldMeta(next).entries) e.key: e.value[1],
      };
    }
    return SyncObservation(
      id: id,
      payload: payload,
      hash: hash,
      dirty: next['a'] != hash,
    );
  }

  /// The server accepted [hash] for this record. If the record changed again
  /// since it was observed, it stays dirty.
  Future<void> markAcked(String collection, String id, String hash) async {
    final key = _key(collection, id);
    final meta = store.read(key);
    if (meta == null) return;
    await store.write(key, {...meta, 'a': hash});
  }

  /// Record that [localData] now holds the server's version.
  Future<void> acceptRemote({
    required String collection,
    required String id,
    required Map<String, dynamic> localData,
    required Map<String, dynamic> remote,
    required SyncGranularity granularity,
  }) async {
    final body = clean(localData);
    final hash = SyncHash.of(body);
    final remoteAt = remote[updatedAtKey]?.toString();
    final stamp = remoteAt ?? _clock().toUtc().toIso8601String();
    final remoteFields = remote[fieldUpdatedAtKey];
    await store.write(_key(collection, id), {
      'h': hash,
      'a': hash,
      't': stamp,
      if (granularity == SyncGranularity.field)
        'f': {
          for (final e in body.entries)
            e.key: [
              SyncHash.of(e.value),
              (remoteFields is Map ? remoteFields[e.key]?.toString() : null) ??
                  stamp,
            ],
        },
    });
  }

  /// True when [data] differs from what was last observed or accepted, i.e.
  /// the user changed it after the batch was built.
  bool changedSinceObserved(String collection, String id, Map<String, dynamic>? data) {
    if (data == null) return false;
    final meta = store.read(_key(collection, id));
    if (meta == null) return false;
    return meta['h'] != SyncHash.of(clean(data));
  }

  /// Forget the server acknowledgement so the record is sent again.
  Future<void> resetAck(String collection, String id) async {
    final key = _key(collection, id);
    final meta = store.read(key);
    if (meta == null || meta['a'] == null) return;
    await store.write(key, {...meta}..remove('a'));
  }

  /// Sync state that isn't per record (server version, capabilities…).
  Map<String, dynamic> get state => store.read(_stateKey) ?? const {};

  Future<void> updateState(Map<String, dynamic> changes) =>
      store.write(_stateKey, {...state, ...changes});

  Future<void> clear() => store.clear();

  static Map<String, List<dynamic>> _fieldMeta(Map<String, dynamic> meta) {
    final raw = meta['f'];
    if (raw is! Map) return {};
    return {
      for (final e in raw.entries)
        if (e.value is List && (e.value as List).length == 2)
          e.key.toString(): List<dynamic>.from(e.value as List),
    };
  }
}
