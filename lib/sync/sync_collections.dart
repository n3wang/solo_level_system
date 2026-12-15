import 'package:hive/hive.dart';
import 'package:solo_level_system/models/card_model.dart';
import 'package:solo_level_system/models/config_model.dart';
import 'package:solo_level_system/models/exercise_model.dart';
import 'package:solo_level_system/models/habit_tracker_model.dart';
import 'package:solo_level_system/models/journal_entry_model.dart';
import 'package:solo_level_system/models/motivation_points_transaction_model.dart';
import 'package:solo_level_system/models/pomodoro_model.dart';
import 'package:solo_level_system/models/project_model.dart';
import 'package:solo_level_system/models/reward_model.dart';
import 'package:solo_level_system/models/room_management_model.dart';
import 'package:solo_level_system/models/room_model.dart';
import 'package:solo_level_system/models/user_progress_model.dart';
import 'package:solo_level_system/models/user_settings_model.dart';
import 'package:solo_level_system/models/workout_routine_model.dart';
import 'package:solo_level_system/models/workout_session_model.dart';
import 'package:solo_level_system/models/workout_set_category_model.dart';

import 'solo_snapshot.dart';
import 'sync_change_tracker.dart';

/// How a collection appears in the snapshot payload.
enum SyncShape {
  /// One object, e.g. `"settings": {...}`.
  document,

  /// Array of objects with `clientId`, e.g. `"pomodoros": [...]`.
  list,

  /// Array of strings the server unions, e.g. `"earnedCardIds": [...]`.
  idSet,
}

/// One kind of synced data.
///
/// To sync something new: subclass this, register it in [SyncCollections.all],
/// and add its Hive box to `boxNames`. The server merges unknown collections
/// by shape (list of objects → by id, object → per field), so a new list or
/// document needs no server change. Pick [granularity] by how the data is
/// edited: `field` when different fields may change on different devices,
/// `record` when the record changes as a whole.
abstract class SyncCollection {
  const SyncCollection();

  /// Top-level key in the snapshot payload.
  String get key;

  SyncShape get shape;

  SyncGranularity get granularity;

  /// Hive boxes this collection reads; also watched for local changes.
  List<String> get boxNames;

  /// Boxes that must be open to read/apply. Defaults to all of [boxNames].
  bool get isAvailable => boxNames.every(Hive.isBoxOpen);

  /// Local records as plain JSON maps keyed by record id.
  Map<String, Map<String, dynamic>> readLocal();

  /// Stamp for a record this device has never tracked. Null means "now".
  DateTime? firstSeenAt(Map<String, dynamic> data) => null;

  /// Writes server records (keyed by id) into local storage.
  Future<void> applyRemote(Map<String, Map<String, dynamic>> records);

  /// Record id inside a payload item.
  String? idOf(Map<String, dynamic> item) =>
      SoloSnapshotCodec.asString(item['clientId']) ??
      SoloSnapshotCodec.asString(item['id']);

  /// Payload value → records keyed by id.
  Map<String, Map<String, dynamic>> decode(dynamic raw) {
    switch (shape) {
      case SyncShape.document:
        return raw is Map
            ? {documentId: SoloSnapshotCodec.asStringKeyedMap(raw)}
            : {};
      case SyncShape.idSet:
        return raw is List
            ? {
                documentId: {
                  'ids': raw.map((e) => e.toString()).toList()..sort(),
                },
              }
            : {};
      case SyncShape.list:
        final out = <String, Map<String, dynamic>>{};
        for (final item in SoloSnapshotCodec.asList(raw)) {
          final map = SoloSnapshotCodec.asStringKeyedMap(item);
          final id = idOf(map);
          if (id != null && id.isNotEmpty) out[id] = map;
        }
        return out;
    }
  }

  /// Records → payload value.
  dynamic encode(List<Map<String, dynamic>> records) {
    switch (shape) {
      case SyncShape.document:
        return records.isEmpty ? null : records.first;
      case SyncShape.idSet:
        return records.isEmpty
            ? <String>[]
            : SoloSnapshotCodec.asList(records.first['ids'])
                .map((e) => e.toString())
                .toList();
      case SyncShape.list:
        return records;
    }
  }

