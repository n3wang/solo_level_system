import 'package:hive/hive.dart';
import 'package:solo_level_system/models/exercise_model.dart';
import 'package:solo_level_system/models/workout_session_model.dart';
import 'package:solo_level_system/models/workout_set_model.dart';

/// Durable in-progress workout snapshot so sessions survive app kill.
class ActiveWorkoutPersistence {
  ActiveWorkoutPersistence._();

  static const sessionsBoxName = 'workoutSessions';
  static const flagsBoxName = 'app_init_flags';
  static const activeSessionIdKey = 'activeWorkoutSessionId';
  static const snapshotKey = 'inProgressSnapshot';

  static Future<Box> _flagsBox() async {
    if (!Hive.isBoxOpen(flagsBoxName)) {
      await Hive.openBox(flagsBoxName);
    }
    return Hive.box(flagsBoxName);
  }

  static Future<Box<WorkoutSessionModel>> _sessionsBox() async {
    if (!Hive.isBoxOpen(sessionsBoxName)) {
      await Hive.openBox<WorkoutSessionModel>(sessionsBoxName);
    }
    return Hive.box<WorkoutSessionModel>(sessionsBoxName);
  }

  static Map<String, dynamic>? readSnapshot(WorkoutSessionModel session) {
    final raw = session.additionalData[snapshotKey];
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
    return null;
  }

  static bool hasInProgressSnapshot(WorkoutSessionModel session) {
    final snap = readSnapshot(session);
    if (snap == null) return false;
    final sets = snap['exerciseSets'];
    return sets is Map && sets.isNotEmpty;
  }

  /// Writes full session progress + points [activeSessionIdKey] at this session.
  static Future<void> persistActiveWorkoutSnapshot({
    required WorkoutSessionModel session,
    required List<ExerciseModel> exercises,
    required Map<String, List<WorkoutSetModel>> exerciseSets,
    required int currentExerciseIndex,
    required Map<String, int> selectedSetIndex,
    required Duration elapsed,
    required bool isPaused,
    required int defaultRestSeconds,
    required bool useLetterSetLabels,
    bool sequentialMode = true,
    bool markPaused = false,
  }) async {
    final setsData = <String, dynamic>{};
    final completedCounts = <String, int>{};
    var totalCompleted = 0;

    exerciseSets.forEach((exerciseId, sets) {
      var done = 0;
      setsData[exerciseId] = sets.map((set) {
        if (set.isCompleted) {
          done++;
          totalCompleted++;
        }
        return {
          'id': set.id,
          'exerciseId': set.exerciseId,
          'reps': set.reps,
          'measurementType': set.measurementType,
          'value': set.value,
          'restTimeSeconds': set.restTimeSeconds,
          'isCompleted': set.isCompleted,
          'completedAt': set.completedAt?.toIso8601String(),
          'notes': set.notes,
        };
      }).toList();
      completedCounts[exerciseId] = done;
    });

    final snapshot = <String, dynamic>{
      'updatedAt': DateTime.now().toIso8601String(),
      'exerciseIds': exercises.map((e) => e.id).toList(),
      'currentExerciseIndex': currentExerciseIndex.clamp(
        0,
        exercises.isEmpty ? 0 : exercises.length - 1,
      ),
      'selectedSetIndex': Map<String, int>.from(selectedSetIndex),
      'elapsedSeconds': elapsed.inSeconds,
      'isPaused': isPaused || markPaused,
      'defaultRestSeconds': defaultRestSeconds,
      'useLetterSetLabels': useLetterSetLabels,
      'sequentialMode': sequentialMode,
      'exerciseSets': setsData,
    };

    session.status = markPaused || isPaused ? 'paused' : 'active';
    session.isCompleted = false;
    session.durationMinutes = elapsed.inMinutes;
    session.totalSetsCompleted = totalCompleted;
    session.exerciseCompletedSets = completedCounts;
    session.completedExerciseIds = exercises
        .where((ex) {
          final sets = exerciseSets[ex.id] ?? const <WorkoutSetModel>[];
          return sets.isNotEmpty && sets.every((s) => s.isCompleted);
        })
        .map((e) => e.id)
        .toList();
    session.additionalData = Map<String, dynamic>.from(session.additionalData)
      ..[snapshotKey] = snapshot
      ..['exerciseSets'] = setsData;

    final sessions = await _sessionsBox();
    await sessions.put(session.id, session);

    final flags = await _flagsBox();
    await flags.put(activeSessionIdKey, session.id);
  }

