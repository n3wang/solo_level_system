import 'package:flutter_test/flutter_test.dart';
import 'package:solo_level_system/constants/heatmap_layout.dart';
import 'package:solo_level_system/models/journal_entry_model.dart';
import 'package:solo_level_system/models/workout_session_model.dart';
import 'package:solo_level_system/utils/journal_service.dart';
import 'package:solo_level_system/utils/set_week_activity.dart';

void main() {
  group('SetWeekActivityBuilder', () {
    final now = DateTime(2026, 12, 11); // Friday
    final thisMonday = DateTime(2026, 12, 7);

    test('weekStartMonday uses ISO Monday', () {
      expect(
        SetWeekActivityBuilder.weekStartMonday(DateTime(2026, 12, 11)),
        DateTime(2026, 12, 7),
      );
      expect(
        SetWeekActivityBuilder.weekStartMonday(DateTime(2026, 12, 7)),
        DateTime(2026, 12, 7),
      );
    });

    test('pastWeekStarts ends on the current week', () {
      final weeks = SetWeekActivityBuilder.pastWeekStarts(now: now, count: 4);
      expect(weeks, hasLength(4));
      expect(weeks.last, thisMonday);
      expect(weeks.first, DateTime(2026, 11, 16));
    });

    test(
      'aggregates completed set minutes per week and ignores other sets',
      () {
        final sessions = [
          _session(
            id: 's1',
            setId: 'set-a',
            start: DateTime(2026, 12, 8, 10),
            minutes: 40,
          ),
          _session(
            id: 's2',
            setId: 'set-a',
            start: DateTime(2026, 12, 9, 10),
            minutes: 20,
          ),
          _session(
            id: 's3',
            setId: 'set-b',
            start: DateTime(2026, 12, 8, 10),
            minutes: 99,
          ),
          _session(
            id: 's4',
            setId: 'set-a',
            start: DateTime(2026, 11, 24, 10),
            minutes: 30,
          ),
          _session(
            id: 's5',
            setId: 'set-a',
            start: DateTime(2026, 12, 8, 18),
            minutes: 15,
            completed: false,
          ),
        ];

        final weeks = SetWeekActivityBuilder.build(
          now: now,
          weekCount: 4,
          setId: 'set-a',
          setName: 'Lower Body Gym',
          sessions: sessions,
          journalEntries: const [],
        );

        expect(weeks, hasLength(4));
        expect(weeks[3].weekStart, thisMonday);
        expect(weeks[3].minutes, 60);
        expect(weeks[3].sessionCount, 2);
        expect(weeks[1].minutes, 30);
        expect(weeks[0].hasActivity, isFalse);
      },
    );

    test('places journal photos on their week and alternates above/below', () {
      final parent = JournalEntryModel(
        id: 'js1',
        type: 'session',
        createdAt: DateTime(2026, 12, 8, 9),
        source: 'workout',
        projectName: 'Lower Body Gym',
        metadata: {JournalService.workoutSessionIdKey: 's1'},
      );
      final photoThisWeek = JournalEntryModel(
        id: 'p1',
        type: 'image',
        createdAt: DateTime(2026, 12, 8, 11),
        source: 'workout',
        mediaPath: '/tmp/this.jpg',
        metadata: {JournalService.parentSessionIdKey: 'js1'},
      );
      final olderSession = _session(
        id: 's-old',
        setId: 'set-a',
        start: DateTime(2026, 11, 18, 10),
        minutes: 25,
      );
      final photoOlder = JournalEntryModel(
        id: 'p2',
        type: 'image',
        createdAt: DateTime(2026, 11, 18, 12),
        source: 'workout',
        mediaPath: '/tmp/old.jpg',
        metadata: {},
      );

      final weeks = SetWeekActivityBuilder.build(
        now: now,
        weekCount: 4,
        setId: 'set-a',
        setName: 'Lower Body Gym',
        sessions: [
          _session(
            id: 's1',
            setId: 'set-a',
            start: DateTime(2026, 12, 8, 10),
            minutes: 40,
          ),
          olderSession,
        ],
        journalEntries: [parent, photoThisWeek, photoOlder],
      );

      final withPhotos = weeks.where((w) => w.photo != null).toList();
      expect(withPhotos, hasLength(2));
      expect(withPhotos.first.photo?.id, 'p2');
      expect(withPhotos.first.photoAbove, isTrue);
      expect(withPhotos.last.photo?.id, 'p1');
      expect(withPhotos.last.photoAbove, isFalse);
    });

    test('ignores photos from a different set', () {
      final otherParent = JournalEntryModel(
        id: 'js-other',
        type: 'session',
        createdAt: DateTime(2026, 12, 8, 9),
        source: 'workout',
        projectName: 'Upper Body',
        metadata: {JournalService.workoutSessionIdKey: 'other'},
      );
      final otherPhoto = JournalEntryModel(
        id: 'p-other',
        type: 'image',
        createdAt: DateTime(2026, 12, 8, 11),
        source: 'workout',
        mediaPath: '/tmp/other.jpg',
        metadata: {JournalService.parentSessionIdKey: 'js-other'},
      );

      final weeks = SetWeekActivityBuilder.build(
        now: now,
        weekCount: 2,
        setId: 'set-a',
        setName: 'Lower Body Gym',
        sessions: [
          _session(
            id: 's1',
            setId: 'set-a',
            start: DateTime(2026, 12, 8, 10),
            minutes: 40,
          ),
          _session(
            id: 'other',
            setId: 'set-b',
            start: DateTime(2026, 12, 8, 12),
            minutes: 40,
          ),
        ],
        journalEntries: [otherParent, otherPhoto],
      );

      expect(weeks.every((w) => w.photo == null), isTrue);
    });
  });

  group('HeatmapLayout.forWeeks', () {
    test('fits a compact strip of week squares', () {
      final layout = HeatmapLayout.forWeeks(320);
      expect(layout.cellCount, inInclusiveRange(10, 16));
      expect(layout.cellSize, inInclusiveRange(14, 20));
      expect(layout.totalWidth, lessThanOrEqualTo(320));
    });
  });
}

WorkoutSessionModel _session({
  required String id,
  required String setId,
  required DateTime start,
  required int minutes,
  bool completed = true,
}) {
  return WorkoutSessionModel(
    id: id,
    routineId: setId,
    routineName: 'Set',
    startTime: start,
    durationMinutes: minutes,
    isCompleted: completed,
    status: completed ? 'completed' : 'cancelled',
    additionalData: {'setCategoryId': setId},
  );
}
