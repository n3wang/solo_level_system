import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:solo_level_system/models/card_model.dart';
import 'package:solo_level_system/models/habit_tracker_model.dart';
import 'package:solo_level_system/models/motivation_points_transaction_model.dart';
import 'package:solo_level_system/models/pomodoro_model.dart';
import 'package:solo_level_system/models/project_model.dart';
import 'package:solo_level_system/models/reward_model.dart';
import 'package:solo_level_system/models/user_progress_model.dart';
import 'package:solo_level_system/models/workout_session_model.dart';
import 'package:solo_level_system/models/workout_set_category_model.dart';

import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../services/focusmate_service.dart';
import '../services/install_id_service.dart';
import '../sync/solo_snapshot.dart';
import '../sync/sync_change_tracker.dart';
import '../sync/sync_collections.dart';
import '../utils/journal_service.dart';

/// Multi-device sync for the signed-in account (docs/designs/d005-multi-device-sync.md).
///
/// Every device keeps working offline. A sync uploads only what changed on
/// this device since the server last acknowledged it, tells the server which
/// stored version this device already has, and applies what comes back:
/// the whole merged snapshot when another device wrote since, otherwise only
/// the entries the server resolved differently (usually nothing).
///
/// What is synced lives in [SyncCollections]; how changes are detected lives
/// in [SyncChangeTracker]. This class only schedules and runs syncs.
class SoloSyncService with WidgetsBindingObserver {
  SoloSyncService({ApiClient? client, List<SyncCollection>? collections})
      : _client = client ?? ApiClient(),
        _collections = collections ?? SyncCollections.all;

  static final SoloSyncService instance = SoloSyncService();

  final ApiClient _client;
  final List<SyncCollection> _collections;

  static const _legacyOutboxBox = 'soloSync_outbox';
  static const _versionKey = 'serverVersion';

  /// Wait after a local change before pushing, so a burst of edits goes out
  /// as one request. Session end and app pause flush immediately.
  static const pushDebounce = Duration(seconds: 10);

  /// Minimum gap between pulls triggered by the app coming to the foreground.
  static const resumePullInterval = Duration(seconds: 30);

  Timer? _debounce;
  bool _watchersAttached = false;
  bool _lifecycleAttached = false;
  DateTime? _lastPullAt;

  Future<bool>? _inFlight;
  bool _rerun = false;
  bool _rerunFull = false;
  bool _rerunPushOnly = true;
  bool _wiping = false;

  SyncChangeTracker? _tracker;

  /// Bumped after remote data is applied so UI can refresh.
  final ValueNotifier<int> revision = ValueNotifier(0);

  Future<SyncChangeTracker> _trackerReady() async {
    final current = _tracker;
    if (current != null && Hive.isBoxOpen(HiveSyncMetaStore.boxName)) {
      return current;
    }
    return _tracker = SyncChangeTracker(await HiveSyncMetaStore.open());
  }

  Future<void> attachWatchers() async {
    _attachLifecycle();
    if (_watchersAttached) return;
    _watchersAttached = true;
    try {
      await ensureRoomBoxes();
      for (final name in SyncCollections.boxNames) {
        if (!Hive.isBoxOpen(name)) continue;
        // Applying remote data also fires these events; the next push then
        // finds nothing dirty and sends nothing, so there's no echo loop.
        Hive.box(name).watch().listen((_) => schedulePush());
      }
    } catch (_) {
      _watchersAttached = false;
    }
    unawaited(_dropLegacyOutbox());
  }

  void _attachLifecycle() {
    if (_lifecycleAttached) return;
    try {
      WidgetsBinding.instance.addObserver(this);
      _lifecycleAttached = true;
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        final last = _lastPullAt;
        if (last == null || DateTime.now().difference(last) >= resumePullInterval) {
          unawaited(syncNow());
        }
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        flushPending();
      case AppLifecycleState.inactive:
        break;
    }
  }

  /// Push soon (debounced). Called on local changes.
  void schedulePush() {
    if (_wiping) return;
    if (!AccountSession.instance.loggedIn.value) return;
    _debounce?.cancel();
    _debounce = Timer(pushDebounce, () {
      _debounce = null;
      unawaited(syncNow(pushOnly: true));
    });
  }

  /// Push now if a debounced push is waiting (app going to background).
  void flushPending() {
    if (_debounce == null) return;
    _debounce!.cancel();
    _debounce = null;
    unawaited(syncNow(pushOnly: true));
  }

