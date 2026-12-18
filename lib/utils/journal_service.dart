import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:solo_level_system/constants/color_palette.dart';
import 'package:solo_level_system/models/card_model.dart';
import 'package:solo_level_system/models/journal_entry_model.dart';
import 'package:solo_level_system/models/project_model.dart';
import 'package:solo_level_system/models/user_settings_model.dart';
import 'package:solo_level_system/models/workout_session_model.dart';
import 'package:solo_level_system/models/workout_set_category_model.dart';
import 'package:solo_level_system/services/journal_share_service.dart';
import 'package:solo_level_system/utils/book_quote_service.dart';
import 'package:solo_level_system/utils/card_repository.dart';
import 'package:solo_level_system/utils/workout_motivation_service.dart';

class JournalService {
  JournalService._();

  static const String boxName = 'journalEntries';
  static const String _flagsBoxName = 'app_init_flags';
  static const String _campaignModeKey = 'campaign_mode_enabled';
  static const String _scrollModeKey = 'journal_scroll_mode';
  static const String _visibilityKey = 'journal_visibility';
  static const String _pendingQuoteKey = 'journal_pending_quote';
  static const String _taskModeKey = 'journal_task_mode';
  static const String _prefsMigratedKey = 'journal_prefs_migrated_to_settings';
  static const String taskKey = 'task';
  static const String taskDoneAtKey = 'taskDoneAt';
  static const String visibilityKey = 'visibility';
  static const String visibilityFriends = 'friends';
  static const String parentSessionIdKey = 'parentSessionId';
  static const String sessionOrdinalKey = 'sessionOrdinal';
  static const String workoutSessionIdKey = 'workoutSessionId';
  static const String focusmateSessionIdKey = 'focusmateSessionId';
  static const String focusmateTitleKey = 'focusmateTitle';
  static const String focusmatePartnerNamesKey = 'focusmatePartnerNames';
  static const String focusmatePartnerIdsKey = 'focusmatePartnerIds';
  static const String focusmatePartnersResolvedKey =
      'focusmatePartnersResolved';
  static const String inProgressKey = 'inProgress';
  static const String accentColorKey = 'accentColor';

  static Future<Box<JournalEntryModel>> ensureBox() async {
    if (!Hive.isBoxOpen(boxName)) {
      return Hive.openBox<JournalEntryModel>(boxName);
    }
    return Hive.box<JournalEntryModel>(boxName);
  }

  static UserSettingsModel? _liveSettings() {
    if (!Hive.isBoxOpen('userSettings')) return null;
    return Hive.box<UserSettingsModel>('userSettings').get('settings');
  }

  static bool get _prefsMigrated {
    if (!Hive.isBoxOpen(_flagsBoxName)) return false;
    return Hive.box(_flagsBoxName).get(_prefsMigratedKey) == true;
  }

  /// Copy device-only journal flags into synced settings once.
  static Future<void> migrateFlagsIntoSettings() async {
    if (!Hive.isAdapterRegistered(UserSettingsModelAdapter().typeId)) return;
    if (!Hive.isBoxOpen('userSettings')) return;
    if (!Hive.isBoxOpen(_flagsBoxName)) {
      await Hive.openBox(_flagsBoxName);
    }
    if (_prefsMigrated) return;
    final box = Hive.box<UserSettingsModel>('userSettings');
    final settings = box.get('settings') ?? UserSettingsModel();
    final flags = Hive.box(_flagsBoxName);
    settings.journalCampaignMode =
        flags.get(_campaignModeKey, defaultValue: false) == true;
    settings.journalScrollMode =
        flags.get(_scrollModeKey, defaultValue: false) == true;
    settings.journalTaskMode =
        flags.get(_taskModeKey, defaultValue: false) == true;
    settings.journalFriendsVisibility =
        flags.get(_visibilityKey, defaultValue: 'solo') == visibilityFriends;
    if (settings.isInBox) {
      await settings.save();
    } else {
      await box.put('settings', settings);
    }
    await flags.put(_prefsMigratedKey, true);
  }

  static Future<void> _patchSettings(
    void Function(UserSettingsModel s) apply,
  ) async {
    try {
      await migrateFlagsIntoSettings();
      if (!Hive.isAdapterRegistered(UserSettingsModelAdapter().typeId)) return;
      if (!Hive.isBoxOpen('userSettings')) return;
      final box = Hive.box<UserSettingsModel>('userSettings');
      final settings = box.get('settings') ?? UserSettingsModel();
      apply(settings);
      if (settings.isInBox) {
        await settings.save();
      } else {
        await box.put('settings', settings);
      }
    } catch (_) {}
  }

  static Future<void> _putFlag(String key, Object value) async {
    if (!Hive.isBoxOpen(_flagsBoxName)) {
      await Hive.openBox(_flagsBoxName);
    }
    await Hive.box(_flagsBoxName).put(key, value);
  }