  static const documentId = 'doc';
}

class SyncCollections {
  SyncCollections._();

  /// Every synced collection, in apply order.
  static final List<SyncCollection> all = [
    SettingsSync(),
    ConfigSync(),
    ProgressSync(),
    ProjectsSync(),
    ExercisesSync(),
    SetCategoriesSync(),
    RoutinesSync(),
    PomodorosSync(),
    WorkoutsSync(),
    JournalSync(),
    RewardsSync(),
    HabitsSync(),
    CustomCardsSync(),
    EarnedCardsSync(),
    CardProgressSync(),
    RoomsSync(),
    LedgerSync(),
  ];

  static Iterable<String> get boxNames => all.expand((c) => c.boxNames).toSet();
}

final _epoch = DateTime.utc(1970);

class SettingsSync extends SyncCollection {
  SettingsSync({
    this.localOnlyFields = const {
      // Sample/dev data is a per-device debug switch, not account state.
      'developmentDataEnabled',
    },
  });

  /// Settings that stay on this device (never uploaded or overwritten).
  final Set<String> localOnlyFields;

  @override
  String get key => 'settings';
  @override
  SyncShape get shape => SyncShape.document;
  @override
  SyncGranularity get granularity => SyncGranularity.field;
  @override
  List<String> get boxNames => const ['userSettings'];

  Box<UserSettingsModel> get _box => Hive.box<UserSettingsModel>('userSettings');

  @override
  Map<String, Map<String, dynamic>> readLocal() {
    final map = SoloSnapshotCodec.settingsToMap(
      _box.get('settings') ?? UserSettingsModel(),
    )..removeWhere((k, _) => localOnlyFields.contains(k));
    return {SyncCollection.documentId: map};
  }

  // Never-synced settings lose to any stamped server value.
  @override
  DateTime? firstSeenAt(Map<String, dynamic> data) => _epoch;

  @override
  Future<void> applyRemote(Map<String, Map<String, dynamic>> records) async {
    final remote = records[SyncCollection.documentId];
    if (remote == null) return;
    final incoming = {...remote}..removeWhere((k, _) => localOnlyFields.contains(k));
    final current = _box.get('settings') ?? UserSettingsModel();
    final next = SoloSnapshotCodec.settingsFromMap(incoming, current);
    if (next.isInBox) {
      await next.save();
    } else {
      await _box.put('settings', next);
    }
  }
}

/// Timer chrome: photo/record buttons and session-audio shuffle/repeat.
class ConfigSync extends SyncCollection {
  @override
  String get key => 'config';
  @override
  SyncShape get shape => SyncShape.document;
  @override
  SyncGranularity get granularity => SyncGranularity.field;
  @override
  List<String> get boxNames => const ['config'];

  Box<ConfigModel> get _box => Hive.box<ConfigModel>('config');

  @override
  Map<String, Map<String, dynamic>> readLocal() => {
        SyncCollection.documentId: SoloSnapshotCodec.configToMap(
          _box.get('settings') ?? ConfigModel(),
        ),
      };

  @override
  DateTime? firstSeenAt(Map<String, dynamic> data) => _epoch;

  @override
  Future<void> applyRemote(Map<String, Map<String, dynamic>> records) async {
    final remote = records[SyncCollection.documentId];
    if (remote == null) return;
    final current = _box.get('settings') ?? ConfigModel();
    final next = SoloSnapshotCodec.configFromMap(remote, current);
    if (next.isInBox) {
      await next.save();
    } else {
      await _box.put('settings', next);
    }
  }
}

/// Wallet and stats. The server max-merges wallet fields and recomputes
/// totals from the session history, so per-field stamps add nothing here.
class ProgressSync extends SyncCollection {
  @override
  String get key => 'progress';
  @override
  SyncShape get shape => SyncShape.document;
  @override
  SyncGranularity get granularity => SyncGranularity.record;
  @override
  List<String> get boxNames => const ['userProgress'];

  Box<UserProgressModel> get _box => Hive.box<UserProgressModel>('userProgress');

