import 'package:solo_level_system/models/card_model.dart';
import 'package:solo_level_system/models/journal_entry_model.dart';
import 'package:solo_level_system/models/workout_session_model.dart';
import 'package:solo_level_system/utils/card_repository.dart';
import 'package:solo_level_system/utils/journal_service.dart';
import 'package:solo_level_system/utils/stats_breakdown.dart';

/// One past week of activity for a workout set, optionally with a journal photo.
class SetWeekActivity {
  const SetWeekActivity({
    required this.weekStart,
    required this.minutes,
    required this.sessionCount,
    this.photo,
    this.photoAbove = true,
  });

  /// Monday of this week (date-only).
  final DateTime weekStart;
  final int minutes;
  final int sessionCount;
  final JournalEntryModel? photo;

  /// When true the photo mini-card sits above the heatmap square; otherwise below.
  final bool photoAbove;

  bool get hasActivity => sessionCount > 0 || minutes > 0;
  DateTime get weekEnd => weekStart.add(const Duration(days: 7));
}

class SetWeekActivityBuilder {
  SetWeekActivityBuilder._();

  static DateTime weekStartMonday(DateTime day) {
    final date = DateTime(day.year, day.month, day.day);
    return date.subtract(Duration(days: date.weekday - DateTime.monday));
  }

  /// Oldest → newest, last item is the week containing [now].
  static List<DateTime> pastWeekStarts({
    required DateTime now,
    required int count,
  }) {
    if (count <= 0) return const [];
    final thisWeek = weekStartMonday(now);
    return List<DateTime>.generate(
      count,
      (i) => thisWeek.subtract(Duration(days: 7 * (count - 1 - i))),
    );
  }

  static bool sessionBelongsToSet(WorkoutSessionModel session, String setId) {
    return workoutSetGroupId(session.additionalData, session.routineId) ==
        setId;
  }

  /// Workout journal photo that belongs to [setId] (parent session, or same-day set).
  static bool photoBelongsToSet({
    required JournalEntryModel photo,
    required String setId,
    required String setName,
    required Map<String, WorkoutSessionModel> sessionsById,
    required Map<String, JournalEntryModel> journalById,
    required Set<String> daysWithSetSessions,
  }) {
    if (!photo.isImage) return false;
    if (photo.source != 'workout') return false;
    final path = photo.mediaPath;
    if (path == null || path.isEmpty) return false;

    final parentId = JournalService.parentSessionIdOf(photo);
    if (parentId != null) {
      final parent = journalById[parentId];
      if (parent != null) {
        final workoutId = JournalService.workoutSessionIdOf(parent);
        if (workoutId != null) {
          final session = sessionsById[workoutId];
          if (session != null) {
            return sessionBelongsToSet(session, setId);
          }
        }
        if (parent.source == 'workout') {
          final name = (parent.projectName ?? '').trim();
          if (name.isNotEmpty) return name == setName.trim();
        }
      }
    }

    return daysWithSetSessions.contains(JournalService.dayKey(photo.createdAt));
  }

  static CatalogCard catalogCardForPhoto(JournalEntryModel photo) {
    return CatalogCard(
      id: photo.id,
      type: CardType.collection,
      title: '',
      description: '',
      category: 'journal',
      pointsCost: 0,
      isAcquired: true,
      localImagePath: photo.mediaPath,
    );
  }

  static List<SetWeekActivity> build({
    required DateTime now,
    required int weekCount,
    required String setId,
    required String setName,
    required Iterable<WorkoutSessionModel> sessions,
    required Iterable<JournalEntryModel> journalEntries,
  }) {
    final weeks = pastWeekStarts(now: now, count: weekCount);
    if (weeks.isEmpty) return const [];

    final setSessions = sessions
        .where((s) => sessionBelongsToSet(s, setId) && s.isCompleted)
        .toList();
    final sessionsById = {for (final s in sessions) s.id: s};
    final journalById = {for (final e in journalEntries) e.id: e};
    final daysWithSetSessions = <String>{
      for (final s in setSessions) JournalService.dayKey(s.startTime),
    };

    final photosByWeek = <DateTime, JournalEntryModel>{};
    for (final entry in journalEntries) {
      if (!photoBelongsToSet(
        photo: entry,
        setId: setId,
        setName: setName,
        sessionsById: sessionsById,
        journalById: journalById,
        daysWithSetSessions: daysWithSetSessions,
      )) {
        continue;
      }
      final week = weekStartMonday(entry.createdAt);
      final existing = photosByWeek[week];
      if (existing == null || entry.createdAt.isAfter(existing.createdAt)) {
        photosByWeek[week] = entry;
      }
    }

    final photoWeeks = weeks.where(photosByWeek.containsKey).toList();
    final photoAboveByWeek = <DateTime, bool>{};
    for (var i = 0; i < photoWeeks.length; i++) {
      photoAboveByWeek[photoWeeks[i]] = i.isEven;
    }

    return [
      for (final week in weeks)
        SetWeekActivity(
          weekStart: week,
          minutes: _minutesInWeek(setSessions, week),
          sessionCount: _sessionCountInWeek(setSessions, week),
          photo: photosByWeek[week],
          photoAbove: photoAboveByWeek[week] ?? true,
        ),
    ];
  }

  static bool _inWeek(DateTime time, DateTime weekStart) {
    final end = weekStart.add(const Duration(days: 7));
    return !time.isBefore(weekStart) && time.isBefore(end);
  }

  static int _minutesInWeek(
    Iterable<WorkoutSessionModel> sessions,
    DateTime weekStart,
  ) {
    return sessions
        .where((s) => _inWeek(s.startTime, weekStart))
        .fold<int>(0, (sum, s) => sum + s.durationMinutes);
  }

  static int _sessionCountInWeek(
    Iterable<WorkoutSessionModel> sessions,
    DateTime weekStart,
  ) {
    return sessions.where((s) => _inWeek(s.startTime, weekStart)).length;
  }
}