  static bool get campaignModeEnabled {
    if (_prefsMigrated) {
      return _liveSettings()?.journalCampaignMode ?? false;
    }
    if (!Hive.isBoxOpen(_flagsBoxName)) return false;
    return Hive.box(_flagsBoxName).get(_campaignModeKey, defaultValue: false)
        as bool;
  }

  static Future<void> setCampaignModeEnabled(bool enabled) async {
    await _putFlag(_campaignModeKey, enabled);
    await _patchSettings((s) => s.journalCampaignMode = enabled);
  }

  /// Journal view: false = "Today" (default), true = "Scroll" (all days).
  static bool get scrollModeEnabled {
    if (_prefsMigrated) {
      return _liveSettings()?.journalScrollMode ?? false;
    }
    if (!Hive.isBoxOpen(_flagsBoxName)) return false;
    return Hive.box(_flagsBoxName).get(_scrollModeKey, defaultValue: false)
        as bool;
  }

  static Future<void> setScrollModeEnabled(bool enabled) async {
    await _putFlag(_scrollModeKey, enabled);
    await _patchSettings((s) => s.journalScrollMode = enabled);
  }

  /// Who sees new journal entries: false = "Solo" (default, device only),
  /// true = "Friends" (text/photos/audio are also published to friends).
  static bool get friendsVisibilityEnabled {
    if (_prefsMigrated) {
      return _liveSettings()?.journalFriendsVisibility ?? false;
    }
    if (!Hive.isBoxOpen(_flagsBoxName)) return false;
    return Hive.box(_flagsBoxName).get(_visibilityKey, defaultValue: 'solo') ==
        visibilityFriends;
  }

  static Future<void> setFriendsVisibilityEnabled(bool enabled) async {
    await _putFlag(_visibilityKey, enabled ? visibilityFriends : 'solo');
    await _patchSettings((s) => s.journalFriendsVisibility = enabled);
  }

  /// Composer "task mode": sent text becomes a task (checkbox) that stays
  /// open — carried onto today — until it's ticked off.
  static bool get taskModeEnabled {
    if (_prefsMigrated) {
      return _liveSettings()?.journalTaskMode ?? false;
    }
    if (!Hive.isBoxOpen(_flagsBoxName)) return false;
    return Hive.box(_flagsBoxName).get(_taskModeKey, defaultValue: false)
        as bool;
  }

  static Future<void> setTaskModeEnabled(bool enabled) async {
    await _putFlag(_taskModeKey, enabled);
    await _patchSettings((s) => s.journalTaskMode = enabled);
  }

  static bool isTask(JournalEntryModel entry) =>
      entry.isText && entry.metadata[taskKey] == true;

  static bool isTaskDone(JournalEntryModel entry) =>
      entry.metadata[taskDoneAtKey] != null;

  static Future<void> setTaskDone(JournalEntryModel entry, bool done) async {
    final next = Map<String, dynamic>.from(entry.metadata);
    if (done) {
      next[taskDoneAtKey] = DateTime.now().toIso8601String();
    } else {
      next.remove(taskDoneAtKey);
    }
    entry.metadata = next;
    if (entry.isInBox) await entry.save();
  }

  /// Unfinished tasks created before [day], oldest first — shown on today
  /// so they stick around until done.
  static List<JournalEntryModel> openTasksBefore(DateTime day) {
    if (!Hive.isBoxOpen(boxName)) return const [];
    final start = dayOnly(day);
    // Dedupe before filtering so the same copy is chosen as in the day feed.
    return _withoutFocusmateDuplicates(
          Hive.box<JournalEntryModel>(boxName).values,
        )
        .where(
          (e) => isTask(e) && !isTaskDone(e) && e.createdAt.isBefore(start),
        )
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }

  static bool isSharedWithFriends(JournalEntryModel entry) =>
      entry.metadata[visibilityKey] == visibilityFriends;

  static bool isPublished(JournalEntryModel entry) =>
      entry.metadata[JournalShareService.publishedAtKey] != null;

  /// Saves [entry] locally (always first), then — when "Friends" is on —
  /// stamps it and queues it for upload. The upload never blocks the save.
  static Future<JournalEntryModel> _addUserEntry(
    JournalEntryModel entry,
  ) async {
    // Tasks are personal to-dos (their done state lives only on device).
    final share = friendsVisibilityEnabled && !isTask(entry);
    if (share) {
      entry.metadata = {...entry.metadata, visibilityKey: visibilityFriends};
    }
    final box = await ensureBox();
    await box.add(entry);
    if (share) await JournalShareService.instance.enqueuePublish(entry);
    return entry;
  }

  /// One pass over the box: entries bucketed by [dayKey], each bucket sorted
  /// oldest → newest. Used by the scroll view to avoid one scan per day.
  static Map<String, List<JournalEntryModel>> entriesGroupedByDay() {
    if (!Hive.isBoxOpen(boxName)) return const {};
    final grouped = <String, List<JournalEntryModel>>{};
    for (final entry in _withoutFocusmateDuplicates(
      Hive.box<JournalEntryModel>(boxName).values,
    )) {
      grouped.putIfAbsent(dayKey(entry.createdAt), () => []).add(entry);
    }
    for (final list in grouped.values) {
      list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    }
    return grouped;
  }