  @override
  Map<String, Map<String, dynamic>> readLocal() => {
        SyncCollection.documentId: SoloSnapshotCodec.progressToMap(
          _box.get('progress') ?? UserProgressModel(),
        ),
      };

  @override
  DateTime? firstSeenAt(Map<String, dynamic> data) => _epoch;

  @override
  Future<void> applyRemote(Map<String, Map<String, dynamic>> records) async {
    final remote = records[SyncCollection.documentId];
    if (remote == null) return;
    final current = _box.get('progress') ?? UserProgressModel();
    final next = SoloSnapshotCodec.progressFromMap(remote, current);
    if (next.isInBox) {
      await next.save();
    } else {
      await _box.put('progress', next);
    }
  }
}

class ProjectsSync extends SyncCollection {
  @override
  String get key => 'projects';
  @override
  SyncShape get shape => SyncShape.list;
  @override
  SyncGranularity get granularity => SyncGranularity.field;
  @override
  List<String> get boxNames => const ['projects'];

  Box<ProjectModel> get _box => Hive.box<ProjectModel>('projects');

  @override
  Map<String, Map<String, dynamic>> readLocal() => {
        for (final p in _box.values)
          if (p.id.isNotEmpty) p.id: SoloSnapshotCodec.projectToMap(p),
      };

  @override
  DateTime? firstSeenAt(Map<String, dynamic> data) =>
      SoloSnapshotCodec.asDate(data['lastWorkedOn']) ??
      SoloSnapshotCodec.asDate(data['createdAt']);

  @override
  Future<void> applyRemote(Map<String, Map<String, dynamic>> records) async {
    for (final raw in records.values) {
      final project = SoloSnapshotCodec.projectFromMap(raw);
      if (project.id.isEmpty) continue;
      await _box.put(project.id, project);
    }
  }
}

/// Focus sessions: an append-mostly log keyed by clientId.
class PomodorosSync extends SyncCollection {
  @override
  String get key => 'pomodoros';
  @override
  SyncShape get shape => SyncShape.list;
  @override
  SyncGranularity get granularity => SyncGranularity.record;
  @override
  List<String> get boxNames => const ['pomodoros'];

  Box<PomodoroModel> get _box => Hive.box<PomodoroModel>('pomodoros');

  /// Deterministic id for legacy records without a clientId, so applying the
  /// same payload twice never duplicates them.
  static String legacyId(PomodoroModel p) =>
      'pomo_${p.startTime.millisecondsSinceEpoch}_${p.project_id ?? 'none'}_${p.minutesSpent}';

  @override
  Map<String, Map<String, dynamic>> readLocal() => {
        for (final p in _box.values)
          (p.clientId ?? legacyId(p)): SoloSnapshotCodec.pomodoroToMap(p)
            ..['clientId'] = p.clientId ?? legacyId(p),
      };

  @override
  String? idOf(Map<String, dynamic> item) {
    final id = super.idOf(item);
    if (id != null && id.isNotEmpty) return id;
    return legacyId(SoloSnapshotCodec.pomodoroFromMap(item));
  }

  @override
  DateTime? firstSeenAt(Map<String, dynamic> data) =>
      SoloSnapshotCodec.asDate(data['startTime']);

  @override
  Future<void> applyRemote(Map<String, Map<String, dynamic>> records) async {
    // Upsert only, never clear: a session from another device must not wipe
    // a local session that hasn't been pushed yet.
    for (final entry in records.entries) {
      final session = SoloSnapshotCodec.pomodoroFromMap(entry.value);
      session.clientId ??= entry.key;
      final id = session.clientId!;
      await _box.put(
        id,
        session.isInBox ? session.copy(clientId: id) : session,
      );
    }
  }
}

class WorkoutsSync extends SyncCollection {
  @override
  String get key => 'workouts';
  @override
  SyncShape get shape => SyncShape.list;
  @override
  SyncGranularity get granularity => SyncGranularity.record;
  @override
  List<String> get boxNames => const ['workoutSessions'];

  Box<WorkoutSessionModel> get _box =>
      Hive.box<WorkoutSessionModel>('workoutSessions');

  @override
  Map<String, Map<String, dynamic>> readLocal() => {
        for (final w in _box.values)
          if (w.id.isNotEmpty) w.id: SoloSnapshotCodec.workoutToMap(w),
      };