  static Future<ActiveWorkoutResumeData?> loadActive() async {
    final flags = await _flagsBox();
    final id = flags.get(activeSessionIdKey) as String?;
    if (id == null || id.isEmpty) return null;

    final sessions = await _sessionsBox();
    final session = sessions.get(id);
    if (session == null) {
      await flags.delete(activeSessionIdKey);
      return null;
    }
    if (session.status != 'active' && session.status != 'paused') {
      await flags.delete(activeSessionIdKey);
      return null;
    }
    if (!hasInProgressSnapshot(session)) {
      await flags.delete(activeSessionIdKey);
      return null;
    }

    final snap = readSnapshot(session)!;
    final exerciseIds = (snap['exerciseIds'] as List? ?? const [])
        .map((e) => e.toString())
        .toList();

    if (!Hive.isBoxOpen('exercises')) {
      await Hive.openBox<ExerciseModel>('exercises');
    }
    final exercisesBox = Hive.box<ExerciseModel>('exercises');
    final exercises = <ExerciseModel>[];
    for (final exerciseId in exerciseIds) {
      final exercise = exercisesBox.get(exerciseId);
      if (exercise != null) exercises.add(exercise);
    }
    if (exercises.isEmpty) {
      await flags.delete(activeSessionIdKey);
      return null;
    }

    final setCategoryId =
        session.additionalData['setCategoryId'] as String? ?? session.routineId;

    return ActiveWorkoutResumeData(
      session: session,
      exercises: exercises,
      setCategoryId: setCategoryId,
      currentExerciseIndex:
          (snap['currentExerciseIndex'] as num?)?.toInt() ?? 0,
      sequentialMode: snap['sequentialMode'] as bool? ?? true,
      elapsedSeconds: (snap['elapsedSeconds'] as num?)?.toInt() ?? 0,
      isPaused: snap['isPaused'] as bool? ?? session.isPaused,
      defaultRestSeconds: (snap['defaultRestSeconds'] as num?)?.toInt() ?? 60,
      useLetterSetLabels: snap['useLetterSetLabels'] as bool? ?? false,
      selectedSetIndex: _stringIntMap(snap['selectedSetIndex']),
      exerciseSets: decodeExerciseSets(snap['exerciseSets']),
    );
  }

  static Map<String, List<WorkoutSetModel>> decodeExerciseSets(dynamic raw) {
    final result = <String, List<WorkoutSetModel>>{};
    if (raw is! Map) return result;
    raw.forEach((key, value) {
      final exerciseId = key.toString();
      if (value is! List) return;
      result[exerciseId] = value.map((item) {
        final map = Map<String, dynamic>.from(item as Map);
        return WorkoutSetModel(
          id: map['id']?.toString() ?? '${exerciseId}_set',
          exerciseId: map['exerciseId']?.toString() ?? exerciseId,
          reps: (map['reps'] as num?)?.toInt() ?? 0,
          measurementType: map['measurementType']?.toString() ?? 'kg',
          value: (map['value'] as num?)?.toDouble(),
          restTimeSeconds: (map['restTimeSeconds'] as num?)?.toInt() ?? 60,
          isCompleted: map['isCompleted'] == true,
          completedAt: map['completedAt'] != null
              ? DateTime.tryParse(map['completedAt'].toString())
              : null,
          notes: map['notes']?.toString(),
        );
      }).toList();
    });
    return result;
  }

  static Map<String, int> _stringIntMap(dynamic raw) {
    if (raw is! Map) return {};
    return raw.map(
      (key, value) => MapEntry(key.toString(), (value as num?)?.toInt() ?? 0),
    );
  }

  /// Clears the active pointer. Optionally marks the session cancelled.
  static Future<void> clearActive({
    String? sessionId,
    bool markCancelled = false,
  }) async {
    final flags = await _flagsBox();
    final activeId = flags.get(activeSessionIdKey) as String?;
    final id = sessionId ?? activeId;
    if (activeId != null && (sessionId == null || sessionId == activeId)) {
      await flags.delete(activeSessionIdKey);
    }
    if (id == null || !markCancelled) return;

    final sessions = await _sessionsBox();
    final session = sessions.get(id);
    if (session == null) return;
    session.status = 'cancelled';
    session.endTime = DateTime.now();
    session.additionalData = Map<String, dynamic>.from(session.additionalData)
      ..remove(snapshotKey);
    await sessions.put(id, session);
  }

  /// After a finished workout: drop active pointer and in-progress snapshot.
  static Future<void> markCompleted(WorkoutSessionModel session) async {
    session.additionalData = Map<String, dynamic>.from(session.additionalData)
      ..remove(snapshotKey);
    final flags = await _flagsBox();
    final activeId = flags.get(activeSessionIdKey) as String?;
    if (activeId == session.id) {
      await flags.delete(activeSessionIdKey);
    }
  }
}

class ActiveWorkoutResumeData {
  final WorkoutSessionModel session;
  final List<ExerciseModel> exercises;
  final String setCategoryId;
  final int currentExerciseIndex;
  final bool sequentialMode;
  final int elapsedSeconds;
  final bool isPaused;
  final int defaultRestSeconds;
  final bool useLetterSetLabels;
  final Map<String, int> selectedSetIndex;
  final Map<String, List<WorkoutSetModel>> exerciseSets;

  const ActiveWorkoutResumeData({
    required this.session,
    required this.exercises,
    required this.setCategoryId,
    required this.currentExerciseIndex,
    required this.sequentialMode,
    required this.elapsedSeconds,
    required this.isPaused,
    required this.defaultRestSeconds,
    required this.useLetterSetLabels,
    required this.selectedSetIndex,
    required this.exerciseSets,
  });
}