  static String _newId() =>
      'journal_${DateTime.now().millisecondsSinceEpoch}_${DateTime.now().microsecond}';

  static String? parentSessionIdOf(JournalEntryModel entry) {
    final raw = entry.metadata[parentSessionIdKey];
    if (raw is String && raw.isNotEmpty) return raw;
    return null;
  }

  static int sessionOrdinalOf(JournalEntryModel entry) {
    final raw = entry.metadata[sessionOrdinalKey];
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return 1;
  }

  /// Display title: `[f2-25] ERPNext project` / `[w2] Lower Body Gym`
  /// Focusmate: `[f2-50] Focusmate 14:30 · 50 min · with Alex · finish API docs`
  static String formatSessionTitle(JournalEntryModel session) {
    final ordinal = sessionOrdinalOf(session);
    final name = (session.projectName ?? '').trim().isNotEmpty
        ? session.projectName!.trim()
        : (session.source == 'workout' ? 'Workout' : 'Focus session');

    if (session.source == 'workout') {
      return '[w$ordinal] $name';
    }

    final inProgress = session.metadata[inProgressKey] == true;
    final mins = session.sessionMinutes ?? 0;
    final minsPart = inProgress ? '…' : '$mins';

    if (focusmateSessionIdOf(session) != null) {
      final fmTitle = (session.metadata[focusmateTitleKey] as String?)?.trim();
      final partners = focusmatePartnerNamesOf(session);
      final durationLabel = inProgress ? '…' : '$mins min';
      final local = session.createdAt.toLocal();
      final startedAt =
          '${local.hour.toString().padLeft(2, '0')}:'
          '${local.minute.toString().padLeft(2, '0')}';
      final bits = <String>[
        '[f$ordinal-$minsPart] Focusmate $startedAt',
        durationLabel,
        if (partners.isNotEmpty) 'with ${partners.join(', ')}',
        if (name.isNotEmpty && name != 'Focus session') name,
        if (fmTitle != null && fmTitle.isNotEmpty) fmTitle,
      ];
      return bits.join(' · ');
    }

    return '[f$ordinal-$minsPart] $name';
  }

  static String? workoutSessionIdOf(JournalEntryModel entry) {
    final raw = entry.metadata[workoutSessionIdKey];
    if (raw is String && raw.isNotEmpty) return raw;
    return null;
  }

  static String? accentColorHexOf(JournalEntryModel entry) {
    final raw = entry.metadata[accentColorKey];
    if (raw is String && raw.isNotEmpty) return raw;
    return null;
  }

  /// Grouping accent: project color (focus), set color (workout), else null
  /// (caller should fall back to theme primary for misc/other).
  static Color? resolveGroupingColor(JournalEntryModel session) {
    final stored = AppColorPalette.hexToColor(accentColorHexOf(session));
    if (stored != null) return stored;

    if (session.source == 'focus') {
      return _lookupProjectColor(session.projectName);
    }
    if (session.source == 'workout') {
      return _lookupWorkoutSetColor(session);
    }
    return null;
  }

  static Color? _lookupProjectColor(String? projectName) {
    final name = projectName?.trim();
    if (name == null || name.isEmpty) return null;
    if (!Hive.isBoxOpen('projects')) return null;
    for (final project in Hive.box<ProjectModel>('projects').values) {
      if (project.name.trim() == name) {
        return AppColorPalette.hexToColor(project.color);
      }
    }
    return null;
  }

  static Color? _lookupWorkoutSetColor(JournalEntryModel session) {
    String? setCategoryId;
    final workoutId = workoutSessionIdOf(session);
    if (workoutId != null && Hive.isBoxOpen('workoutSessions')) {
      final workout = Hive.box<WorkoutSessionModel>(
        'workoutSessions',
      ).get(workoutId);
      if (workout != null) {
        setCategoryId =
            workout.additionalData['setCategoryId'] as String? ??
            workout.routineId;
      }
    }

    if (!Hive.isBoxOpen('workoutSetCategories')) return null;
    final sets = Hive.box<WorkoutSetCategoryModel>('workoutSetCategories');

    if (setCategoryId != null) {
      for (final set in sets.values) {
        if (set.id == setCategoryId) {
          return AppColorPalette.colorForSetPosition(set.position);
        }
      }
    }

    final name = session.projectName?.trim();
    if (name != null && name.isNotEmpty) {
      for (final set in sets.values) {
        if (set.name.trim() == name) {
          return AppColorPalette.colorForSetPosition(set.position);
        }
      }
    }
    return null;
  }

  static JournalEntryModel? findByWorkoutSessionId(String workoutSessionId) {
    if (!Hive.isBoxOpen(boxName)) return null;
    for (final entry in Hive.box<JournalEntryModel>(boxName).values) {
      if (!entry.isSession) continue;
      if (workoutSessionIdOf(entry) == workoutSessionId) return entry;
    }
    return null;
  }