  @override
  DateTime? firstSeenAt(Map<String, dynamic> data) =>
      SoloSnapshotCodec.asDate(data['endTime']) ??
      SoloSnapshotCodec.asDate(data['startTime']);

  @override
  Future<void> applyRemote(Map<String, Map<String, dynamic>> records) async {
    for (final raw in records.values) {
      final session = SoloSnapshotCodec.workoutFromMap(raw);
      if (session.id.isEmpty) continue;
      final toStore = session.isInBox
          ? SoloSnapshotCodec.workoutFromMap(raw)
          : session;
      await _box.put(session.id, toStore);
    }
  }
}

class JournalSync extends SyncCollection {
  @override
  String get key => 'journalEntries';
  @override
  SyncShape get shape => SyncShape.list;
  @override
  SyncGranularity get granularity => SyncGranularity.record;
  @override
  List<String> get boxNames => const ['journalEntries'];

  Box<JournalEntryModel> get _box => Hive.box<JournalEntryModel>('journalEntries');

  @override
  Map<String, Map<String, dynamic>> readLocal() => {
        for (final e in _box.values)
          if (e.id.isNotEmpty) e.id: SoloSnapshotCodec.journalEntryToMap(e),
      };

  @override
  DateTime? firstSeenAt(Map<String, dynamic> data) =>
      SoloSnapshotCodec.asDate(data['createdAt']);

  @override
  Future<void> applyRemote(Map<String, Map<String, dynamic>> records) async {
    // Entries use auto-increment Hive keys, so find existing ones by `id`
    // and update in place.
    final byId = {
      for (final e in _box.values)
        if (e.id.isNotEmpty) e.id: e,
    };
    for (final raw in records.values) {
      final incoming = SoloSnapshotCodec.journalEntryFromMap(raw);
      if (incoming.id.isEmpty) continue;
      final existing = byId[incoming.id];
      if (existing == null) {
        await _box.add(incoming);
        continue;
      }
      existing
        ..type = incoming.type
        ..createdAt = incoming.createdAt
        ..text = incoming.text
        ..mediaPath = incoming.mediaPath
        ..durationMs = incoming.durationMs
        ..projectName = incoming.projectName
        ..sessionMinutes = incoming.sessionMinutes
        ..source = incoming.source
        ..metadata = incoming.metadata;
      await existing.save();
    }
  }
}

/// Owned card ids: a grow-only set (the server unions every device's set).
/// Ids of cards this device doesn't have yet are parked in
/// `app_init_flags/pendingEarnedCardIds` until the card content exists.
class EarnedCardsSync extends SyncCollection {
  static const pendingKey = 'pendingEarnedCardIds';

  @override
  String get key => 'earnedCardIds';
  @override
  SyncShape get shape => SyncShape.idSet;
  @override
  SyncGranularity get granularity => SyncGranularity.record;
  @override
  List<String> get boxNames => const ['motivationItems', 'app_init_flags'];
  @override
  bool get isAvailable => Hive.isBoxOpen('app_init_flags');

  @override
  Map<String, Map<String, dynamic>> readLocal() {
    final owned = Hive.isBoxOpen('motivationItems')
        ? Hive.box<CardModel>('motivationItems')
            .values
            .where((c) => c.isAcquired)
            .map((c) => c.id)
        : const <String>[];
    final pending = Hive.box('app_init_flags').get(pendingKey);
    final ids = <String>{
      ...owned,
      if (pending is List) ...pending.map((e) => e.toString()),
    }.toList()
      ..sort();
    return {SyncCollection.documentId: {'ids': ids}};
  }

  @override
  Future<void> applyRemote(Map<String, Map<String, dynamic>> records) async {
    final remote = records[SyncCollection.documentId];
    if (remote == null) return;
    final ids = SoloSnapshotCodec.asList(remote['ids']).map((e) => e.toString());
    final unknown = <String>[];
    if (Hive.isBoxOpen('motivationItems')) {
      final box = Hive.box<CardModel>('motivationItems');
      final byId = {for (final c in box.values) c.id: c};
      for (final id in ids) {
        final card = byId[id];
        if (card == null) {
          unknown.add(id);
        } else if (!card.isAcquired) {
          card.recordAcquisition();
          await card.save();
        }
      }
    } else {
      unknown.addAll(ids);
    }
    await Hive.box('app_init_flags').put(pendingKey, unknown);
  }
}

