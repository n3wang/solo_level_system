import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:hive_test/hive_test.dart';
import 'package:solo_level_system/models/run_session.dart';
import 'package:solo_level_system/models/workout_session_model.dart';
import 'package:solo_level_system/utils/run_session_store.dart';

void main() {
  final start = DateTime.utc(2026, 12, 15, 12);

  RunSession openSession() {
    return RunSession(
      id: 'run-1',
      startedAt: start,
      lastAliveAt: start,
      startedElapsedRealtimeMs: 50_000,
    );
  }

  group('elapsed time', () {
    test('counts wall time from the start', () {
      final session = openSession();
      expect(
        session.elapsedAt(start.add(const Duration(minutes: 12, seconds: 5))),
        const Duration(minutes: 12, seconds: 5),
      );
    });

    test('pause freezes the clock until resume', () {
      final session = openSession();
      session.beginPause(start.add(const Duration(seconds: 10)));
      expect(
        session.elapsedAt(start.add(const Duration(seconds: 25))),
        const Duration(seconds: 10),
      );

      session.endPause(start.add(const Duration(seconds: 25)));
      expect(
        session.elapsedAt(start.add(const Duration(seconds: 40))),
        const Duration(seconds: 25),
      );
    });

    test('a backwards clock does not produce a negative duration', () {
      final session = openSession();
      expect(
        session.elapsedAt(start.subtract(const Duration(minutes: 1))),
        Duration.zero,
      );
    });

    test('reboot is a backwards monotonic clock', () {
      expect(
        RunSession.deviceRebooted(
          startedElapsedRealtimeMs: 80_000,
          nowElapsedRealtimeMs: 1_000,
        ),
        isTrue,
      );
      expect(
        RunSession.deviceRebooted(
          startedElapsedRealtimeMs: 80_000,
          nowElapsedRealtimeMs: 90_000,
        ),
        isFalse,
      );
      expect(
        RunSession.deviceRebooted(
          startedElapsedRealtimeMs: null,
          nowElapsedRealtimeMs: 1,
        ),
        isFalse,
      );
    });
  });

  group('track', () {
    test('sums a normal segment and drops a bad fix', () {
      final session = openSession();
      final first = TrackPoint(at: start, lat: 0, lng: 0, accuracyMeters: 5);
      final second = TrackPoint(
        at: start.add(const Duration(seconds: 20)),
        lat: 0,
        lng: 0.001,
        accuracyMeters: 5,
      );
      final poor = TrackPoint(
        at: start.add(const Duration(seconds: 40)),
        lat: 0,
        lng: 0.002,
        accuracyMeters: 80,
      );
      session.addTrackPoint(first);
      session.addTrackPoint(second);
      session.addTrackPoint(poor);

      expect(session.points, hasLength(2));
      expect(session.gpsDistanceMeters, greaterThan(100));
      expect(session.gpsDistanceMeters, lessThan(130));
      expect(session.distanceSource, 'gps');
    });

    test('a long gap adds no straight-line distance', () {
      final session = openSession();
      session.addTrackPoint(TrackPoint(at: start, lat: 0, lng: 0));
      session.addTrackPoint(
        TrackPoint(
          at: start.add(const Duration(minutes: 5)),
          lat: 0.01,
          lng: 0,
        ),
      );
      expect(session.gpsDistanceMeters, 0);
      expect(session.points.last.startsSegment, isTrue);
      expect(RunSession.segmentsOf(session.points), isEmpty);
    });

    test('an impossible jump is dropped', () {
      final session = openSession();
      session.addTrackPoint(TrackPoint(at: start, lat: 0, lng: 0));
      session.addTrackPoint(
        TrackPoint(
          at: start.add(const Duration(seconds: 2)),
          lat: 0.01,
          lng: 0,
        ),
      );
      expect(session.points, hasLength(1));
    });
  });

  group('steps', () {
    test('delta from the boot counter survives later readings', () {
      final session = openSession();
      session.applyStepCounter(1000);
      session.applyStepCounter(1250);
      expect(session.steps, 250);
      expect(session.distanceSource, 'steps');
    });

    test('a counter reset keeps steps already counted', () {
      final session = openSession();
      session.applyStepCounter(1000);
      session.applyStepCounter(1100);
      session.applyStepCounter(20);
      session.applyStepCounter(35);
      expect(session.steps, 115);
    });

    test('steps during pause are not counted', () {
      final session = openSession();
      session.applyStepCounter(1000);
      session.applyStepCounter(1100);
      session.beginPause(
        start.add(const Duration(minutes: 1)),
        latestStepReading: 1100,
      );
      session.endPause(
        start.add(const Duration(minutes: 2)),
        latestStepReading: 1300,
      );
      session.applyStepCounter(1350);
      expect(session.steps, 150);
    });
  });

  group('store', () {
    setUp(() async {
      await setUpTestHive();
      if (!Hive.isAdapterRegistered(7)) {
        Hive.registerAdapter(WorkoutSessionModelAdapter());
      }
    });

    tearDown(() async {
      await tearDownTestHive();
    });

    test('start, pause, and finish survive a reload', () async {
      final store = RunSessionStore.instance;
      final session = await store.start(startedElapsedRealtimeMs: 10);
      session.beginPause(session.startedAt.add(const Duration(seconds: 30)));
      await store.save(session);

      final loaded = await store.loadActive();
      expect(loaded, isNotNull);
      expect(loaded!.status, 'paused');
      expect(loaded.startedElapsedRealtimeMs, 10);

      loaded.endPause(loaded.startedAt.add(const Duration(seconds: 45)));
      final finished = await store.finish(
        loaded,
        endedAt: loaded.startedAt.add(const Duration(minutes: 2)),
        status: 'completed',
      );

      expect(await store.loadActive(), isNull);
      expect(
        finished.elapsedAt(finished.endedAt!),
        const Duration(seconds: 105),
      );

      final history = Hive.box<WorkoutSessionModel>('workoutSessions');
      final workout = history.get(finished.workoutSessionId);
      expect(workout, isNotNull);
      expect(workout!.routineName, 'Run');
      expect(workout.additionalData['kind'], 'run');
      expect(workout.additionalData['elapsedSeconds'], 105);
    });

    test('discard leaves no history row', () async {
      final store = RunSessionStore.instance;
      final session = await store.start();
      await store.discard(session);
      expect(await store.loadActive(), isNull);
      if (!Hive.isBoxOpen('workoutSessions')) {
        await Hive.openBox<WorkoutSessionModel>('workoutSessions');
      }
      expect(Hive.box<WorkoutSessionModel>('workoutSessions').isEmpty, isTrue);
    });
  });
}