  static List<String> focusmatePartnerNamesOf(JournalEntryModel entry) {
    return _stringList(entry.metadata[focusmatePartnerNamesKey]);
  }

  static bool focusmatePartnersResolved(JournalEntryModel entry) =>
      entry.metadata[focusmatePartnersResolvedKey] == true;

  /// Writes colleague names onto an existing Focusmate journal session.
  static Future<void> setFocusmatePartners(
    JournalEntryModel entry, {
    required List<String> names,
    required List<String> ids,
    required bool resolved,
  }) async {
    if (!entry.isSession) return;
    entry.metadata = {
      ...entry.metadata,
      focusmatePartnerNamesKey: names,
      focusmatePartnerIdsKey: ids,
      focusmatePartnersResolvedKey: resolved,
    };
    entry.text = formatSessionTitle(entry);
    await entry.save();
  }

  static String? focusmateSessionIdOf(JournalEntryModel entry) {
    final raw = entry.metadata[focusmateSessionIdKey];
    if (raw is String && raw.isNotEmpty) return raw;
    return null;
  }

  /// Journal session (or task) already written for this Focusmate session.
  static JournalEntryModel? findByFocusmateSessionId(String sessionId) {
    if (sessionId.isEmpty || !Hive.isBoxOpen(boxName)) return null;
    JournalEntryModel? session;
    JournalEntryModel? task;
    for (final entry in Hive.box<JournalEntryModel>(boxName).values) {
      if (focusmateSessionIdOf(entry) != sessionId) continue;
      if (entry.isSession) {
        session = _preferFocusmateEntry(session, entry);
      } else {
        task = _preferFocusmateEntry(task, entry);
      }
    }
    return session ?? task;
  }

  /// Stable journal id for an imported Focusmate session (or its task line).
  /// Every device and every overlapping sync pass derives the same id, so the
  /// account sync merges them into one record instead of stacking copies.
  static String focusmateJournalId(String sessionId, {bool task = false}) =>
      'focusmate_$sessionId${task ? '_task' : ''}';

  /// Of two entries for the same Focusmate session, the one to keep: the
  /// stable id if present, else the oldest.
  static JournalEntryModel _preferFocusmateEntry(
    JournalEntryModel? current,
    JournalEntryModel candidate,
  ) {
    if (current == null) return candidate;
    final fmId = focusmateSessionIdOf(candidate) ?? '';
    final stable = candidate.isSession
        ? focusmateJournalId(fmId)
        : focusmateJournalId(fmId, task: true);
    if (current.id == stable) return current;
    if (candidate.id == stable) return candidate;
    final byTime = candidate.createdAt.compareTo(current.createdAt);
    if (byTime != 0) return byTime < 0 ? candidate : current;
    return candidate.id.compareTo(current.id) < 0 ? candidate : current;
  }

  /// Hides extra copies of imported Focusmate sessions (and their task
  /// lines) left by older builds that could import the same session twice.
  /// Filtering on read is deliberate: account sync has no deletes, so a
  /// removed copy would come back on the next pull.
  static List<JournalEntryModel> _withoutFocusmateDuplicates(
    Iterable<JournalEntryModel> entries,
  ) {
    final keptSessions = <String, JournalEntryModel>{};
    final keptTasks = <String, JournalEntryModel>{};
    for (final e in entries) {
      final fmId = focusmateSessionIdOf(e);
      if (fmId == null || !e.isSession) continue;
      keptSessions[fmId] = _preferFocusmateEntry(keptSessions[fmId], e);
    }
    for (final e in entries) {
      final fmId = focusmateSessionIdOf(e);
      if (fmId == null || e.isSession) continue;
      final current = keptTasks[fmId];
      final parentId = keptSessions[fmId]?.id;
      // Keep the task line that hangs off the kept session.
      final currentOnKept =
          current != null && parentSessionIdOf(current) == parentId;
      final candidateOnKept = parentSessionIdOf(e) == parentId;
      if (current == null || (candidateOnKept && !currentOnKept)) {
        keptTasks[fmId] = e;
      } else if (candidateOnKept == currentOnKept) {
        keptTasks[fmId] = _preferFocusmateEntry(current, e);
      }
    }
    if (keptSessions.isEmpty && keptTasks.isEmpty) return entries.toList();
    return entries.where((e) {
      final fmId = focusmateSessionIdOf(e);
      if (fmId == null) return true;
      final kept = e.isSession ? keptSessions[fmId] : keptTasks[fmId];
      return identical(kept, e);
    }).toList();
  }