class ExercisesSync extends SyncCollection {
  @override
  String get key => 'exercises';
  @override
  SyncShape get shape => SyncShape.list;
  @override
  SyncGranularity get granularity => SyncGranularity.field;
  @override
  List<String> get boxNames => const ['exercises'];

  Box<ExerciseModel> get _box => Hive.box<ExerciseModel>('exercises');

  @override
  Map<String, Map<String, dynamic>> readLocal() => {
        for (final e in _box.values)
          if (e.id.isNotEmpty) e.id: SoloSnapshotCodec.exerciseToMap(e),
      };

  @override
  DateTime? firstSeenAt(Map<String, dynamic> data) =>
      SoloSnapshotCodec.asDate(data['modifiedAt']) ??
      SoloSnapshotCodec.asDate(data['createdAt']);

  @override
  Future<void> applyRemote(Map<String, Map<String, dynamic>> records) async {
    for (final raw in records.values) {
      final exercise = SoloSnapshotCodec.exerciseFromMap(raw);
      if (exercise.id.isEmpty) continue;
      await _box.put(exercise.id, exercise);
    }
  }
}

class SetCategoriesSync extends SyncCollection {
  @override
  String get key => 'setCategories';
  @override
  SyncShape get shape => SyncShape.list;
  @override
  SyncGranularity get granularity => SyncGranularity.field;
  @override
  List<String> get boxNames => const ['workoutSetCategories'];

  Box<WorkoutSetCategoryModel> get _box =>
      Hive.box<WorkoutSetCategoryModel>('workoutSetCategories');

  @override
  Map<String, Map<String, dynamic>> readLocal() => {
        for (final s in _box.values)
          if (s.id.isNotEmpty) s.id: SoloSnapshotCodec.setCategoryToMap(s),
      };

  @override
  DateTime? firstSeenAt(Map<String, dynamic> data) =>
      SoloSnapshotCodec.asDate(data['modifiedAt']) ??
      SoloSnapshotCodec.asDate(data['createdAt']);

  @override
  Future<void> applyRemote(Map<String, Map<String, dynamic>> records) async {
    for (final raw in records.values) {
      final set = SoloSnapshotCodec.setCategoryFromMap(raw);
      if (set.id.isEmpty) continue;
      await _box.put(set.id, set);
    }
  }
}

class RoutinesSync extends SyncCollection {
  @override
  String get key => 'routines';
  @override
  SyncShape get shape => SyncShape.list;
  @override
  SyncGranularity get granularity => SyncGranularity.field;
  @override
  List<String> get boxNames => const ['workoutRoutines'];

  Box<WorkoutRoutineModel> get _box =>
      Hive.box<WorkoutRoutineModel>('workoutRoutines');

  @override
  Map<String, Map<String, dynamic>> readLocal() => {
        for (final r in _box.values)
          if (r.id.isNotEmpty) r.id: SoloSnapshotCodec.routineToMap(r),
      };

  @override
  DateTime? firstSeenAt(Map<String, dynamic> data) =>
      SoloSnapshotCodec.asDate(data['modifiedAt']) ??
      SoloSnapshotCodec.asDate(data['createdAt']);

  @override
  Future<void> applyRemote(Map<String, Map<String, dynamic>> records) async {
    for (final raw in records.values) {
      final routine = SoloSnapshotCodec.routineFromMap(raw);
      if (routine.id.isEmpty) continue;
      await _box.put(routine.id, routine);
    }
  }
}

class RewardsSync extends SyncCollection {
  @override
  String get key => 'rewards';
  @override
  SyncShape get shape => SyncShape.list;
  @override
  SyncGranularity get granularity => SyncGranularity.field;
  @override
  List<String> get boxNames => const ['rewards'];

  Box<RewardModel> get _box => Hive.box<RewardModel>('rewards');