  /// First sync after signing in: uploads everything this device has (the
  /// account may be new to this device) and applies the merged result.
  /// False means data stays local and will sync when the server is reachable.
  Future<bool> onLoggedIn() async {
    await attachWatchers();
    await JournalService.migrateFlagsIntoSettings();
    await FocusmateService.instance.migrateLocalLinkToAccount();
    final tracker = await _trackerReady();
    await tracker.updateState({_versionKey: null});
    final ok = await syncNow(full: true);
    await FocusmateService.instance.applyFromAccount();
    return ok;
  }

  /// Two-way sync. Never throws; returns whether the server was reached and
  /// everything applied.
  ///
  /// [pushOnly] skips the request entirely when nothing is waiting to be
  /// uploaded (local-change triggers). [full] uploads every record instead
  /// of only unacknowledged ones.
  ///
  /// A call while a sync is running doesn't get lost: it schedules one more
  /// run after the current one, and the returned future completes when that
  /// run is done.
  Future<bool> syncNow({bool full = false, bool pushOnly = false}) {
    if (!AccountSession.instance.loggedIn.value) return Future.value(false);
    final running = _inFlight;
    if (running != null) {
      _rerun = true;
      _rerunFull = _rerunFull || full;
      _rerunPushOnly = _rerunPushOnly && pushOnly;
      return running;
    }
    final run = _runLoop(full: full, pushOnly: pushOnly);
    _inFlight = run;
    return run.whenComplete(() => _inFlight = null);
  }

  Future<bool> _runLoop({required bool full, required bool pushOnly}) async {
    var ok = await _syncOnce(full: full, pushOnly: pushOnly);
    while (_rerun) {
      final nextFull = _rerunFull;
      final nextPushOnly = _rerunPushOnly;
      _rerun = false;
      _rerunFull = false;
      _rerunPushOnly = true;
      ok = await _syncOnce(full: nextFull, pushOnly: nextPushOnly);
    }
    return ok;
  }

  Future<void> pushSnapshot() => syncNow(pushOnly: true);

  Future<void> retryOutbox() => syncNow();

  Future<bool> _syncOnce({required bool full, required bool pushOnly}) async {
    try {
      final tracker = await _trackerReady();
      await ensurePomodoroClientIds();
      await ensureWorkoutHiveKeys();
      await ensureCatalogHiveKeys();
      await ensureRoomBoxes();
      final batch = await _buildBatch(tracker, full: full);
      if (pushOnly && batch.isEmpty) return true;

      final baseVersion = tracker.state[_versionKey]?.toString();
      final response = await _client.post(
        '/api/solo/merge',
        {
          'payload': {
            'schemaVersion': soloSnapshotSchemaVersion,
            'installId': await InstallIdService.getOrCreate(),
            ...batch.payload,
          },
          if (baseVersion != null) 'baseVersion': baseVersion,
        },
        true,
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return false;
      }

      final body = decodeJsonMap(response.body);
      for (final sent in batch.sent) {
        await tracker.markAcked(sent.collection, sent.id, sent.hash);
      }
      final payload = body['payload'];
      if (payload is Map) {
        await _applyRemote(
          tracker,
          SoloSnapshotCodec.asStringKeyedMap(payload),
          full: body['payloadKind']?.toString() != 'delta',
        );
      }
      await tracker.updateState({_versionKey: body['version']?.toString()});
      _lastPullAt = DateTime.now();
      return true;
    } catch (e) {
      debugPrint('Solo sync failed: $e');
      return false;
    }
  }

  Future<_Batch> _buildBatch(SyncChangeTracker tracker, {required bool full}) async {
    final batch = _Batch();
    for (final collection in _collections) {
      if (!collection.isAvailable) continue;
      final records = <Map<String, dynamic>>[];
      for (final entry in collection.readLocal().entries) {
        final observed = await tracker.observe(
          collection: collection.key,
          id: entry.key,
          data: entry.value,
          granularity: collection.granularity,
          firstSeenAt: collection.firstSeenAt(entry.value),
        );
        if (!full && !observed.dirty) continue;
        records.add(observed.payload);
        batch.sent.add(_Sent(collection.key, entry.key, observed.hash));
      }
      if (records.isNotEmpty) {
        batch.payload[collection.key] = collection.encode(records);
      }
    }
    return batch;
  }