  /// Creates (or returns) an in-progress workout journal session so notes can
  /// attach while the set/session is still running.
  static Future<JournalEntryModel> ensureActiveWorkoutSessionNote({
    required String workoutSessionId,
    required String routineName,
    String? accentColorHex,
  }) async {
    final existing = findByWorkoutSessionId(workoutSessionId);
    if (existing != null) {
      if (accentColorHex != null &&
          accentColorHex.isNotEmpty &&
          accentColorHexOf(existing) == null) {
        existing.metadata = {
          ...existing.metadata,
          accentColorKey: accentColorHex,
        };
        await existing.save();
      }
      return existing;
    }

    final day = DateTime.now();
    final ordinal =
        entriesForDay(
          day,
        ).where((e) => e.isSession && e.source == 'workout').length +
        1;
    final trimmedName = routineName.trim().isEmpty
        ? 'Workout'
        : routineName.trim();
    final entry = JournalEntryModel(
      id: _newId(),
      type: 'session',
      createdAt: DateTime.now(),
      projectName: trimmedName,
      sessionMinutes: 0,
      source: 'workout',
      metadata: {
        sessionOrdinalKey: ordinal,
        workoutSessionIdKey: workoutSessionId,
        inProgressKey: true,
        'fullyCompleted': false,
        if (accentColorHex != null && accentColorHex.isNotEmpty)
          accentColorKey: accentColorHex,
      },
    );
    entry.text = formatSessionTitle(entry);
    final box = await ensureBox();
    await box.add(entry);
    return entry;
  }

  /// Finalize an in-progress workout journal session when the workout ends.
  /// Creates one if notes were never opened mid-session.
  static Future<JournalEntryModel> finalizeWorkoutSessionNote({
    required String workoutSessionId,
    required int minutes,
    required String routineName,
    bool fullyCompleted = true,
    String? accentColorHex,
  }) async {
    final existing = findByWorkoutSessionId(workoutSessionId);
    final safeMinutes = minutes < 1 ? 1 : minutes;
    final trimmedName = routineName.trim().isEmpty
        ? 'Workout'
        : routineName.trim();

    if (existing != null) {
      existing
        ..sessionMinutes = safeMinutes
        ..projectName = trimmedName
        ..metadata = {
          ...existing.metadata,
          inProgressKey: false,
          'fullyCompleted': fullyCompleted,
          workoutSessionIdKey: workoutSessionId,
          if (accentColorHex != null && accentColorHex.isNotEmpty)
            accentColorKey: accentColorHex,
        };
      existing.text = formatSessionTitle(existing);
      await existing.save();
      return existing;
    }

    return addSessionCompleted(
      minutes: safeMinutes,
      projectName: trimmedName,
      source: 'workout',
      fullyCompleted: fullyCompleted,
      workoutSessionId: workoutSessionId,
      accentColorHex: accentColorHex,
    );
  }

  static Map<String, dynamic> _metaWithParent(String? parentSessionId) {
    if (parentSessionId == null || parentSessionId.isEmpty) return const {};
    return {parentSessionIdKey: parentSessionId};
  }

  static Future<JournalEntryModel> addText({
    String? id,
    required String text,
    String source = 'free',
    String? parentSessionId,
    bool asTask = false,
    DateTime? createdAt,
    String? focusmateSessionId,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Journal text cannot be empty');
    }
    final entry = JournalEntryModel(
      id: id ?? _newId(),
      type: 'text',
      createdAt: createdAt ?? DateTime.now(),
      text: trimmed,
      source: source,
      metadata: {
        ..._metaWithParent(parentSessionId),
        if (asTask) taskKey: true,
        if (focusmateSessionId != null && focusmateSessionId.isNotEmpty)
          focusmateSessionIdKey: focusmateSessionId,
      },
    );
    await registerDailyQuote(day: entry.createdAt);
    return _addUserEntry(entry);
  }

  /// Saves a citation note: italic quote body + `--- author` attribution.
  static Future<JournalEntryModel> addCitation({
    required String quote,
    required String author,
    String source = 'free',
    String? parentSessionId,
  }) async {
    final trimmedQuote = quote.trim();
    if (trimmedQuote.isEmpty) {
      throw ArgumentError('Citation quote cannot be empty');
    }
    final trimmedAuthor = author.trim().isEmpty ? 'Unknown' : author.trim();
    final entry = JournalEntryModel(
      id: _newId(),
      type: 'text',
      createdAt: DateTime.now(),
      text: trimmedQuote,
      source: source,
      metadata: {
        ..._metaWithParent(parentSessionId),
        'citation': true,
        'author': trimmedAuthor,
      },
    );
    await registerDailyQuote(day: entry.createdAt);
    return _addUserEntry(entry);
  }

  static bool isCitation(JournalEntryModel entry) =>
      entry.isText && entry.metadata['citation'] == true;

  static const String cardAcquisitionMetaKey = 'cardAcquisition';
  static const String rogueChallengeMetaKey = 'rogueChallenge';
  static const String acquisitionModeMetaKey = 'acquisitionMode';

