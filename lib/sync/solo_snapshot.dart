import 'package:solo_level_system/models/card_acquisition_settings.dart';
import 'package:solo_level_system/models/card_model.dart';
import 'package:solo_level_system/models/config_model.dart';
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
import 'package:solo_level_system/models/workout_set_model.dart';
import 'package:solo_level_system/models/exercise_model.dart';

/// 1: whole-snapshot sync. 2: delta uploads with per-record `updatedAt` and
/// per-field `fieldUpdatedAt` stamps from SyncChangeTracker (d005 phase 0).
const int soloSnapshotSchemaVersion = 2;

class SoloSnapshotCodec {
  static Map<String, dynamic> encode({
    required String installId,
    required UserSettingsModel settings,
    required UserProgressModel progress,
    required Iterable<ProjectModel> projects,
    required Iterable<PomodoroModel> pomodoros,
    required Iterable<WorkoutSessionModel> workouts,
    required Iterable<String> earnedCardIds,
    Iterable<JournalEntryModel> journalEntries = const [],
  }) {
    final now = DateTime.now().toUtc().toIso8601String();
    return {
      'schemaVersion': soloSnapshotSchemaVersion,
      'installId': installId,
      'updatedAt': now,
      'settings': settingsToMap(settings)..['updatedAt'] = now,
      'progress': progressToMap(progress)..['updatedAt'] = now,
      'projects': projects.map(projectToMap).toList(),
      'pomodoros': pomodoros.map(pomodoroToMap).toList(),
      'workouts': workouts.map(workoutToMap).toList(),
      'earnedCardIds': earnedCardIds.toList(),
      'journalEntries': journalEntries.map(journalEntryToMap).toList(),
    };
  }