  @override
  Map<String, Map<String, dynamic>> readLocal() => {
        for (final r in _box.values)
          if (r.id.isNotEmpty) r.id: SoloSnapshotCodec.rewardToMap(r),
      };

  @override
  DateTime? firstSeenAt(Map<String, dynamic> data) =>
      SoloSnapshotCodec.asDate(data['purchasedAt']) ??
      SoloSnapshotCodec.asDate(data['createdAt']);

  @override
  Future<void> applyRemote(Map<String, Map<String, dynamic>> records) async {
    for (final raw in records.values) {
      final reward = SoloSnapshotCodec.rewardFromMap(raw);
      if (reward.id.isEmpty) continue;
      await _box.put(reward.id, reward);
    }
  }
}

class HabitsSync extends SyncCollection {
  @override
  String get key => 'habits';
  @override
  SyncShape get shape => SyncShape.list;
  @override
  SyncGranularity get granularity => SyncGranularity.field;
  @override
  List<String> get boxNames => const ['habits'];

  Box<HabitTrackerModel> get _box => Hive.box<HabitTrackerModel>('habits');

  @override
  Map<String, Map<String, dynamic>> readLocal() => {
        for (final h in _box.values)
          if (h.id.isNotEmpty) h.id: SoloSnapshotCodec.habitToMap(h),
      };

  @override
  DateTime? firstSeenAt(Map<String, dynamic> data) =>
      SoloSnapshotCodec.asDate(data['lastCompletedAt']) ??
      SoloSnapshotCodec.asDate(data['createdAt']);

  @override
  Future<void> applyRemote(Map<String, Map<String, dynamic>> records) async {
    for (final raw in records.values) {
      final habit = SoloSnapshotCodec.habitFromMap(raw);
      if (habit.id.isEmpty) continue;
      await _box.put(habit.id, habit);
    }
  }
}

/// User-created cards (not the seeded catalog).
class CustomCardsSync extends SyncCollection {
  @override
  String get key => 'customCards';
  @override
  SyncShape get shape => SyncShape.list;
  @override
  SyncGranularity get granularity => SyncGranularity.field;
  @override
  List<String> get boxNames => const ['motivationItems'];

  Box<CardModel> get _box => Hive.box<CardModel>('motivationItems');

  @override
  Map<String, Map<String, dynamic>> readLocal() => {
        for (final c in _box.values)
          if (c.id.isNotEmpty && !c.isSystem)
            c.id: SoloSnapshotCodec.customCardToMap(c),
      };

  @override
  DateTime? firstSeenAt(Map<String, dynamic> data) =>
      SoloSnapshotCodec.asDate(data['acquiredAt']) ??
      SoloSnapshotCodec.asDate(data['createdAt']);

  @override
  Future<void> applyRemote(Map<String, Map<String, dynamic>> records) async {
    for (final raw in records.values) {
      final card = SoloSnapshotCodec.customCardFromMap(raw);
      if (card.id.isEmpty) continue;
      await _box.put(card.id, card);
    }
  }
}

/// Acquisition counts for catalog cards (custom cards carry their own).
class CardProgressSync extends SyncCollection {
  @override
  String get key => 'cardProgress';
  @override
  SyncShape get shape => SyncShape.list;
  @override
  SyncGranularity get granularity => SyncGranularity.record;
  @override
  List<String> get boxNames => const ['motivationItems'];

  Box<CardModel> get _box => Hive.box<CardModel>('motivationItems');

  @override
  Map<String, Map<String, dynamic>> readLocal() => {
        for (final c in _box.values)
          if (c.id.isNotEmpty && c.isSystem && c.hasAnyAcquisition)
            c.id: SoloSnapshotCodec.cardProgressToMap(c),
      };

  @override
  DateTime? firstSeenAt(Map<String, dynamic> data) =>
      SoloSnapshotCodec.asDate(data['acquiredAt']);