  /// Applies server data. With [full], records this device has but the
  /// server doesn't are queued for upload again (self-heal after a server
  /// reset or a lost write).
  Future<void> _applyRemote(
    SyncChangeTracker tracker,
    Map<String, dynamic> payload, {
    required bool full,
  }) async {
    try {
      for (final collection in _collections) {
        if (!collection.isAvailable) continue;
        final hasKey = payload.containsKey(collection.key);
        if (!hasKey && !full) continue;

        final remote = hasKey
            ? collection.decode(payload[collection.key])
            : const <String, Map<String, dynamic>>{};
        final before = collection.readLocal();
        // Don't overwrite what the user changed while this sync was running;
        // it stays dirty and the next sync merges it properly.
        final toApply = {
          for (final e in remote.entries)
            if (!tracker.changedSinceObserved(collection.key, e.key, before[e.key]))
              e.key: e.value,
        };
        if (toApply.isNotEmpty) {
          await collection.applyRemote(toApply);
        }

        final after = collection.readLocal();
        for (final e in toApply.entries) {
          final local = after[e.key];
          if (local == null) continue;
          await tracker.acceptRemote(
            collection: collection.key,
            id: e.key,
            localData: local,
            remote: e.value,
            granularity: collection.granularity,
          );
        }
        if (full) {
          for (final id in after.keys) {
            if (!remote.containsKey(id)) await tracker.resetAck(collection.key, id);
          }
        }
      }
    } finally {
      revision.value++;
    }
    try {
      await FocusmateService.instance.applyFromAccount();
    } catch (_) {}
  }

  /// Applies a server snapshot (whole or partial) to local storage.
  Future<void> applySnapshot(Map<String, dynamic> payload) async {
    await _applyRemote(await _trackerReady(), payload, full: false);
  }

  /// Current local state as a full snapshot (all collections, with stamps).
  Future<Map<String, dynamic>> buildSnapshot() async {
    final batch = await _buildBatch(await _trackerReady(), full: true);
    return {
      'schemaVersion': soloSnapshotSchemaVersion,
      'installId': await InstallIdService.getOrCreate(),
      ...batch.payload,
    };
  }

  Future<void> logoutAndWipeStats() async {
    _wiping = true;
    _debounce?.cancel();
    _debounce = null;
    try {
      // The Focusmate key lives on the account. Push it before this device
      // forgets the copy. A failed push keeps the local key for the next login.
      var pushed = false;
      if (AccountSession.instance.loggedIn.value) {
        try {
          await FocusmateService.instance.migrateLocalLinkToAccount();
          pushed = await syncNow();
        } catch (_) {}
      }
      if (pushed) {
        try {
          await FocusmateService.instance.clearLocal();
        } catch (_) {}
      }
      if (Hive.isBoxOpen('pomodoros')) {
        await Hive.box<PomodoroModel>('pomodoros').clear();
      }
      if (Hive.isBoxOpen('workoutSessions')) {
        await Hive.box<WorkoutSessionModel>('workoutSessions').clear();
      }
      if (Hive.isBoxOpen('userProgress')) {
        await Hive.box<UserProgressModel>(
          'userProgress',
        ).put('progress', UserProgressModel());
      }
      if (Hive.isBoxOpen('projects')) {
        final box = Hive.box<ProjectModel>('projects');
        for (final project in box.values) {
          project.totalCompletedPomodoros = 0;
          project.dailyStats = {};
          project.lastWorkedOn = null;
          await project.save();
        }
      }
      if (Hive.isBoxOpen('motivationItems')) {
        final box = Hive.box<CardModel>('motivationItems');
        for (final card in box.values) {
          if (card.isStarter) continue;
          card.isAcquired = false;
          card.acquiredAt = null;
          card.acquisitionCount = 0;
          card.acquisitionHistory = [];
          await card.save();
        }
      }
      final flags = Hive.isBoxOpen('app_init_flags')
          ? Hive.box('app_init_flags')
          : await Hive.openBox('app_init_flags');
      await flags.delete(EarnedCardsSync.pendingKey);
      // Sync bookkeeping belongs to the account that just left: the next
      // account must get a full upload, never "already acknowledged" records.
      await (await _trackerReady()).clear();
    } finally {
      _wiping = false;
    }
  }

