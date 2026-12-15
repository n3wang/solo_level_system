import 'dart:math' as math;

import 'package:hive/hive.dart';
import 'package:solo_level_system/models/run_session.dart';
import 'package:solo_level_system/models/workout_session_model.dart';
import 'package:solo_level_system/utils/run_platform.dart';
import 'package:uuid/uuid.dart';

/// Durable run snapshot. The active id lives in `app_init_flags`, the body
/// in `runSessions`. A finished run also becomes a workout history row.
class RunSessionStore {
  RunSessionStore._();

  static final RunSessionStore instance = RunSessionStore._();
  static const _uuid = Uuid();

  static const sessionsBoxName = 'runSessions';
  static const flagsBoxName = 'app_init_flags';
  static const sessionsHistoryBoxName = 'workoutSessions';
  static const activeSessionIdKey = 'activeRunSessionId';

  Future<void> _chain = Future<void>.value();

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final result = _chain.then((_) => action());
    _chain = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<Box> _flags() async {
    if (!Hive.isBoxOpen(flagsBoxName)) {
      await Hive.openBox(flagsBoxName);
    }
    return Hive.box(flagsBoxName);
  }

  Future<Box> _sessions() async {
    if (!Hive.isBoxOpen(sessionsBoxName)) {
      await Hive.openBox(sessionsBoxName);
    }
    return Hive.box(sessionsBoxName);
  }

  Future<Box<WorkoutSessionModel>> _history() async {
    if (!Hive.isBoxOpen(sessionsHistoryBoxName)) {
      await Hive.openBox<WorkoutSessionModel>(sessionsHistoryBoxName);
    }
    return Hive.box<WorkoutSessionModel>(sessionsHistoryBoxName);
  }

  Future<void> ensureOpen() async {
    await _flags();
    await _sessions();
  }

  Future<void> save(RunSession session) {
    return _enqueue(() async {
      final box = await _sessions();
      final existing = box.get(session.id);
      if (existing is Map) {
        final stored = existing['status'];
        final incomingOpen =
            session.status == 'active' || session.status == 'paused';
        if (incomingOpen &&
            (stored == 'completed' ||
                stored == 'interrupted' ||
                stored == 'discarded')) {
          return;
        }
      }
      await box.put(session.id, session.toMap());
    });
  }

  Future<RunSession> start({int? startedElapsedRealtimeMs}) {
    return _enqueue(() async {
      final now = DateTime.now();
      final session = RunSession(
        id: _uuid.v4(),
        startedAt: now,
        lastAliveAt: now,
        startedElapsedRealtimeMs: startedElapsedRealtimeMs,
      );
      final box = await _sessions();
      await box.put(session.id, session.toMap());
      final flags = await _flags();
      await flags.put(activeSessionIdKey, session.id);
      return session;
    });
  }

  RunSession? readActiveSync() {
    if (!Hive.isBoxOpen(flagsBoxName) || !Hive.isBoxOpen(sessionsBoxName)) {
      return null;
    }
    final id = Hive.box(flagsBoxName).get(activeSessionIdKey);
    if (id is! String || id.isEmpty) return null;
    final raw = Hive.box(sessionsBoxName).get(id);
    if (raw is! Map) return null;
    final session = RunSession.fromMap(raw);
    if (!session.isOpen) return null;
    return session;
  }

  Future<RunSession?> loadActive() async {
    final flags = await _flags();
    final id = flags.get(activeSessionIdKey);
    if (id is! String || id.isEmpty) return null;
    final box = await _sessions();
    final raw = box.get(id);
    if (raw is! Map) {
      await flags.delete(activeSessionIdKey);
      return null;
    }
    final session = RunSession.fromMap(raw);
    if (!session.isOpen) {
      await flags.delete(activeSessionIdKey);
      return null;
    }
    return session;
  }

  Future<RunSession> finish(
    RunSession session, {
    required DateTime endedAt,
    required String status,
  }) async {
    session.seal(endedAt: endedAt, status: status);
    final iosSteps = await RunPlatform.stepsSince(session.startedAt);
    if (iosSteps != null) session.steps = iosSteps;
    await save(session);
    await _writeHistory(session);
    await _clearActive(session.id);
    return session;
  }

  Future<void> discard(RunSession session) async {
    session.seal(endedAt: session.lastAliveAt, status: 'discarded');
    await save(session);
    await _clearActive(session.id);
  }

  Future<void> _clearActive(String id) async {
    final flags = await _flags();
    if (flags.get(activeSessionIdKey) == id) {
      await flags.delete(activeSessionIdKey);
    }
  }

  Future<void> _writeHistory(RunSession session) async {
    final history = await _history();
    final existingId = session.workoutSessionId;
    if (existingId != null && history.get(existingId) != null) return;

    final ended = session.endedAt ?? session.lastAliveAt;
    final seconds = session.elapsedAt(ended).inSeconds;
    final workoutId = _uuid.v4();
    session.workoutSessionId = workoutId;
    final distance = session.displayDistanceMeters;
    final workout = WorkoutSessionModel(
      id: workoutId,
      routineId: 'run',
      routineName: 'Run',
      startTime: session.startedAt,
      endTime: ended,
      durationMinutes: seconds == 0 ? 0 : math.max(1, seconds ~/ 60),
      isCompleted: true,
      status: 'completed',
      location: 'outdoor',
      tags: const ['run'],
      additionalData: {
        'kind': 'run',
        'elapsedSeconds': seconds,
        'distanceMeters': distance,
        'distanceSource': session.distanceSource,
        'steps': session.steps,
        'runStatus': session.status,
        'pointCount': session.points.length,
      },
    );
    await history.put(workoutId, workout);
    await save(session);
  }
}