  @override
  Future<void> applyRemote(Map<String, Map<String, dynamic>> records) async {
    final byId = {for (final c in _box.values) c.id: c};
    for (final raw in records.values) {
      final id = SoloSnapshotCodec.asString(raw['clientId']) ??
          SoloSnapshotCodec.asString(raw['id']);
      if (id == null || id.isEmpty) continue;
      final card = byId[id];
      if (card == null) continue;
      card.isAcquired = SoloSnapshotCodec.asBool(raw['isAcquired'], true);
      card.acquiredAt =
          SoloSnapshotCodec.asDate(raw['acquiredAt']) ?? card.acquiredAt;
      final count = SoloSnapshotCodec.asInt(
        raw['acquisitionCount'],
        card.acquisitionCount,
      );
      if (count > card.acquisitionCount) card.acquisitionCount = count;
      if (card.acquisitionCount < 1 && card.isAcquired) {
        card.acquisitionCount = 1;
      }
      final history = raw['acquisitionHistory'];
      if (history is List && history.isNotEmpty) {
        card.acquisitionHistory = [
          for (final item in history)
            if (SoloSnapshotCodec.asDate(item) != null)
              SoloSnapshotCodec.asDate(item)!,
        ];
      }
      await card.save();
    }
  }
}

class RoomsSync extends SyncCollection {
  static const _randomKey = '__random__';

  @override
  String get key => 'rooms';
  @override
  SyncShape get shape => SyncShape.list;
  @override
  SyncGranularity get granularity => SyncGranularity.field;
  @override
  List<String> get boxNames => const ['rooms', 'roomManagement'];
  @override
  bool get isAvailable => Hive.isBoxOpen('rooms');

  @override
  Map<String, Map<String, dynamic>> readLocal() {
    final rooms = Hive.box('rooms');
    final mgmt = Hive.isBoxOpen('roomManagement')
        ? Hive.box('roomManagement')
        : null;
    final out = <String, Map<String, dynamic>>{};
    for (final key in rooms.keys) {
      final id = key.toString();
      if (id.isEmpty || id == _randomKey) continue;
      final raw = rooms.get(key);
      if (raw is! Map) continue;
      final room = RoomModel.fromMap(raw);
      if (room.id.isEmpty) continue;
      final mgmtRaw = mgmt?.get(room.id);
      final config = mgmtRaw is Map
          ? RoomManagementModel.fromMap(mgmtRaw)
          : null;
      out[room.id] = SoloSnapshotCodec.roomToMap(room, config);
    }
    return out;
  }

  @override
  DateTime? firstSeenAt(Map<String, dynamic> data) =>
      SoloSnapshotCodec.asDate(data['createdAt']);

  @override
  Future<void> applyRemote(Map<String, Map<String, dynamic>> records) async {
    final rooms = Hive.box('rooms');
    final mgmt = Hive.isBoxOpen('roomManagement')
        ? Hive.box('roomManagement')
        : await Hive.openBox('roomManagement');
    for (final raw in records.values) {
      final room = SoloSnapshotCodec.roomFromMap(raw);
      if (room.id.isEmpty || room.id == _randomKey) continue;
      await rooms.put(room.id, room.toMap());
      await mgmt.put(room.id, SoloSnapshotCodec.roomMgmtFromMap(raw).toMap());
    }
  }
}

class LedgerSync extends SyncCollection {
  @override
  String get key => 'ledger';
  @override
  SyncShape get shape => SyncShape.list;
  @override
  SyncGranularity get granularity => SyncGranularity.record;
  @override
  List<String> get boxNames => const ['motivationPointsTransactions'];

  Box<MotivationPointsTransactionModel> get _box =>
      Hive.box<MotivationPointsTransactionModel>(
        'motivationPointsTransactions',
      );

  @override
  Map<String, Map<String, dynamic>> readLocal() => {
        for (final t in _box.values)
          if (t.id.isNotEmpty) t.id: SoloSnapshotCodec.ledgerToMap(t),
      };

  @override
  DateTime? firstSeenAt(Map<String, dynamic> data) =>
      SoloSnapshotCodec.asDate(data['createdAt']);

  @override
  Future<void> applyRemote(Map<String, Map<String, dynamic>> records) async {
    for (final raw in records.values) {
      final tx = SoloSnapshotCodec.ledgerFromMap(raw);
      if (tx.id.isEmpty) continue;
      await _box.put(tx.id, tx);
    }
  }
}