  Future<void> ensurePomodoroClientIds() async {
    if (!Hive.isBoxOpen('pomodoros')) return;
    final box = Hive.box<PomodoroModel>('pomodoros');
    final seen = <String>{};
    for (final key in box.keys.toList()) {
      final session = box.get(key);
      if (session == null) continue;
      final id = session.clientId ?? PomodorosSync.legacyId(session);
      final assigned = session.clientId == null;
      if ((seen.contains(id) || box.containsKey(id)) && key != id) {
        await box.delete(key);
        seen.add(id);
        continue;
      }
      seen.add(id);
      if (key != id) {
        // HiveObject cannot live under two keys. Seeded sessions use auto
        // keys like `0`; sync needs `pomo_…` / clientId.
        final copy = session.copy(clientId: id);
        await box.put(id, copy);
        await box.delete(key);
      } else if (assigned) {
        session.clientId = id;
        await session.save();
      }
    }
  }

  /// Seeded workouts used auto-increment keys; sync addresses them by [id].
  Future<void> ensureWorkoutHiveKeys() async {
    if (!Hive.isBoxOpen('workoutSessions')) return;
    final box = Hive.box<WorkoutSessionModel>('workoutSessions');
    for (final key in box.keys.toList()) {
      final session = box.get(key);
      if (session == null || session.id.isEmpty || key == session.id) continue;
      if (box.containsKey(session.id)) {
        await box.delete(key);
        continue;
      }
      final copy = SoloSnapshotCodec.workoutFromMap(
        SoloSnapshotCodec.workoutToMap(session),
      );
      await box.put(session.id, copy);
      await box.delete(key);
    }
  }

  /// Rewards, custom cards, ledger rows and set groups were often stored
  /// with auto-increment Hive keys. Sync addresses them by `id`.
  Future<void> ensureCatalogHiveKeys() async {
    await _rekeyById<RewardModel>(
      'rewards',
      (r) => r.id,
      (r) => SoloSnapshotCodec.rewardFromMap(SoloSnapshotCodec.rewardToMap(r)),
    );
    await _rekeyById<CardModel>(
      'motivationItems',
      (c) => c.id,
      (c) =>
          SoloSnapshotCodec.customCardFromMap(SoloSnapshotCodec.customCardToMap(c)),
    );
    await _rekeyById<MotivationPointsTransactionModel>(
      'motivationPointsTransactions',
      (t) => t.id,
      (t) => SoloSnapshotCodec.ledgerFromMap(SoloSnapshotCodec.ledgerToMap(t)),
    );
    await _rekeyById<WorkoutSetCategoryModel>(
      'workoutSetCategories',
      (s) => s.id,
      (s) => SoloSnapshotCodec.setCategoryFromMap(
        SoloSnapshotCodec.setCategoryToMap(s),
      ),
    );
    await _rekeyById<HabitTrackerModel>(
      'habits',
      (h) => h.id,
      (h) => SoloSnapshotCodec.habitFromMap(SoloSnapshotCodec.habitToMap(h)),
    );
    await _rekeyById<ProjectModel>(
      'projects',
      (p) => p.id,
      (p) =>
          SoloSnapshotCodec.projectFromMap(SoloSnapshotCodec.projectToMap(p)),
    );
  }

  /// Rooms live in untyped boxes and are opened lazily by the home screen.
  /// Sync and watchers need them open or the collection is skipped forever.
  Future<void> ensureRoomBoxes() async {
    try {
      if (!Hive.isBoxOpen('rooms')) await Hive.openBox('rooms');
      if (!Hive.isBoxOpen('roomManagement')) {
        await Hive.openBox('roomManagement');
      }
    } catch (_) {}
  }

  Future<void> _rekeyById<T extends HiveObject>(
    String boxName,
    String Function(T item) idOf,
    T Function(T item) clone,
  ) async {
    if (!Hive.isBoxOpen(boxName)) return;
    final box = Hive.box<T>(boxName);
    for (final key in box.keys.toList()) {
      final item = box.get(key);
      if (item == null) continue;
      final id = idOf(item);
      if (id.isEmpty || key == id) continue;
      if (box.containsKey(id)) {
        await box.delete(key);
        continue;
      }
      await box.put(id, clone(item));
      await box.delete(key);
    }
  }

  /// The pre-d005 outbox stored a whole snapshot; unacknowledged records in
  /// the tracker replace it.
  Future<void> _dropLegacyOutbox() async {
    try {
      if (await Hive.boxExists(_legacyOutboxBox)) {
        await Hive.deleteBoxFromDisk(_legacyOutboxBox);
      }
    } catch (_) {}
  }
}

class _Batch {
  final Map<String, dynamic> payload = {};
  final List<_Sent> sent = [];
  bool get isEmpty => sent.isEmpty;
}

class _Sent {
  _Sent(this.collection, this.id, this.hash);
  final String collection;
  final String id;
  final String hash;
}