  static Map<String, dynamic> asStringKeyedMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return raw.map((k, v) => MapEntry(k.toString(), v));
    }
    return <String, dynamic>{};
  }

  static List<dynamic> asList(dynamic raw) {
    if (raw is List) return raw;
    return const [];
  }

  static String? asString(dynamic raw) => raw?.toString();

  static int asInt(dynamic raw, [int fallback = 0]) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString() ?? '') ?? fallback;
  }

  static double? asDouble(dynamic raw) {
    if (raw == null) return null;
    if (raw is double) return raw;
    if (raw is num) return raw.toDouble();
    return double.tryParse(raw.toString());
  }

  static bool asBool(dynamic raw, [bool fallback = false]) {
    if (raw is bool) return raw;
    if (raw is String) {
      return raw.toLowerCase() == 'true' || raw == '1';
    }
    return fallback;
  }

  static DateTime? asDate(dynamic raw) {
    if (raw is DateTime) return raw;
    if (raw is String && raw.isNotEmpty) return DateTime.tryParse(raw);
    return null;
  }

  static Map<String, dynamic> settingsToMap(UserSettingsModel s) {
    return {
      'theme': s.theme,
      'primaryColor': s.primaryColor,
      'colorPalette': s.colorPalette,
      'defaultWorkMinutes': s.defaultWorkMinutes,
      'defaultBreakMinutes': s.defaultBreakMinutes,
      'autoStartBreaks': s.autoStartBreaks,
      'autoStartWork': s.autoStartWork,
      'enableNotifications': s.enableNotifications,
      'enableSounds': s.enableSounds,
      'notificationSound': s.notificationSound,
      'audioQuality': s.audioQuality,
      'audioFormat': s.audioFormat,
      'enableNoiseReduction': s.enableNoiseReduction,
      'playAudioDuringWork': s.playAudioDuringWork,
      'playAudioDuringBreaks': s.playAudioDuringBreaks,
      'language': s.language,
      'dateFormat': s.dateFormat,
      'timeFormat': s.timeFormat,
      'enableAnalytics': s.enableAnalytics,
      'autoOpenJournalAfterFocus': s.autoOpenJournalAfterFocus,
      'cardAcquisitionMode': s.cardAcquisitionMode,
      'sessionCompletionCardCount': s.sessionCompletionCardCount,
      'cardAcquireTiming': s.cardAcquireTiming,
      'rogueChallengeList': s.rogueChallengeList,
      'colorBackgroundBySessionMode': s.colorBackgroundBySessionMode,
      'publicProfileEnabled': s.publicProfileEnabled,
      'shareNonProjectSessions': s.shareNonProjectSessions,
      'shareJournalText': s.shareJournalText,
      'publicHandle': s.publicHandle,
      'keepAwakeDuringSession': s.keepAwakeDuringSession,
      'workoutRestSeconds': s.workoutRestSeconds,
      'workoutAutoStartRest': s.workoutAutoStartRest,
      'workoutVibrateOnRestEnd': s.workoutVibrateOnRestEnd,
      'workoutLetterSetLabels': s.workoutLetterSetLabels,
      'workoutWeightStep': s.workoutWeightStep,
      'workoutWeightUnit': s.workoutWeightUnit,
      'journalCampaignMode': s.journalCampaignMode,
      'journalScrollMode': s.journalScrollMode,
      'journalTaskMode': s.journalTaskMode,
      'journalFriendsVisibility': s.journalFriendsVisibility,
      // Omit when never configured so a fresh device cannot overwrite
      // another device's Focusmate link with empty defaults.
      if (s.focusmateLinkState == UserSettingsModel.focusmateLinkOn ||
          s.focusmateLinkState == UserSettingsModel.focusmateLinkOff) ...{
        'focusmateLinkState': s.focusmateLinkState,
        'focusmateApiKey':
            s.focusmateLinkState == UserSettingsModel.focusmateLinkOn
            ? s.focusmateApiKey
            : '',
        'focusmateDisplayName':
            s.focusmateLinkState == UserSettingsModel.focusmateLinkOn
            ? s.focusmateDisplayName
            : '',
      },
    };
  }

  static UserSettingsModel settingsFromMap(
    Map<String, dynamic> map, [
    UserSettingsModel? base,
  ]) {
    final s = base ?? UserSettingsModel();
    s.theme = asString(map['theme']) ?? s.theme;
    s.primaryColor = asString(map['primaryColor']) ?? s.primaryColor;
    s.colorPalette = asString(map['colorPalette']) ?? s.colorPalette;
    s.defaultWorkMinutes = asInt(
      map['defaultWorkMinutes'],
      s.defaultWorkMinutes,
    );
    s.defaultBreakMinutes = asInt(
      map['defaultBreakMinutes'],
      s.defaultBreakMinutes,
    );
    s.autoStartBreaks = asBool(map['autoStartBreaks'], s.autoStartBreaks);
    s.autoStartWork = asBool(map['autoStartWork'], s.autoStartWork);
    s.enableNotifications = asBool(
      map['enableNotifications'],
      s.enableNotifications,
    );
    s.enableSounds = asBool(map['enableSounds'], s.enableSounds);
    s.notificationSound =
        asString(map['notificationSound']) ?? s.notificationSound;
    s.audioQuality = asString(map['audioQuality']) ?? s.audioQuality;
    s.audioFormat = asString(map['audioFormat']) ?? s.audioFormat;
    s.enableNoiseReduction = asBool(
      map['enableNoiseReduction'],
      s.enableNoiseReduction,
    );
    s.playAudioDuringWork = asBool(
      map['playAudioDuringWork'],
      s.playAudioDuringWork,
    );
    s.playAudioDuringBreaks = asBool(
      map['playAudioDuringBreaks'],
      s.playAudioDuringBreaks,
    );
    s.language = asString(map['language']) ?? s.language;
    s.dateFormat = asString(map['dateFormat']) ?? s.dateFormat;
    s.timeFormat = asString(map['timeFormat']) ?? s.timeFormat;
    s.enableAnalytics = asBool(map['enableAnalytics'], s.enableAnalytics);
    s.autoOpenJournalAfterFocus = asBool(
      map['autoOpenJournalAfterFocus'],
      s.autoOpenJournalAfterFocus,
    );
    s.cardAcquisitionMode =
        asString(map['cardAcquisitionMode']) ?? s.cardAcquisitionMode;
    s.sessionCompletionCardCount = asInt(
      map['sessionCompletionCardCount'],
      s.sessionCompletionCardCount,
    );
    s.cardAcquireTiming =
        asString(map['cardAcquireTiming']) ?? s.cardAcquireTiming;
    final rogue = map['rogueChallengeList'];
    if (rogue is List) {
      s.rogueChallengeList = rogue.map((e) => e.toString()).toList();
    }
    s.colorBackgroundBySessionMode = asBool(
      map['colorBackgroundBySessionMode'],
      s.colorBackgroundBySessionMode,
    );
    s.publicProfileEnabled = asBool(
      map['publicProfileEnabled'],
      s.publicProfileEnabled,
    );
    s.shareNonProjectSessions = asBool(
      map['shareNonProjectSessions'],
      s.shareNonProjectSessions,
    );
    s.shareJournalText = asBool(map['shareJournalText'], s.shareJournalText);
    s.publicHandle = asString(map['publicHandle']) ?? s.publicHandle;
    s.keepAwakeDuringSession = asBool(
      map['keepAwakeDuringSession'],
      s.keepAwakeDuringSession,
    );
    s.workoutRestSeconds = asInt(
      map['workoutRestSeconds'],
      s.workoutRestSeconds,
    ).clamp(15, 600);
    s.workoutAutoStartRest = asBool(
      map['workoutAutoStartRest'],
      s.workoutAutoStartRest,
    );
    s.workoutVibrateOnRestEnd = asBool(
      map['workoutVibrateOnRestEnd'],
      s.workoutVibrateOnRestEnd,
    );
    s.workoutLetterSetLabels = asBool(
      map['workoutLetterSetLabels'],
      s.workoutLetterSetLabels,
    );
    final step = map['workoutWeightStep'];
    if (step is num && step > 0) s.workoutWeightStep = step.toDouble();
    final unit = asString(map['workoutWeightUnit']);
    if (unit == 'kg' || unit == 'lbs') s.workoutWeightUnit = unit!;
    s.journalCampaignMode = asBool(
      map['journalCampaignMode'],
      s.journalCampaignMode,
    );
    s.journalScrollMode = asBool(map['journalScrollMode'], s.journalScrollMode);
    s.journalTaskMode = asBool(map['journalTaskMode'], s.journalTaskMode);
    s.journalFriendsVisibility = asBool(
      map['journalFriendsVisibility'],
      s.journalFriendsVisibility,
    );
    if (map.containsKey('focusmateLinkState') ||
        map.containsKey('focusmateApiKey')) {
      final link = asString(map['focusmateLinkState']);
      final key = asString(map['focusmateApiKey']) ?? '';
      if (link == UserSettingsModel.focusmateLinkOff ||
          (link == null && key.isEmpty)) {
        s.focusmateLinkState = UserSettingsModel.focusmateLinkOff;
        s.focusmateApiKey = '';
        s.focusmateDisplayName = '';
      } else {
        s.focusmateLinkState = UserSettingsModel.focusmateLinkOn;
        s.focusmateApiKey = key;
        s.focusmateDisplayName =
            asString(map['focusmateDisplayName']) ?? s.focusmateDisplayName;
      }
    }
    s.rogueChallengeList = RogueChallengeDefaults.normalize(
      s.rogueChallengeList,
      includeDev: false,
    );
    return s;
  }

  static Map<String, dynamic> configToMap(ConfigModel c) {
    return {
      'playAudioOnRepeat': c.playAudioOnRepeat,
      'randomizeAudio': c.randomizeAudio,
      'showPhotoButton': c.showPhotoButton,
      'showAudioRecordButton': c.showAudioRecordButton,
    };
  }

  static ConfigModel configFromMap(
    Map<String, dynamic> map, [
    ConfigModel? base,
  ]) {
    final c = base ?? ConfigModel();
    c.playAudioOnRepeat = asBool(map['playAudioOnRepeat'], c.playAudioOnRepeat);
    c.randomizeAudio = asBool(map['randomizeAudio'], c.randomizeAudio);
    c.showPhotoButton = asBool(map['showPhotoButton'], c.showPhotoButton);
    c.showAudioRecordButton = asBool(
      map['showAudioRecordButton'],
      c.showAudioRecordButton,
    );
    return c;
  }

  static Map<String, dynamic> progressToMap(UserProgressModel p) {
    return {
      'availablePoints': p.availablePoints,
      'totalPointsEarned': p.totalPointsEarned,
      'totalPointsSpent': p.totalPointsSpent,
      'totalPomodoroSessions': p.totalPomodoroSessions,
      'lastSessionDate': p.lastSessionDate?.toIso8601String(),
      'currentStreak': p.currentStreak,
      'longestStreak': p.longestStreak,
      'dailySessionCount': p.dailySessionCount,
      'weeklyStats': p.weeklyStats,
    };
  }

  static UserProgressModel progressFromMap(
    Map<String, dynamic> map, [
    UserProgressModel? base,
  ]) {
    final p = base ?? UserProgressModel();
    p.availablePoints = asInt(map['availablePoints'], p.availablePoints);
    p.totalPointsEarned = asInt(map['totalPointsEarned'], p.totalPointsEarned);
    p.totalPointsSpent = asInt(map['totalPointsSpent'], p.totalPointsSpent);
    p.totalPomodoroSessions = asInt(
      map['totalPomodoroSessions'],
      p.totalPomodoroSessions,
    );
    p.lastSessionDate = asDate(map['lastSessionDate']) ?? p.lastSessionDate;
    p.currentStreak = asInt(map['currentStreak'], p.currentStreak);
    p.longestStreak = asInt(map['longestStreak'], p.longestStreak);
    p.dailySessionCount = _stringIntMap(
      map['dailySessionCount'],
      p.dailySessionCount,
    );
    p.weeklyStats = _stringIntMap(map['weeklyStats'], p.weeklyStats);
    return p;
  }

  static Map<String, dynamic> projectToMap(ProjectModel p) {
    return {
      'clientId': p.id,
      'id': p.id,
      'name': p.name,
      'description': p.description,
      'color': p.color,
      'iconName': p.iconName,
      'isActive': p.isActive,
      'createdAt': p.createdAt.toIso8601String(),
      'archivedAt': p.archivedAt?.toIso8601String(),
      'habitIds': p.habitIds,
      'weeklyPomodoroTargets': p.weeklyPomodoroTargets.map(
        (k, v) => MapEntry(k.toString(), v),
      ),
      'activeDays': p.activeDays,
      'totalCompletedPomodoros': p.totalCompletedPomodoros,
      'lastWorkedOn': p.lastWorkedOn?.toIso8601String(),
      'dailyStats': p.dailyStats,
      'priority': p.priority,
      'notes': p.notes,
      'tags': p.tags,
      'targetType': p.targetType,
      'dailySessionTarget': p.dailySessionTarget,
      'weeklySessionTarget': p.weeklySessionTarget,
      'preferredWorkHour': p.preferredWorkHour,
      'workDurationMinutes': p.workDurationMinutes,
      'breakDurationMinutes': p.breakDurationMinutes,
      'shareProgress': p.shareProgress,
      'updatedAt': (p.lastWorkedOn ?? p.createdAt).toUtc().toIso8601String(),
    };
  }

  static ProjectModel projectFromMap(Map<String, dynamic> map) {
    final id = asString(map['clientId']) ?? asString(map['id']) ?? '';
    final weekly = <int, int>{};
    final weeklyRaw = map['weeklyPomodoroTargets'];
    if (weeklyRaw is Map) {
      weeklyRaw.forEach((k, v) {
        final key = int.tryParse(k.toString());
        if (key != null) weekly[key] = asInt(v);
      });
    }
    return ProjectModel(
      id: id,
      name: asString(map['name']) ?? 'Project',
      description: asString(map['description']),
      color: asString(map['color']) ?? '#4CAF50',
      iconName: asString(map['iconName']),
      isActive: asBool(map['isActive'], true),
      createdAt: asDate(map['createdAt']) ?? DateTime.now(),
      archivedAt: asDate(map['archivedAt']),
      habitIds: _stringList(map['habitIds']),
      weeklyPomodoroTargets: weekly,
      activeDays: _intList(map['activeDays'], const [1, 2, 3, 4, 5]),
      totalCompletedPomodoros: asInt(map['totalCompletedPomodoros']),
      lastWorkedOn: asDate(map['lastWorkedOn']),
      dailyStats: _stringIntMap(map['dailyStats'], const {}),
      priority: asInt(map['priority'], 1),
      notes: asString(map['notes']),
      tags: _stringList(map['tags']),
      targetType: asString(map['targetType']) ?? 'daily',
      dailySessionTarget: asInt(map['dailySessionTarget'], 2),
      weeklySessionTarget: asInt(map['weeklySessionTarget'], 10),
      preferredWorkHour: map['preferredWorkHour'] == null
          ? null
          : asInt(map['preferredWorkHour']),
      workDurationMinutes: asInt(map['workDurationMinutes'], 25),
      breakDurationMinutes: asInt(map['breakDurationMinutes'], 5),
      shareProgress: asBool(map['shareProgress'], false),
    );
  }

  static Map<String, dynamic> pomodoroToMap(PomodoroModel p) {
    return {
      'clientId': p.clientId,
      'startTime': p.startTime.toIso8601String(),
      'audioPath': p.audioPath,
      'imagePath': p.imagePath,
      'dayPomodoroNumber': p.dayPomodoroNumber,
      'duration': p.duration,
      'project_id': p.project_id,
      'project_name': p.project_name,
      'durationMinutes': p.durationMinutes ?? p.minutesSpent,
      'source': p.source,
      'updatedAt': p.startTime.toUtc().toIso8601String(),
    };
  }

  static PomodoroModel pomodoroFromMap(Map<String, dynamic> map) {
    return PomodoroModel(
      startTime: asDate(map['startTime']) ?? DateTime.now(),
      audioPath: asString(map['audioPath']),
      imagePath: asString(map['imagePath']),
      dayPomodoroNumber: map['dayPomodoroNumber'] == null
          ? null
          : asInt(map['dayPomodoroNumber']),
      duration: asString(map['duration']),
      project_id: asString(map['project_id']),
      project_name: asString(map['project_name']),
      durationMinutes: map['durationMinutes'] == null
          ? null
          : asInt(map['durationMinutes']),
      clientId: asString(map['clientId']),
      source: asString(map['source']),
    );
  }

  static Map<String, dynamic> workoutToMap(WorkoutSessionModel w) {
    return {
      'clientId': w.id,
      'id': w.id,
      'routineId': w.routineId,
      'routineName': w.routineName,
      'startTime': w.startTime.toIso8601String(),
      'endTime': w.endTime?.toIso8601String(),
      'durationMinutes': w.durationMinutes,
      'completedExerciseIds': w.completedExerciseIds,
      'exerciseCompletedSets': w.exerciseCompletedSets,
      'isCompleted': w.isCompleted,
      'status': w.status,
      'notes': w.notes,
      'totalWeightLifted': w.totalWeightLifted,
      'totalSetsCompleted': w.totalSetsCompleted,
      'totalRepsCompleted': w.totalRepsCompleted,
      'personalRecordsSet': w.personalRecordsSet,
      'averageHeartRate': w.averageHeartRate,
      'tags': w.tags,
      'location': w.location,
      'additionalData': w.additionalData,
      'updatedAt': (w.endTime ?? w.startTime).toUtc().toIso8601String(),
    };
  }

  static WorkoutSessionModel workoutFromMap(Map<String, dynamic> map) {
    final id = asString(map['clientId']) ?? asString(map['id']) ?? '';
    return WorkoutSessionModel(
      id: id,
      routineId: asString(map['routineId']) ?? '',
      routineName: asString(map['routineName']) ?? '',
      startTime: asDate(map['startTime']) ?? DateTime.now(),
      endTime: asDate(map['endTime']),
      durationMinutes: asInt(map['durationMinutes']),
      completedExerciseIds: _stringList(map['completedExerciseIds']),
      exerciseCompletedSets: _stringIntMap(
        map['exerciseCompletedSets'],
        const {},
      ),
      isCompleted: asBool(map['isCompleted']),
      status: asString(map['status']) ?? 'completed',
      notes: asString(map['notes']),
      totalWeightLifted: asDouble(map['totalWeightLifted']),
      totalSetsCompleted: asInt(map['totalSetsCompleted']),
      totalRepsCompleted: asInt(map['totalRepsCompleted']),
      personalRecordsSet: _stringList(map['personalRecordsSet']),
      averageHeartRate: asDouble(map['averageHeartRate']),
      tags: _stringList(map['tags']),
      location: asString(map['location']),
      additionalData: asStringKeyedMap(map['additionalData']),
    );
  }

  static Map<String, dynamic> journalEntryToMap(JournalEntryModel e) {
    return {
      'clientId': e.id,
      'id': e.id,
      'type': e.type,
      'createdAt': e.createdAt.toIso8601String(),
      'text': e.text,
      'mediaPath': e.mediaPath,
      'durationMs': e.durationMs,
      'projectName': e.projectName,
      'sessionMinutes': e.sessionMinutes,
      'source': e.source,
      'metadata': e.metadata,
      'updatedAt': e.createdAt.toUtc().toIso8601String(),
    };
  }

  static JournalEntryModel journalEntryFromMap(Map<String, dynamic> map) {
    final id = asString(map['clientId']) ?? asString(map['id']) ?? '';
    return JournalEntryModel(
      id: id,
      type: asString(map['type']) ?? 'text',
      createdAt: asDate(map['createdAt']) ?? DateTime.now(),
      text: asString(map['text']),
      mediaPath: asString(map['mediaPath']),
      durationMs: map['durationMs'] == null ? null : asInt(map['durationMs']),
      projectName: asString(map['projectName']),
      sessionMinutes: map['sessionMinutes'] == null
          ? null
          : asInt(map['sessionMinutes']),
      source: asString(map['source']) ?? 'free',
      metadata: asStringKeyedMap(map['metadata']),
    );
  }

  static Map<String, dynamic> workoutSetToMap(WorkoutSetModel s) {
    return {
      'id': s.id,
      'exerciseId': s.exerciseId,
      'reps': s.reps,
      'measurementType': s.measurementType,
      'value': s.value,
      'restTimeSeconds': s.restTimeSeconds,
      'isCompleted': s.isCompleted,
      'completedAt': s.completedAt?.toIso8601String(),
      'notes': s.notes,
      'targetReps': s.targetReps,
      'targetMeasurementType': s.targetMeasurementType,
      'targetValue': s.targetValue,
    };
  }

  static WorkoutSetModel workoutSetFromMap(Map<String, dynamic> map) {
    return WorkoutSetModel(
      id: asString(map['id']) ?? '',
      exerciseId: asString(map['exerciseId']) ?? '',
      reps: asInt(map['reps']),
      measurementType: asString(map['measurementType']) ?? 'kg',
      value: asDouble(map['value']),
      restTimeSeconds: asInt(map['restTimeSeconds'], 60),
      isCompleted: asBool(map['isCompleted']),
      completedAt: asDate(map['completedAt']),
      notes: asString(map['notes']),
      targetReps: map['targetReps'] == null ? null : asInt(map['targetReps']),
      targetMeasurementType: asString(map['targetMeasurementType']),
      targetValue: asDouble(map['targetValue']),
    );
  }

  static Map<String, dynamic> exerciseToMap(ExerciseModel e) {
    return {
      'clientId': e.id,
      'id': e.id,
      'name': e.name,
      'description': e.description,
      'category': e.category,
      'muscleGroup': e.muscleGroup,
      'equipment': e.equipment,
      'difficulty': e.difficulty,
      'instructions': e.instructions,
      'videoUrl': e.videoUrl,
      'imageUrl': e.imageUrl,
      'isCustom': e.isCustom,
      'createdAt': e.createdAt.toIso8601String(),
      'modifiedAt': e.modifiedAt?.toIso8601String(),
      'tags': e.tags,
      'isArchived': e.isArchived,
      'timesPerformed': e.timesPerformed,
      'personalRecord': e.personalRecord,
      'personalRecordUnit': e.personalRecordUnit,
      'personalRecordDate': e.personalRecordDate?.toIso8601String(),
      'lastWorkoutReps': e.lastWorkoutReps,
      'lastWorkoutWeights': e.lastWorkoutWeights,
      'lastWorkoutDate': e.lastWorkoutDate?.toIso8601String(),
      'measurementUnit': e.measurementUnit,
      'isBookmarked': e.isBookmarked,
      'audioFile': e.audioFile,
      'updatedAt': (e.modifiedAt ?? e.createdAt).toUtc().toIso8601String(),
    };
  }

  static ExerciseModel exerciseFromMap(Map<String, dynamic> map) {
    return ExerciseModel(
      id: asString(map['clientId']) ?? asString(map['id']) ?? '',
      name: asString(map['name']) ?? 'Exercise',
      description: asString(map['description']) ?? '',
      category: asString(map['category']) ?? 'strength',
      muscleGroup: asString(map['muscleGroup']) ?? 'full_body',
      equipment: asString(map['equipment']) ?? 'bodyweight',
      difficulty: asString(map['difficulty']) ?? 'beginner',
      instructions: _stringList(map['instructions']),
      videoUrl: asString(map['videoUrl']),
      imageUrl: asString(map['imageUrl']),
      isCustom: asBool(map['isCustom']),
      createdAt: asDate(map['createdAt']) ?? DateTime.now(),
      modifiedAt: asDate(map['modifiedAt']),
      tags: _stringList(map['tags']),
      isArchived: asBool(map['isArchived']),
      timesPerformed: asInt(map['timesPerformed']),
      personalRecord: asDouble(map['personalRecord']),
      personalRecordUnit: asString(map['personalRecordUnit']),
      personalRecordDate: asDate(map['personalRecordDate']),
      lastWorkoutReps: map['lastWorkoutReps'] == null
          ? null
          : _intList(map['lastWorkoutReps'], const []),
      lastWorkoutWeights: _nullableDoubleList(map['lastWorkoutWeights']),
      lastWorkoutDate: asDate(map['lastWorkoutDate']),
      measurementUnit: asString(map['measurementUnit']) ?? 'kg',
      isBookmarked: asBool(map['isBookmarked']),
      audioFile: asString(map['audioFile']),
    );
  }

  static Map<String, dynamic> routineToMap(WorkoutRoutineModel r) {
    return {
      'clientId': r.id,
      'id': r.id,
      'name': r.name,
      'description': r.description,
      'exerciseIds': r.exerciseIds,
      'exerciseSets': {
        for (final e in r.exerciseSets.entries)
          e.key: e.value.map(workoutSetToMap).toList(),
      },
      'category': r.category,
      'difficulty': r.difficulty,
      'estimatedDurationMinutes': r.estimatedDurationMinutes,
      'tags': r.tags,
      'isTemplate': r.isTemplate,
      'isFavorite': r.isFavorite,
      'createdAt': r.createdAt.toIso8601String(),
      'modifiedAt': r.modifiedAt?.toIso8601String(),
      'timesCompleted': r.timesCompleted,
      'lastCompletedAt': r.lastCompletedAt?.toIso8601String(),
      'isArchived': r.isArchived,
      'notes': r.notes,
      'targetMuscleGroups': r.targetMuscleGroups,
      'createdBy': r.createdBy,
      'updatedAt': (r.modifiedAt ?? r.lastCompletedAt ?? r.createdAt)
          .toUtc()
          .toIso8601String(),
    };
  }

  static WorkoutRoutineModel routineFromMap(Map<String, dynamic> map) {
    final sets = <String, List<WorkoutSetModel>>{};
    final rawSets = map['exerciseSets'];
    if (rawSets is Map) {
      rawSets.forEach((k, v) {
        if (v is! List) return;
        sets[k.toString()] = [
          for (final item in v)
            if (item is Map) workoutSetFromMap(asStringKeyedMap(item)),
        ];
      });
    }
    return WorkoutRoutineModel(
      id: asString(map['clientId']) ?? asString(map['id']) ?? '',
      name: asString(map['name']) ?? 'Routine',
      description: asString(map['description']) ?? '',
      exerciseIds: _stringList(map['exerciseIds']),
      exerciseSets: sets,
      category: asString(map['category']) ?? 'custom',
      difficulty: asString(map['difficulty']) ?? 'beginner',
      estimatedDurationMinutes: asInt(map['estimatedDurationMinutes'], 30),
      tags: _stringList(map['tags']),
      isTemplate: asBool(map['isTemplate'], true),
      isFavorite: asBool(map['isFavorite']),
      createdAt: asDate(map['createdAt']) ?? DateTime.now(),
      modifiedAt: asDate(map['modifiedAt']),
      timesCompleted: asInt(map['timesCompleted']),
      lastCompletedAt: asDate(map['lastCompletedAt']),
      isArchived: asBool(map['isArchived']),
      notes: asString(map['notes']),
      targetMuscleGroups: _stringList(map['targetMuscleGroups']),
      createdBy: asString(map['createdBy']) ?? 'user',
    );
  }

  static Map<String, dynamic> setCategoryToMap(WorkoutSetCategoryModel s) {
    return {
      'clientId': s.id,
      'id': s.id,
      'name': s.name,
      'position': s.position,
      'description': s.description,
      'exerciseIds': s.exerciseIds,
      'color': s.color,
      'isActive': s.isActive,
      'createdAt': s.createdAt.toIso8601String(),
      'modifiedAt': s.modifiedAt?.toIso8601String(),
      'lastPerformanceDate': s.lastPerformanceDate?.toIso8601String(),
      'updatedAt': (s.modifiedAt ?? s.lastPerformanceDate ?? s.createdAt)
          .toUtc()
          .toIso8601String(),
    };
  }

  static WorkoutSetCategoryModel setCategoryFromMap(Map<String, dynamic> map) {
    return WorkoutSetCategoryModel(
      id: asString(map['clientId']) ?? asString(map['id']) ?? '',
      name: asString(map['name']) ?? 'Set',
      position: asInt(map['position']),
      description: asString(map['description']) ?? '',
      exerciseIds: _stringList(map['exerciseIds']),
      color: asString(map['color']),
      isActive: asBool(map['isActive'], true),
      createdAt: asDate(map['createdAt']) ?? DateTime.now(),
      modifiedAt: asDate(map['modifiedAt']),
      lastPerformanceDate: asDate(map['lastPerformanceDate']),
    );
  }

  static Map<String, dynamic> rewardToMap(RewardModel r) {
    return {
      'clientId': r.id,
      'id': r.id,
      'title': r.title,
      'description': r.description,
      'pointsCost': r.pointsCost,
      'category': r.category,
      'iconName': r.iconName,
      'color': r.color,
      'isActive': r.isActive,
      'isCustom': r.isCustom,
      'createdAt': r.createdAt.toIso8601String(),
      'purchasedAt': r.purchasedAt?.toIso8601String(),
      'timesPurchased': r.timesPurchased,
      'isRecurring': r.isRecurring,
      'maxPurchases': r.maxPurchases,
      'metadata': r.metadata,
      'tags': r.tags,
      'priority': r.priority,
      'updatedAt': (r.purchasedAt ?? r.createdAt).toUtc().toIso8601String(),
    };
  }

  static RewardModel rewardFromMap(Map<String, dynamic> map) {
    return RewardModel(
      id: asString(map['clientId']) ?? asString(map['id']) ?? '',
      title: asString(map['title']) ?? 'Reward',
      description: asString(map['description']) ?? '',
      pointsCost: asInt(map['pointsCost']),
      category: asString(map['category']) ?? 'general',
      iconName: asString(map['iconName']),
      color: asString(map['color']),
      isActive: asBool(map['isActive'], true),
      isCustom: asBool(map['isCustom'], true),
      createdAt: asDate(map['createdAt']) ?? DateTime.now(),
      purchasedAt: asDate(map['purchasedAt']),
      timesPurchased: asInt(map['timesPurchased']),
      isRecurring: asBool(map['isRecurring'], true),
      maxPurchases: map['maxPurchases'] == null
          ? null
          : asInt(map['maxPurchases']),
      metadata: asStringKeyedMap(map['metadata']),
      tags: _stringList(map['tags']),
      priority: asInt(map['priority']),
    );
  }

  static Map<String, dynamic> habitToMap(HabitTrackerModel h) {
    return {
      'clientId': h.id,
      'id': h.id,
      'name': h.name,
      'description': h.description,
      'type': h.type,
      'targetId': h.targetId,
      'frequency': h.frequency,
      'targetCount': h.targetCount,
      'completedDates': h.completedDates
          .map((d) => d.toIso8601String())
          .toList(),
      'createdAt': h.createdAt.toIso8601String(),
      'archivedAt': h.archivedAt?.toIso8601String(),
      'isActive': h.isActive,
      'iconName': h.iconName,
      'color': h.color,
      'tags': h.tags,
      'weeklyStats': h.weeklyStats,
      'currentStreak': h.currentStreak,
      'longestStreak': h.longestStreak,
      'lastCompletedAt': h.lastCompletedAt?.toIso8601String(),
      'notes': h.notes,
      'updatedAt': (h.lastCompletedAt ?? h.archivedAt ?? h.createdAt)
          .toUtc()
          .toIso8601String(),
    };
  }

  static HabitTrackerModel habitFromMap(Map<String, dynamic> map) {
    return HabitTrackerModel(
      id: asString(map['clientId']) ?? asString(map['id']) ?? '',
      name: asString(map['name']) ?? 'Habit',
      description: asString(map['description']) ?? '',
      type: asString(map['type']) ?? 'custom',
      targetId: asString(map['targetId']),
      frequency: asString(map['frequency']) ?? 'daily',
      targetCount: asInt(map['targetCount'], 1),
      completedDates: _dateList(map['completedDates']),
      createdAt: asDate(map['createdAt']) ?? DateTime.now(),
      archivedAt: asDate(map['archivedAt']),
      isActive: asBool(map['isActive'], true),
      iconName: asString(map['iconName']),
      color: asString(map['color']),
      tags: _stringList(map['tags']),
      weeklyStats: _stringIntMap(map['weeklyStats'], const {}),
      currentStreak: asInt(map['currentStreak']),
      longestStreak: asInt(map['longestStreak']),
      lastCompletedAt: asDate(map['lastCompletedAt']),
      notes: _stringList(map['notes']),
    );
  }

  static Map<String, dynamic> customCardToMap(CardModel c) {
    return {
      'clientId': c.id,
      'id': c.id,
      'type': c.type,
      'title': c.title,
      'description': c.description,
      'category': c.category,
      'pointsCost': c.pointsCost,
      'isAcquired': c.isAcquired,
      'createdAt': c.createdAt.toIso8601String(),
      'acquiredAt': c.acquiredAt?.toIso8601String(),
      'isSystem': c.isSystem,
      'quotePerson': c.quotePerson,
      'quoteText': c.quoteText,
      'imageIndex': c.imageIndex,
      'metadata': c.metadata,
      'acquisitionCount': c.acquisitionCount,
      'acquisitionHistory': c.acquisitionHistory
          .map((d) => d.toIso8601String())
          .toList(),
      'unlockTargetId': c.unlockTargetId,
      'rarity': c.rarity,
      'isStarter': c.isStarter,
      'updatedAt': (c.acquiredAt ?? c.createdAt).toUtc().toIso8601String(),
    };
  }

  static CardModel customCardFromMap(Map<String, dynamic> map) {
    return CardModel(
      id: asString(map['clientId']) ?? asString(map['id']) ?? '',
      type: asString(map['type']) ?? 'collection',
      title: asString(map['title']) ?? 'Card',
      description: asString(map['description']) ?? '',
      category: asString(map['category']) ?? 'collection',
      pointsCost: asInt(map['pointsCost']),
      isAcquired: asBool(map['isAcquired']),
      createdAt: asDate(map['createdAt']) ?? DateTime.now(),
      acquiredAt: asDate(map['acquiredAt']),
      isSystem: asBool(map['isSystem']),
      quotePerson: asString(map['quotePerson']),
      quoteText: asString(map['quoteText']),
      imageIndex: map['imageIndex'] == null ? null : asInt(map['imageIndex']),
      metadata: asStringKeyedMap(map['metadata']),
      acquisitionCount: asInt(map['acquisitionCount']),
      acquisitionHistory: _dateList(map['acquisitionHistory']),
      unlockTargetId: asString(map['unlockTargetId']),
      rarity: asString(map['rarity']) ?? 'common',
      isStarter: asBool(map['isStarter']),
    );
  }

  static Map<String, dynamic> cardProgressToMap(CardModel c) {
    return {
      'clientId': c.id,
      'id': c.id,
      'isAcquired': c.isAcquired,
      'acquiredAt': c.acquiredAt?.toIso8601String(),
      'acquisitionCount': c.acquisitionCount,
      'acquisitionHistory': c.acquisitionHistory
          .map((d) => d.toIso8601String())
          .toList(),
      'updatedAt': (c.acquiredAt ?? c.createdAt).toUtc().toIso8601String(),
    };
  }

  static Map<String, dynamic> roomToMap(
    RoomModel room, [
    RoomManagementModel? mgmt,
  ]) {
    final config = mgmt ?? const RoomManagementModel();
    return {
      'clientId': room.id,
      'id': room.id,
      'name': room.name,
      'description': room.description,
      'iconAssetPath': room.iconAssetPath,
      'isActive': room.isActive,
      'createdAt': room.createdAt.toIso8601String(),
      'selectedTracks': config.selectedTracks,
      'selectedVisuals': config.selectedVisuals.map((v) => v.toMap()).toList(),
      'volume': config.volume,
      'phrases': config.phrases,
      'updatedAt': room.createdAt.toUtc().toIso8601String(),
    };
  }

  static RoomModel roomFromMap(Map<String, dynamic> map) {
    return RoomModel(
      id: asString(map['clientId']) ?? asString(map['id']) ?? '',
      name: asString(map['name']) ?? 'Room',
      description: asString(map['description']),
      iconAssetPath: asString(map['iconAssetPath']),
      isActive: asBool(map['isActive'], true),
      createdAt: asDate(map['createdAt']),
    );
  }

  static RoomManagementModel roomMgmtFromMap(Map<String, dynamic> map) {
    return RoomManagementModel.fromMap(map);
  }

  static Map<String, dynamic> ledgerToMap(MotivationPointsTransactionModel t) {
    return {
      'clientId': t.id,
      'id': t.id,
      'kind': t.kind,
      'amount': t.amount,
      'source': t.source,
      'createdAt': t.createdAt.toIso8601String(),
      'metadata': t.metadata,
      'updatedAt': t.createdAt.toUtc().toIso8601String(),
    };
  }

  static MotivationPointsTransactionModel ledgerFromMap(
    Map<String, dynamic> map,
  ) {
    return MotivationPointsTransactionModel(
      id: asString(map['clientId']) ?? asString(map['id']) ?? '',
      kind: asString(map['kind']) ?? 'earned',
      amount: asInt(map['amount']),
      source: asString(map['source']) ?? '',
      createdAt: asDate(map['createdAt']) ?? DateTime.now(),
      metadata: asStringKeyedMap(map['metadata']),
    );
  }

  static Map<String, int> _stringIntMap(
    dynamic raw,
    Map<String, int> fallback,
  ) {
    if (raw is! Map) return Map<String, int>.from(fallback);
    final out = <String, int>{};
    raw.forEach((k, v) => out[k.toString()] = asInt(v));
    return out;
  }

  static List<String> _stringList(dynamic raw) {
    if (raw is! List) return [];
    return raw.map((e) => e.toString()).toList();
  }

  static List<int> _intList(dynamic raw, List<int> fallback) {
    if (raw is! List) return List<int>.from(fallback);
    return raw.map((e) => asInt(e)).toList();
  }

  static List<DateTime> _dateList(dynamic raw) {
    if (raw is! List) return [];
    return [
      for (final item in raw)
        if (asDate(item) != null) asDate(item)!,
    ];
  }

  static List<double?>? _nullableDoubleList(dynamic raw) {
    if (raw is! List) return null;
    return [for (final item in raw) item == null ? null : asDouble(item)];
  }
}