  /// Logs collectible cards granted from a focus (or other) session.
  static Future<JournalEntryModel?> addCardsEarned({
    required List<String> cardTitles,
    List<String> cardIds = const [],
    String source = 'focus',
    String? modeWire,
    String? rogueChallenge,
    String? parentSessionId,
  }) async {
    final titles = cardTitles
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList(growable: false);
    if (titles.isEmpty) return null;
    final ids = cardIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toList(growable: false);

    final label = titles.length == 1 ? 'Card earned' : 'Cards earned';
    final buffer = StringBuffer('$label: ${titles.join(', ')}');
    final challenge = rogueChallenge?.trim();
    if (challenge != null && challenge.isNotEmpty) {
      buffer.write('\nRogue challenge: $challenge');
    }

    final entry = JournalEntryModel(
      id: _newId(),
      type: 'text',
      createdAt: DateTime.now(),
      text: buffer.toString(),
      source: source,
      metadata: {
        ..._metaWithParent(parentSessionId),
        cardAcquisitionMetaKey: true,
        if (modeWire != null && modeWire.isNotEmpty)
          acquisitionModeMetaKey: modeWire,
        if (challenge != null && challenge.isNotEmpty)
          rogueChallengeMetaKey: challenge,
        'cardTitles': titles,
        if (ids.isNotEmpty) 'cardIds': ids,
      },
    );
    final box = await ensureBox();
    await box.add(entry);
    return entry;
  }

  /// Logs the Rogue pick when the user selects a challenge (before grant).
  static Future<JournalEntryModel?> addRogueChallengeSelected({
    required String challenge,
    required String cardTitle,
    String? cardId,
    String source = 'focus',
    String? parentSessionId,
  }) async {
    final c = challenge.trim();
    if (c.isEmpty) return null;
    final title = cardTitle.trim();
    final id = cardId?.trim() ?? '';
    final text = title.isEmpty
        ? 'Rogue challenge selected: $c'
        : 'Rogue challenge selected: $c\nCard: $title';

    final entry = JournalEntryModel(
      id: _newId(),
      type: 'text',
      createdAt: DateTime.now(),
      text: text,
      source: source,
      metadata: {
        ..._metaWithParent(parentSessionId),
        rogueChallengeMetaKey: c,
        acquisitionModeMetaKey: 'rogue',
        if (title.isNotEmpty) 'cardTitle': title,
        if (id.isNotEmpty) 'cardId': id,
        'roguePick': true,
      },
    );
    final box = await ensureBox();
    await box.add(entry);
    return entry;
  }

  /// Cards for a "Card earned" journal line. Prefers `cardIds`, then titles.
  static List<CatalogCard> resolveEarnedCards(JournalEntryModel entry) {
    if (entry.metadata[cardAcquisitionMetaKey] != true) return const [];
    try {
      if (!Hive.isBoxOpen('motivationItems')) return const [];
      final box = Hive.box<CardModel>('motivationItems');
      final byId = {for (final card in box.values) card.id: card};
      final used = <String>{};
      final cards = <CatalogCard>[];

      void take(CardModel? model) {
        if (model == null || used.contains(model.id)) return;
        used.add(model.id);
        cards.add(CardRepository.fromCardModel(model));
      }

      for (final id in _stringList(entry.metadata['cardIds'])) {
        take(byId[id]);
      }
      if (cards.isEmpty) {
        final remaining = box.values.toList();
        for (final title in _stringList(entry.metadata['cardTitles'])) {
          CardModel? match;
          for (final card in remaining) {
            if (card.title == title && !used.contains(card.id)) {
              match = card;
              break;
            }
          }
          take(match);
        }
      }
      return cards;
    } catch (_) {
      return const [];
    }
  }

  static List<String> _stringList(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .map((value) => value.toString().trim())
        .where((value) => value.isNotEmpty)
        .toList(growable: false);
  }

  /// Resolves a catalog card from journal rogue-pick metadata (`cardId`).
  /// Falls back to title match for older entries written before cardId existed.
  static CatalogCard? resolveRoguePickCard(JournalEntryModel entry) {
    final rawId = entry.metadata['cardId'];
    final id = rawId is String ? rawId.trim() : '';
    final title = (entry.metadata['cardTitle'] as String?)?.trim() ?? '';
    try {
      if (!Hive.isBoxOpen('motivationItems')) return null;
      final box = Hive.box<CardModel>('motivationItems');
      if (id.isNotEmpty) {
        for (final card in box.values) {
          if (card.id == id) return CardRepository.fromCardModel(card);
        }
      }
      if (title.isNotEmpty) {
        for (final card in box.values) {
          if (card.title == title) return CardRepository.fromCardModel(card);
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<JournalEntryModel> addAudio({
    required String mediaPath,
    int? durationMs,
    String source = 'free',
    String? parentSessionId,
  }) async {
    final entry = JournalEntryModel(
      id: _newId(),
      type: 'audio',
      createdAt: DateTime.now(),
      mediaPath: mediaPath,
      durationMs: durationMs,
      source: source,
      metadata: _metaWithParent(parentSessionId),
    );
    return _addUserEntry(entry);
  }

  static Future<JournalEntryModel> addImage({
    required String mediaPath,
    String source = 'free',
    String? parentSessionId,
  }) async {
    final entry = JournalEntryModel(
      id: _newId(),
      type: 'image',
      createdAt: DateTime.now(),
      mediaPath: mediaPath,
      source: source,
      metadata: _metaWithParent(parentSessionId),
    );
    return _addUserEntry(entry);
  }

  static Future<JournalEntryModel> addSessionCompleted({
    String? id,
    required int minutes,
    String? projectName,
    String source = 'focus',
    bool fullyCompleted = true,
    String? workoutSessionId,
    String? accentColorHex,
    DateTime? createdAt,
    String? focusmateSessionId,
    String? focusmateTitle,
    List<String> focusmatePartnerNames = const [],
    List<String> focusmatePartnerIds = const [],
    bool focusmatePartnersResolved = false,
  }) async {
    final trimmedName = projectName?.trim();
    final at = createdAt ?? DateTime.now();
    final ordinal =
        entriesForDay(
          at,
        ).where((e) => e.isSession && e.source == source).length +
        1;
    final metadata = <String, dynamic>{
      'fullyCompleted': fullyCompleted,
      sessionOrdinalKey: ordinal,
      inProgressKey: false,
      if (workoutSessionId != null && workoutSessionId.isNotEmpty)
        workoutSessionIdKey: workoutSessionId,
      if (accentColorHex != null && accentColorHex.isNotEmpty)
        accentColorKey: accentColorHex,
      if (focusmateSessionId != null && focusmateSessionId.isNotEmpty) ...{
        focusmateSessionIdKey: focusmateSessionId,
        focusmatePartnerNamesKey: focusmatePartnerNames,
        focusmatePartnerIdsKey: focusmatePartnerIds,
        focusmatePartnersResolvedKey: focusmatePartnersResolved,
      },
      if (focusmateTitle != null && focusmateTitle.trim().isNotEmpty)
        focusmateTitleKey: focusmateTitle.trim(),
    };
    final entry = JournalEntryModel(
      id: id ?? _newId(),
      type: 'session',
      createdAt: at,
      projectName: trimmedName,
      sessionMinutes: minutes,
      source: source,
      metadata: metadata,
    );
    entry.text = formatSessionTitle(entry);
    final box = await ensureBox();
    await box.add(entry);
    return entry;
  }

  static JournalEntryModel? _savedQuoteFor(DateTime day) {
    for (final e in entriesForDay(day)) {
      if (e.isQuote) return e;
    }
    return null;
  }

  /// Notifies when today's not-yet-registered quote changes (randomize).
  static Listenable pendingQuoteListenable() => Hive.isBoxOpen(_flagsBoxName)
      ? Hive.box(_flagsBoxName).listenable(keys: [_pendingQuoteKey])
      : const AlwaysStoppedAnimation<double>(0);

  /// The day's quote. Already-registered quotes come from the journal;
  /// otherwise today gets a *pending* quote kept in the flags box — it is
  /// only written to the journal ([registerDailyQuote]) once the user writes
  /// something that day, so merely opening the journal records nothing.
  /// Past days without a registered quote have none.
  static JournalEntryModel? dailyQuoteFor(DateTime day) {
    final saved = _savedQuoteFor(day);
    if (saved != null) return saved;
    if (!isSameDay(day, DateTime.now()) || !Hive.isBoxOpen(_flagsBoxName)) {
      return null;
    }
    final raw = Hive.box(_flagsBoxName).get(_pendingQuoteKey);
    if (raw is! Map || raw['day'] != dayKey(day)) return null;
    return JournalEntryModel(
      id: 'pending-quote-${dayKey(day)}',
      type: 'quote',
      createdAt: DateTime(day.year, day.month, day.day, 0, 0, 1),
      text: raw['text']?.toString(),
      source: 'journal',
      metadata:
          (raw['metadata'] as Map?)?.map((k, v) => MapEntry(k.toString(), v)) ??
          const {},
    );
  }

  /// Makes sure [day] has a quote to show (pending for today). Writes nothing
  /// to the journal itself.
  static Future<JournalEntryModel?> ensureDailyQuote({
    required DateTime day,
  }) async {
    await ensureBox();
    if (!Hive.isBoxOpen(_flagsBoxName)) await Hive.openBox(_flagsBoxName);
    final existing = dailyQuoteFor(day);
    if (existing != null || !isSameDay(day, DateTime.now())) return existing;

    await BookQuoteService.ensureLoaded();
    final vm =
        WorkoutMotivationService.randomDailyQuote() ??
        WorkoutMotivationService.fallbackQuote;
    await _putPendingQuote(day, vm);
    return dailyQuoteFor(day);
  }

  static Future<void> _putPendingQuote(DateTime day, WorkoutQuoteVm vm) async {
    if (!Hive.isBoxOpen(_flagsBoxName)) await Hive.openBox(_flagsBoxName);
    await Hive.box(_flagsBoxName).put(_pendingQuoteKey, {
      'day': dayKey(day),
      'text': vm.quote.trim(),
      'metadata': _quoteMetadata(vm),
    });
  }

  /// Writes the day's pending quote into the journal. Called when the user
  /// submits text; no-op if already registered or nothing is pending.
  static Future<void> registerDailyQuote({required DateTime day}) async {
    if (_savedQuoteFor(day) != null) return;
    final pending = dailyQuoteFor(day);
    if (pending == null) return;
    final box = await ensureBox();
    await box.add(
      JournalEntryModel(
        id: _newId(),
        type: 'quote',
        createdAt: pending.createdAt,
        text: pending.text,
        source: 'journal',
        metadata: Map<String, dynamic>.from(pending.metadata),
      ),
    );
  }

  /// Replaces the day's quote with another random acquired quote.
  static Future<JournalEntryModel?> randomizeDailyQuote({
    required DateTime day,
  }) async {
    final current = dailyQuoteFor(day);
    await BookQuoteService.ensureLoaded();
    final next =
        WorkoutMotivationService.randomDailyQuote(
          excludeQuote: current?.text,
          excludeItemId: current?.metadata['itemId'] as String?,
        ) ??
        WorkoutMotivationService.fallbackQuote;

    final saved = _savedQuoteFor(day);
    if (saved != null) {
      saved
        ..text = next.quote.trim()
        ..source = 'journal'
        ..metadata = _quoteMetadata(next);
      await saved.save();
      return saved;
    }
    if (!isSameDay(day, DateTime.now())) return null;
    await _putPendingQuote(day, next);
    return dailyQuoteFor(day);
  }

  static Map<String, dynamic> _quoteMetadata(WorkoutQuoteVm vm) {
    return {
      'itemId': vm.itemId,
      'author': vm.author,
      'aboutAuthor': vm.aboutAuthor,
      if (vm.imageIndex != null) 'imageIndex': vm.imageIndex,
      if (vm.imageAsset != null) 'imageAsset': vm.imageAsset,
      if (vm.fullText?.trim().isNotEmpty == true) 'fullText': vm.fullText,
    };
  }

  @Deprecated('Use ensureDailyQuote')
  static Future<JournalEntryModel?> addCampaignQuoteIfNeeded({
    required DateTime day,
  }) => ensureDailyQuote(day: day);

  static List<JournalEntryModel> entriesForDay(DateTime day) {
    if (!Hive.isBoxOpen(boxName)) return const [];
    final box = Hive.box<JournalEntryModel>(boxName);
    final start = DateTime(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));
    final entries = _withoutFocusmateDuplicates(
      box.values.where(
        (e) => !e.createdAt.isBefore(start) && e.createdAt.isBefore(end),
      ),
    )..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return entries;
  }

  static String dayKey(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';

  static DateTime dayOnly(DateTime day) =>
      DateTime(day.year, day.month, day.day);

  static bool isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Lightweight scan: only calendar days that have at least one entry.
  /// Does not materialize full day feeds — call only when opening the picker.
  static List<DateTime> daysWithEntries({bool includeToday = true}) {
    if (!Hive.isBoxOpen(boxName)) {
      return includeToday ? [dayOnly(DateTime.now())] : const [];
    }
    final keys = <String>{};
    for (final entry in Hive.box<JournalEntryModel>(boxName).values) {
      // Quotes alone still mark the day as available.
      keys.add(dayKey(entry.createdAt));
    }
    if (includeToday) keys.add(dayKey(DateTime.now()));

    final days =
        keys.map((key) {
            final parts = key.split('-');
            return DateTime(
              int.parse(parts[0]),
              int.parse(parts[1]),
              int.parse(parts[2]),
            );
          }).toList()
          ..sort((a, b) => a.compareTo(b)); // oldest → newest for reverse lists
    return days;
  }

  /// Groups [days] (oldest→newest) into month buckets, each day's list ascending.
  static List<({int year, int month, List<DateTime> days})> groupDaysByMonth(
    List<DateTime> days,
  ) {
    final groups = <({int year, int month, List<DateTime> days})>[];
    for (final day in days) {
      if (groups.isEmpty ||
          groups.last.year != day.year ||
          groups.last.month != day.month) {
        groups.add((year: day.year, month: day.month, days: [day]));
      } else {
        groups.last.days.add(day);
      }
    }
    return groups;
  }

  /// Most recent completed session for [day], optionally filtered by [source].
  static JournalEntryModel? latestSessionForDay(
    DateTime day, {
    String? source,
  }) {
    final sessions = entriesForDay(day).where((e) {
      if (!e.isSession) return false;
      if (source == null) return true;
      return e.source == source;
    }).toList();
    if (sessions.isEmpty) return null;
    return sessions.last;
  }

  static Future<void> deleteEntry(JournalEntryModel entry) async {
    final id = entry.id;
    final shared = isSharedWithFriends(entry);
    await entry.delete();
    if (shared) await JournalShareService.instance.enqueueUnpublish(id);
  }
}
