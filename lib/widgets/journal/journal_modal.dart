import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart' as ap;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:solo_level_system/constants/app_ui_sizes.dart';
import 'package:solo_level_system/constants/color_palette.dart';
import 'package:solo_level_system/models/enhanced_audio_model.dart';
import 'package:solo_level_system/models/journal_entry_model.dart';
import 'package:solo_level_system/models/user_progress_model.dart';
import 'package:solo_level_system/screens/friends_screen.dart';
import 'package:solo_level_system/services/app_nav.dart';
import 'package:solo_level_system/services/auth_service.dart';
import 'package:solo_level_system/utils/card_repository.dart';
import 'package:solo_level_system/utils/image_utils.dart';
import 'package:solo_level_system/utils/journal_service.dart';
import 'package:solo_level_system/utils/media_permissions.dart';
import 'package:solo_level_system/widgets/cards/collectible_card.dart';
import 'package:solo_level_system/widgets/cards/image_card_dialog.dart';
import 'package:solo_level_system/widgets/common/app_snack.dart';
import 'package:solo_level_system/widgets/common/centered_app_modal.dart';
import 'package:solo_level_system/widgets/common/on_off_toggle.dart';
import 'package:solo_level_system/widgets/common/settings_rect_chip.dart';
import 'package:solo_level_system/widgets/game_icon_widget.dart';

class JournalModalResult {
  /// True when the modal was opened after a finished focus session and the
  /// user dismissed it (paused break should resume).
  final bool resumeBreak;
  final String? audioPath;
  final String? imagePath;

  const JournalModalResult({
    this.resumeBreak = false,
    this.audioPath,
    this.imagePath,
  });
}

/// Opens the shared journal as a floating centered modal.
Future<JournalModalResult?> showJournalModal(
  BuildContext context, {
  bool awaitingBreakResume = false,
  String source = 'free',
  String? projectName,

  /// When set, ensures an in-progress workout session note for grouping.
  String? workoutSessionId,

  /// Prefer attaching composer input to the active/latest session note.
  bool preferSessionNotes = false,

  /// Hex accent for project/set grouping (misc falls back to primary).
  String? accentColorHex,
}) {
  return showCenteredAppModal<JournalModalResult>(
    context: context,
    barrierDismissible: true,
    heightFraction: 0.86,
    builder: (ctx) => JournalModal(
      awaitingBreakResume: awaitingBreakResume,
      source: source,
      projectName: projectName,
      workoutSessionId: workoutSessionId,
      preferSessionNotes: preferSessionNotes,
      accentColorHex: accentColorHex,
    ),
  );
}

class JournalOpenButton extends StatelessWidget {
  final VoidCallback onPressed;
  final VoidCallback? onLongPress;
  final String tooltip;

  /// When non-null, shows whether post-session auto-open is enabled.
  final bool? autoOpenAfterSession;

  const JournalOpenButton({
    super.key,
    required this.onPressed,
    this.onLongPress,
    this.tooltip = 'Journal',
    this.autoOpenAfterSession,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final autoOpen = autoOpenAfterSession;
    final tip = autoOpen == null
        ? tooltip
        : autoOpen
        ? 'Journal · Auto-open On (long-press to turn off)'
        : 'Journal · Auto-open Off (long-press to turn on)';
    return Tooltip(
      message: tip,
      child: InkWell(
        onTap: onPressed,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(AppUiSizes.radiusSm),
        child: SizedBox(
          width: 40,
          height: 40,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(
                autoOpen == false ? Icons.menu_book_outlined : Icons.menu_book,
                size: 22,
                color: theme.colorScheme.onSurface.withValues(
                  alpha: autoOpen == false ? 0.55 : 0.85,
                ),
              ),
              if (autoOpen != null)
                Positioned(
                  right: 6,
                  bottom: 6,
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: autoOpen
                          ? theme.colorScheme.primary
                          : theme.colorScheme.outline.withValues(alpha: 0.7),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class JournalModal extends StatefulWidget {
  final bool awaitingBreakResume;
  final String source;
  final String? projectName;
  final String? workoutSessionId;
  final bool preferSessionNotes;
  final String? accentColorHex;

  const JournalModal({
    super.key,
    this.awaitingBreakResume = false,
    this.source = 'free',
    this.projectName,
    this.workoutSessionId,
    this.preferSessionNotes = false,
    this.accentColorHex,
  });

  @override
  State<JournalModal> createState() => _JournalModalState();
}

class _JournalModalState extends State<JournalModal> {
  final _textController = TextEditingController();
  final _scrollController = ScrollController();
  final _datePickerScrollController = ScrollController();

  late DateTime _selectedDay;
  bool _showDatePicker = false;

  /// Loaded only when the date selector opens (not while viewing a day).
  List<DateTime>? _availableDays;

  /// false = "Today" (selected day only), true = "Scroll" (all days, newest
  /// at the bottom, older days load as you scroll up).
  bool _scrollMode = false;

  /// false = "Solo" (default), true = "Friends": new text/photos/audio are
  /// also published to friends (queued offline, uploaded when possible).
  bool _friendsVisible = false;

  /// Composer task mode: sent text becomes a task until ticked off.
  bool _taskMode = false;

  /// Scroll mode: days with content currently materialized (newest first).
  static const int _initialScrollDays = 3;
  static const int _scrollDaysPerPage = 3;
  int _visibleDays = _initialScrollDays;
  bool _loadingMoreDays = false;
  final _feedController = ScrollController();

  bool _sendingText = false;
  bool _sessionNoteEnabled = false;
  String? _attachSessionId;
  int _lastFeedLength = -1;

  String? get _activeParentSessionId =>
      _sessionNoteEnabled ? _attachSessionId : null;

  bool get _canAttachSessionNote => _attachSessionId != null;

  @override
  void initState() {
    super.initState();
    _selectedDay = JournalService.dayOnly(DateTime.now());
    _scrollMode = JournalService.scrollModeEnabled;
    _friendsVisible =
        JournalService.friendsVisibilityEnabled &&
        AccountSession.instance.loggedIn.value;
    _taskMode = JournalService.taskModeEnabled;
    // After a completed focus session, or during an active workout set.
    _sessionNoteEnabled =
        widget.awaitingBreakResume || widget.preferSessionNotes;
    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    await JournalService.ensureBox();
    // A photo taken just before Android killed the app comes back here.
    final recovered = await recoverLostPhoto();
    if (recovered != null) {
      await JournalService.addImage(
        mediaPath: recovered,
        source: widget.source,
      );
    }
    await JournalService.ensureDailyQuote(day: _selectedDay);

    if (widget.workoutSessionId != null &&
        widget.workoutSessionId!.trim().isNotEmpty) {
      final workoutNote = await JournalService.ensureActiveWorkoutSessionNote(
        workoutSessionId: widget.workoutSessionId!,
        routineName: widget.projectName ?? 'Workout',
        accentColorHex: widget.accentColorHex,
      );
      _attachSessionId = workoutNote.id;
      _sessionNoteEnabled = true;
    } else {
      final latest = JournalService.latestSessionForDay(
        _selectedDay,
        source: widget.source == 'free' ? null : widget.source,
      );
      _attachSessionId = latest?.id;
      if ((widget.awaitingBreakResume || widget.preferSessionNotes) &&
          _attachSessionId != null) {
        _sessionNoteEnabled = true;
      }
    }

    if (mounted) {
      setState(() {});
      _scrollToEnd(jump: true);
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    _scrollController.dispose();
    _feedController.dispose();
    _datePickerScrollController.dispose();
    super.dispose();
  }

  Future<void> _setTaskMode(bool enabled) async {
    setState(() => _taskMode = enabled);
    await JournalService.setTaskModeEnabled(enabled);
  }

  Future<void> _setFriendsVisible(bool enabled) async {
    if (enabled && !AccountSession.instance.loggedIn.value) {
      // Close journal, then jump to Settings → Integrations for sign-in.
      if (mounted) {
        Navigator.of(
          context,
        ).pop(JournalModalResult(resumeBreak: widget.awaitingBreakResume));
      }
      AppNav.openSettingsAccount();
      return;
    }
    setState(() => _friendsVisible = enabled);
    await JournalService.setFriendsVisibilityEnabled(enabled);
  }

  void _openFriendsHub() {
    FriendsScreen.open(context);
  }

  Future<void> _setScrollMode(bool enabled) async {
    await JournalService.setScrollModeEnabled(enabled);
    final today = JournalService.dayOnly(DateTime.now());
    await JournalService.ensureDailyQuote(day: today);
    if (!mounted) return;
    setState(() {
      _scrollMode = enabled;
      _showDatePicker = false;
      _visibleDays = _initialScrollDays;
      _loadingMoreDays = false;
      _lastFeedLength = -1;
      // "Today" always means today, even if a past day was browsed before.
      _selectedDay = today;
    });
    _scrollToEnd(jump: true);
  }

  /// Scroll mode: reveal the next page of older days (called when the top
  /// sentinel of the reversed list gets built, i.e. the user reached it).
  void _loadMoreDays() {
    if (_loadingMoreDays) return;
    _loadingMoreDays = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _visibleDays += _scrollDaysPerPage;
        _loadingMoreDays = false;
      });
    });
  }

  Future<void> _toggleDatePicker() async {
    if (_scrollMode) return;
    if (_showDatePicker) {
      setState(() => _showDatePicker = false);
      return;
    }
    // Lazy: only scan day keys when opening the selector.
    final days = JournalService.daysWithEntries(includeToday: true);
    setState(() {
      _availableDays = days;
      _showDatePicker = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_datePickerScrollController.hasClients) return;
      // reverse:true → offset 0 shows the latest month at the bottom edge.
      _datePickerScrollController.jumpTo(0);
    });
  }

  Future<void> _selectDay(DateTime day) async {
    final next = JournalService.dayOnly(day);
    setState(() {
      _selectedDay = next;
      _showDatePicker = false;
      _lastFeedLength = -1;
    });
    await JournalService.ensureDailyQuote(day: next);
    if (!mounted) return;
    setState(() {});
    _scrollToEnd(jump: true);
  }

  static const _monthNames = <String>[
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  Future<void> _citeQuote(JournalEntryModel quoteEntry) async {
    final quote = (quoteEntry.text ?? '').trim();
    if (quote.isEmpty) return;
    final author =
        (quoteEntry.metadata['author'] as String?)?.trim().isNotEmpty == true
        ? quoteEntry.metadata['author'] as String
        : 'Unknown';
    await JournalService.addCitation(
      quote: quote,
      author: author,
      source: widget.source,
      parentSessionId: _activeParentSessionId,
    );
    await _scrollToEnd();
  }

  Future<void> _submitText() async {
    final text = _textController.text.trim();
    if (text.isEmpty || _sendingText) return;
    setState(() => _sendingText = true);
    try {
      await JournalService.addText(
        text: text,
        source: widget.source,
        parentSessionId: _activeParentSessionId,
        asTask: _taskMode,
      );
      _textController.clear();
      await _scrollToEnd();
    } finally {
      if (mounted) setState(() => _sendingText = false);
    }
  }

  Future<void> _capturePhoto() async {
    final path = await capturePhoto(context);
    if (path == null) return;
    await JournalService.addImage(
      mediaPath: path,
      source: widget.source,
      parentSessionId: _activeParentSessionId,
    );
    if (!mounted) return;
    await _scrollToEnd();
  }

  Future<void> _onAudioCaptured(EnhancedAudioModel audio) async {
    await JournalService.addAudio(
      mediaPath: audio.filePath,
      durationMs: audio.durationMs,
      source: widget.source,
      parentSessionId: _activeParentSessionId,
    );
    if (!Hive.isBoxOpen('audioFiles')) {
      await Hive.openBox<EnhancedAudioModel>('audioFiles');
    }
    await Hive.box<EnhancedAudioModel>('audioFiles').add(audio);
    if (!mounted) return;
    await _scrollToEnd();
  }

  Future<void> _scrollToEnd({bool jump = false}) async {
    await Future<void>.delayed(Duration(milliseconds: jump ? 16 : 80));
    if (_scrollMode) {
      // Reversed list: offset 0 is the latest entry at the bottom.
      if (!_feedController.hasClients) return;
      if (jump) {
        _feedController.jumpTo(0);
      } else {
        await _feedController.animateTo(
          0,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
      return;
    }
    if (!_scrollController.hasClients) return;
    final target = _scrollController.position.maxScrollExtent;
    if (jump) {
      _scrollController.jumpTo(target);
      // Layout can grow after first paint (images/audio); pin again.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scrollController.hasClients) return;
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      });
      return;
    }
    await _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  void _pinToLatestIfNeeded(int feedLength) {
    if (feedLength <= 0) {
      _lastFeedLength = feedLength;
      return;
    }
    final grew = feedLength != _lastFeedLength;
    _lastFeedLength = feedLength;
    if (!grew && _scrollController.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_scrollToEnd(jump: !grew));
    });
  }

  String _formatDate(DateTime d) => '${d.month} - ${d.day} - ${d.year}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppUiSizes.lg,
            AppUiSizes.md,
            AppUiSizes.md,
            AppUiSizes.sm,
          ),
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: _scrollMode ? null : _toggleDatePicker,
                  borderRadius: BorderRadius.circular(AppUiSizes.radiusSm),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _scrollMode ? 'Journal' : _formatDate(_selectedDay),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                          ),
                        ),
                        if (!_scrollMode) ...[
                          const SizedBox(width: 4),
                          Icon(
                            _showDatePicker
                                ? Icons.expand_less
                                : Icons.expand_more,
                            size: 20,
                            color: AppColorPalette.grey700,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              Tooltip(
                message: _friendsVisible
                    ? 'New entries are shared with friends'
                    : 'New entries stay on this device',
                child: OnOffToggle(
                  value: _friendsVisible,
                  onChanged: _setFriendsVisible,
                  onLabel: 'Friends',
                  offLabel: 'Solo',
                  activeColor: AppColorPalette.primary,
                  size: SettingsRectChipSize.compact,
                ),
              ),
              if (_friendsVisible) ...[
                const SizedBox(width: AppUiSizes.xs),
                IconButton(
                  tooltip: 'Add friend',
                  onPressed: _openFriendsHub,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.person_add_alt_1),
                ),
              ],
              const SizedBox(width: AppUiSizes.sm),
              OnOffToggle(
                value: _scrollMode,
                onChanged: _setScrollMode,
                onLabel: 'Scroll',
                offLabel: 'Today',
                activeColor: AppColorPalette.primary,
                size: SettingsRectChipSize.compact,
              ),
            ],
          ),
        ),
        Divider(height: 1, color: theme.dividerColor.withValues(alpha: 0.5)),
        Expanded(
          child: _showDatePicker
              ? _buildDatePicker(theme)
              : (!Hive.isBoxOpen(JournalService.boxName)
                    ? const Center(child: CircularProgressIndicator())
                    : ValueListenableBuilder(
                        valueListenable: Hive.box<JournalEntryModel>(
                          JournalService.boxName,
                        ).listenable(),
                        builder: (context, box, _) {
                          if (_scrollMode) return _buildScrollFeed(theme);
                          // Lazy: only materialize the selected day's entries.
                          final entries = JournalService.entriesForDay(
                            _selectedDay,
                          );
                          final feed = _buildJournalFeed(entries);
                          final primary = theme.primaryColor;
                          _pinToLatestIfNeeded(feed.length);

                          return LayoutBuilder(
                            builder: (context, constraints) {
                              return Column(
                                children: [
                                  ListenableBuilder(
                                    listenable:
                                        JournalService.pendingQuoteListenable(),
                                    builder: (context, _) {
                                      final quote =
                                          JournalService.dailyQuoteFor(
                                            _selectedDay,
                                          );
                                      if (quote == null) {
                                        return const SizedBox.shrink();
                                      }
                                      // Cap quote height when the keyboard
                                      // shrinks the sheet so the composer
                                      // never overflows.
                                      return ConstrainedBox(
                                        constraints: BoxConstraints(
                                          maxHeight: max(
                                            48.0,
                                            constraints.maxHeight * 0.35,
                                          ),
                                        ),
                                        child: SingleChildScrollView(
                                          padding: const EdgeInsets.fromLTRB(
                                            AppUiSizes.lg,
                                            AppUiSizes.md,
                                            AppUiSizes.lg,
                                            0,
                                          ),
                                          child: _QuoteCallout(
                                            key: ValueKey(
                                              JournalService.dayKey(
                                                _selectedDay,
                                              ),
                                            ),
                                            entry: quote,
                                            onCite: () => _citeQuote(quote),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                  if (JournalService.isSameDay(
                                    _selectedDay,
                                    DateTime.now(),
                                  ))
                                    _CarriedTasks(
                                      tasks: JournalService.openTasksBefore(
                                        _selectedDay,
                                      ),
                                      maxHeight: constraints.maxHeight * 0.3,
                                    ),
                                  Expanded(
                                    child: feed.isEmpty
                                        ? Center(
                                            child: Padding(
                                              padding: const EdgeInsets.all(
                                                AppUiSizes.xxl,
                                              ),
                                              child: Text(
                                                widget.awaitingBreakResume
                                                    ? 'Session complete. Capture a note, clip, or photo — then close to start your break.'
                                                    : 'Your journal is empty for this day.\nWrite, record, or snap something.',
                                                textAlign: TextAlign.center,
                                                style: theme
                                                    .textTheme
                                                    .bodyMedium
                                                    ?.copyWith(
                                                      color: AppColorPalette
                                                          .grey700,
                                                      height: 1.4,
                                                    ),
                                              ),
                                            ),
                                          )
                                        : ListView.separated(
                                            controller: _scrollController,
                                            physics:
                                                const AlwaysScrollableScrollPhysics(),
                                            padding: const EdgeInsets.fromLTRB(
                                              AppUiSizes.lg,
                                              AppUiSizes.md,
                                              AppUiSizes.lg,
                                              AppUiSizes.md,
                                            ),
                                            itemCount: feed.length,
                                            separatorBuilder: (_, __) =>
                                                const SizedBox(
                                                  height: AppUiSizes.md,
                                                ),
                                            itemBuilder: (context, index) {
                                              return _FeedItemView(
                                                item: feed[index],
                                                primary: primary,
                                              );
                                            },
                                          ),
                                  ),
                                ],
                              );
                            },
                          );
                        },
                      )),
        ),
        if (!_showDatePicker)
          _ComposerBar(
            controller: _textController,
            sending: _sendingText,
            showSessionNoteToggle: _canAttachSessionNote,
            sessionNoteEnabled: _sessionNoteEnabled,
            onSessionNoteChanged: (v) =>
                setState(() => _sessionNoteEnabled = v),
            onSubmitText: _submitText,
            taskMode: _taskMode,
            onTaskModeChanged: _setTaskMode,
            onCapturePhoto: _capturePhoto,
            onAudioCaptured: _onAudioCaptured,
          ),
      ],
    );
  }

  /// "Scroll" view: every day in one reversed list. Offset 0 is the latest
  /// entry, so it opens at the newest content and older days are prepended
  /// without any scroll jump. Only a few days are materialized at a time;
  /// reaching the top sentinel pages in more, and rows build lazily, so a
  /// huge journal (or one very long day) stays cheap.
  Widget _buildScrollFeed(ThemeData theme) {
    final grouped = JournalService.entriesGroupedByDay();
    final todayKey = JournalService.dayKey(DateTime.now());

    // Days worth showing: anything with real content, plus today.
    final keys = <String>[
      for (final e in grouped.entries)
        if (e.key == todayKey || e.value.any((x) => !x.isQuote)) e.key,
    ];
    if (!keys.contains(todayKey)) keys.add(todayKey);
    keys.sort(); // yyyy-MM-dd sorts chronologically

    final shown = min(_visibleDays, keys.length);
    final visibleKeys = keys.sublist(keys.length - shown);
    final hasMore = shown < keys.length;

    // Oldest → newest; the list is reversed so index 0 renders at the bottom.
    final rows = <_ScrollRow>[];
    for (final key in visibleKeys) {
      final day = DateTime.parse(key);
      final dayEntries = grouped[key] ?? const <JournalEntryModel>[];
      rows.add(_ScrollDayHeader(day, isToday: key == todayKey));
      for (final e in dayEntries) {
        if (e.isQuote) {
          rows.add(_ScrollQuoteRow(e));
          break;
        }
      }
      final feed = _buildJournalFeed(dayEntries);
      if (feed.isEmpty) {
        rows.add(const _ScrollEmptyRow());
      } else {
        for (final item in feed) {
          rows.add(_ScrollFeedRow(item));
        }
      }
    }

    final primary = theme.primaryColor;
    return ListView.builder(
      key: const ValueKey('journal-scroll-feed'),
      controller: _feedController,
      reverse: true,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppUiSizes.lg,
        AppUiSizes.md,
        AppUiSizes.lg,
        AppUiSizes.md,
      ),
      // +1: sentinel at the very top (last index of a reversed list).
      itemCount: rows.length + 1,
      itemBuilder: (context, index) {
        if (index == rows.length) {
          if (hasMore) {
            _loadMoreDays();
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: AppUiSizes.md),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            );
          }
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: AppUiSizes.md),
            child: Center(
              child: Text(
                'Beginning of your journal',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: AppColorPalette.grey700,
                ),
              ),
            ),
          );
        }

        final row = rows[rows.length - 1 - index];
        final Widget child = switch (row) {
          _ScrollDayHeader(:final day, :final isToday) => Padding(
            padding: const EdgeInsets.only(top: AppUiSizes.sm),
            child: Row(
              children: [
                Text(
                  isToday ? 'Today · ${_formatDate(day)}' : _formatDate(day),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColorPalette.grey700,
                  ),
                ),
                const SizedBox(width: AppUiSizes.sm),
                Expanded(
                  child: Divider(
                    height: 1,
                    color: theme.dividerColor.withValues(alpha: 0.6),
                  ),
                ),
              ],
            ),
          ),
          _ScrollQuoteRow(:final quote) => _QuoteTile(
            entry: quote,
            onCite: () => _citeQuote(quote),
          ),
          _ScrollFeedRow(:final item) => _FeedItemView(
            item: item,
            primary: primary,
          ),
          _ScrollEmptyRow() => Padding(
            padding: const EdgeInsets.symmetric(vertical: AppUiSizes.sm),
            child: Text(
              'Nothing yet today.\nWrite, record, or snap something.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppColorPalette.grey700,
                height: 1.4,
              ),
            ),
          ),
        };
        return Padding(
          padding: const EdgeInsets.only(bottom: AppUiSizes.md),
          child: child,
        );
      },
    );
  }

  Widget _buildDatePicker(ThemeData theme) {
    final days = _availableDays ?? const <DateTime>[];
    // Oldest→newest groups; reverse ListView + reverse index → latest at bottom.
    final groups = JournalService.groupDaysByMonth(days);
    return ListView.builder(
      controller: _datePickerScrollController,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(
        AppUiSizes.lg,
        AppUiSizes.md,
        AppUiSizes.lg,
        AppUiSizes.lg,
      ),
      itemCount: groups.length,
      itemBuilder: (context, index) {
        final group = groups[groups.length - 1 - index];
        final monthLabel = '${_monthNames[group.month - 1]} ${group.year}';
        return Padding(
          padding: const EdgeInsets.only(bottom: AppUiSizes.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                monthLabel,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: AppUiSizes.sm),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (var i = 0; i < group.days.length; i++) ...[
                    if (i > 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text(
                          '|',
                          style: TextStyle(
                            color: AppColorPalette.grey700,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    _DateChip(
                      day: group.days[i].day,
                      selected: JournalService.isSameDay(
                        group.days[i],
                        _selectedDay,
                      ),
                      onTap: () => _selectDay(group.days[i]),
                    ),
                  ],
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DateChip extends StatelessWidget {
  final int day;
  final bool selected;
  final VoidCallback onTap;

  const _DateChip({
    required this.day,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppUiSizes.radiusSm),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Text(
          '$day',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
            color: selected ? theme.primaryColor : null,
            decoration: selected ? TextDecoration.underline : null,
            decorationColor: theme.primaryColor,
          ),
        ),
      ),
    );
  }
}

List<_FeedItem> _buildJournalFeed(List<JournalEntryModel> entries) {
  final sessionsById = {
    for (final e in entries.where((e) => e.isSession)) e.id: e,
  };
  final childrenBySession = <String, List<JournalEntryModel>>{};
  final attachedIds = <String>{};

  for (final entry in entries) {
    if (entry.isSession || entry.isQuote) continue;
    final parentId = JournalService.parentSessionIdOf(entry);
    if (parentId == null || !sessionsById.containsKey(parentId)) continue;
    childrenBySession.putIfAbsent(parentId, () => []).add(entry);
    attachedIds.add(entry.id);
  }

  final feed = <_FeedItem>[];
  for (final entry in entries) {
    if (attachedIds.contains(entry.id)) continue;
    // Quotes are pinned above the scrollable feed.
    if (entry.isQuote) continue;
    if (entry.isSession) {
      feed.add(
        _FeedSessionBlock(
          session: entry,
          children: childrenBySession[entry.id] ?? const [],
        ),
      );
      continue;
    }
    feed.add(_FeedLoose(entry));
  }
  return feed;
}

sealed class _FeedItem {
  const _FeedItem();
}

/// One row of the "Scroll" journal view.
sealed class _ScrollRow {
  const _ScrollRow();
}

class _ScrollDayHeader extends _ScrollRow {
  final DateTime day;
  final bool isToday;
  const _ScrollDayHeader(this.day, {required this.isToday});
}

class _ScrollQuoteRow extends _ScrollRow {
  final JournalEntryModel quote;
  const _ScrollQuoteRow(this.quote);
}

class _ScrollFeedRow extends _ScrollRow {
  final _FeedItem item;
  const _ScrollFeedRow(this.item);
}

/// Shown for a day with only a quote / nothing yet (today).
class _ScrollEmptyRow extends _ScrollRow {
  const _ScrollEmptyRow();
}

class _FeedLoose extends _FeedItem {
  final JournalEntryModel entry;
  const _FeedLoose(this.entry);
}

class _FeedSessionBlock extends _FeedItem {
  final JournalEntryModel session;
  final List<JournalEntryModel> children;
  const _FeedSessionBlock({required this.session, required this.children});
}

class _FeedItemView extends StatelessWidget {
  final _FeedItem item;
  final Color primary;

  const _FeedItemView({required this.item, required this.primary});

  @override
  Widget build(BuildContext context) {
    return switch (item) {
      _FeedLoose(:final entry) => _JournalContentTile(entry: entry),
      _FeedSessionBlock(:final session, :final children) => _SessionBlock(
        session: session,
        children: children,
        accent: JournalService.resolveGroupingColor(session) ?? primary,
      ),
    };
  }
}

class _SessionBlock extends StatelessWidget {
  final JournalEntryModel session;
  final List<JournalEntryModel> children;
  final Color accent;

  const _SessionBlock({
    required this.session,
    required this.children,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = JournalService.formatSessionTitle(session);

    final header = Text(
      title,
      style: theme.textTheme.titleSmall?.copyWith(
        color: accent,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.15,
        height: 1.25,
      ),
    );

    if (children.isEmpty) return header;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                header,
                const SizedBox(height: AppUiSizes.sm),
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const SizedBox(height: AppUiSizes.sm),
                  _JournalContentTile(entry: children[i]),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppUiSizes.sm),
          Container(
            width: 3,
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
        ],
      ),
    );
  }
}

class _JournalContentTile extends StatelessWidget {
  final JournalEntryModel entry;

  const _JournalContentTile({required this.entry});

  @override
  Widget build(BuildContext context) {
    final Widget tile;
    if (entry.isAudio) {
      tile = _AudioTile(
        path: entry.mediaPath ?? '',
        durationMs: entry.durationMs,
      );
    } else if (entry.isImage) {
      tile = _ImageTile(path: entry.mediaPath ?? '');
    } else {
      tile = _TextTile(entry: entry);
    }
    if (!JournalService.isSharedWithFriends(entry)) return tile;

    final published = JournalService.isPublished(entry);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: tile),
        Padding(
          padding: const EdgeInsets.only(left: 4, top: 2),
          child: Tooltip(
            message: published
                ? 'Shared with friends'
                : 'Will be shared with friends when online',
            child: Icon(
              published
                  ? Icons.people_alt_outlined
                  : Icons.cloud_upload_outlined,
              size: 14,
              color: AppColorPalette.grey700,
            ),
          ),
        ),
      ],
    );
  }
}

/// Journal media tiles for content that isn't a local journal entry (e.g. a
/// friend's shared photo/clip downloaded to a cache file).
class JournalImageTile extends StatelessWidget {
  final String path;
  const JournalImageTile({super.key, required this.path});

  @override
  Widget build(BuildContext context) => _ImageTile(path: path);
}

class JournalAudioTile extends StatelessWidget {
  final String path;
  final int? durationMs;
  const JournalAudioTile({super.key, required this.path, this.durationMs});

  @override
  Widget build(BuildContext context) =>
      _AudioTile(path: path, durationMs: durationMs);
}

class _ComposerBar extends StatefulWidget {
  final TextEditingController controller;
  final bool sending;
  final bool showSessionNoteToggle;
  final bool sessionNoteEnabled;
  final ValueChanged<bool> onSessionNoteChanged;
  final VoidCallback onSubmitText;
  final bool taskMode;
  final ValueChanged<bool> onTaskModeChanged;
  final VoidCallback onCapturePhoto;
  final ValueChanged<EnhancedAudioModel> onAudioCaptured;

  const _ComposerBar({
    required this.controller,
    required this.sending,
    required this.showSessionNoteToggle,
    required this.sessionNoteEnabled,
    required this.onSessionNoteChanged,
    required this.onSubmitText,
    required this.taskMode,
    required this.onTaskModeChanged,
    required this.onCapturePhoto,
    required this.onAudioCaptured,
  });

  @override
  State<_ComposerBar> createState() => _ComposerBarState();
}

class _ComposerBarState extends State<_ComposerBar> {
  late final FocusNode _focusNode;
  bool _recording = false;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode();
    _focusNode.addListener(_onFocusChange);
  }

  void _onFocusChange() {
    if (mounted) setState(() {});
  }

  void _submit() {
    widget.onSubmitText();
    // In task mode keep the field focused to jot several tasks in a row.
    if (widget.taskMode) _focusNode.requestFocus();
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.primaryColor;
    // Dialog already pads for the keyboard; skip SafeArea bottom while the
    // keyboard is up so we don't stack ~home-indicator padding on top.
    final view = View.of(context);
    final keyboardBottom = EdgeInsets.fromViewPadding(
      view.viewInsets,
      view.devicePixelRatio,
    ).bottom;
    final keyboardOpen = keyboardBottom > 0;
    final textFocused = _focusNode.hasFocus;

    return Material(
      color: theme.colorScheme.surface,
      elevation: 6,
      shadowColor: Colors.black26,
      child: SafeArea(
        top: false,
        bottom: !keyboardOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppUiSizes.md,
            AppUiSizes.sm,
            AppUiSizes.md,
            AppUiSizes.md,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.showSessionNoteToggle) ...[
                SettingsRectChip(
                  label: 'session note',
                  selected: widget.sessionNoteEnabled,
                  activeColor: accent,
                  size: SettingsRectChipSize.compact,
                  onTap: () =>
                      widget.onSessionNoteChanged(!widget.sessionNoteEnabled),
                ),
                const SizedBox(height: AppUiSizes.sm),
              ],
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: widget.controller,
                      focusNode: _focusNode,
                      minLines: 1,
                      maxLines: keyboardOpen || textFocused ? 2 : 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        hintText: widget.taskMode ? 'new task' : 'text input',
                        prefixIcon: widget.taskMode
                            ? Icon(
                                Icons.check_box_outline_blank_rounded,
                                size: 18,
                                color: accent,
                              )
                            : null,
                        filled: true,
                        fillColor: theme.colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.55),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: AppUiSizes.md,
                          vertical: AppUiSizes.sm + 2,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(
                            AppUiSizes.radiusMd,
                          ),
                          borderSide: BorderSide.none,
                        ),
                        suffixIcon: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Task mode toggle: shown while typing (or
                            // while on, so it's clear sends become tasks).
                            if (textFocused || widget.taskMode)
                              IconButton(
                                tooltip: widget.taskMode
                                    ? 'Task mode on — sends create tasks'
                                    : 'Task mode',
                                isSelected: widget.taskMode,
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  widget.onTaskModeChanged(!widget.taskMode);
                                  // Keep typing after toggling.
                                  _focusNode.requestFocus();
                                },
                                icon: Icon(
                                  Icons.add_task_rounded,
                                  color: AppColorPalette.grey700,
                                  size: 20,
                                ),
                                selectedIcon: Icon(
                                  Icons.task_alt_rounded,
                                  color: accent,
                                  size: 20,
                                ),
                              ),
                            IconButton(
                              tooltip: widget.taskMode ? 'Add task' : 'Send',
                              onPressed: widget.sending ? null : _submit,
                              icon: Icon(
                                Icons.send_rounded,
                                color: accent,
                                size: 20,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  // Hide mic/camera while typing so the field can use the
                  // width — but keep the recorder mounted (an unmounted mic
                  // button used to drop a running recording), and keep it
                  // visible while recording so it can be stopped.
                  Visibility(
                    visible: !textFocused || _recording,
                    maintainState: true,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(width: AppUiSizes.sm),
                        _JournalMicButton(
                          onRecordingComplete: widget.onAudioCaptured,
                          onRecordingChanged: (value) {
                            if (mounted) setState(() => _recording = value);
                          },
                        ),
                        if (!_recording) ...[
                          const SizedBox(width: AppUiSizes.sm),
                          _ComposerIconButton(
                            color: AppColorPalette.warning,
                            icon: Icons.photo_camera_outlined,
                            onTap: widget.onCapturePhoto,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ComposerIconButton extends StatelessWidget {
  final Color color;
  final IconData icon;
  final VoidCallback onTap;

  const _ComposerIconButton({
    required this.color,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(AppUiSizes.radiusSm),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppUiSizes.radiusSm),
        child: SizedBox(
          width: 48,
          height: 48,
          child: Icon(icon, color: Colors.white, size: 22),
        ),
      ),
    );
  }
}

class _JournalMicButton extends StatefulWidget {
  final ValueChanged<EnhancedAudioModel> onRecordingComplete;
  final ValueChanged<bool>? onRecordingChanged;

  const _JournalMicButton({
    required this.onRecordingComplete,
    this.onRecordingChanged,
  });

  @override
  State<_JournalMicButton> createState() => _JournalMicButtonState();
}

/// Tap to record, tap again to stop. Hardened against the ways it used to
/// get stuck or fail silently: permission denied (explained, with Settings),
/// double taps while starting, a `stop()` that never returns (timed out),
/// the OS ending the recording on its own (interruptions — UI resyncs from
/// the recorder's state stream), the widget going away mid-recording (the
/// clip is still saved), and empty/missing output files.
class _JournalMicButtonState extends State<_JournalMicButton>
    with SingleTickerProviderStateMixin {
  static const _stopTimeout = Duration(seconds: 5);

  final _recorder = AudioRecorder();
  StreamSubscription<RecordState>? _stateSub;
  bool _isRecording = false;
  bool _starting = false;
  bool _stopping = false;
  String? _currentPath;
  String _currentFormat = 'm4a';
  final _stopwatch = Stopwatch();
  Timer? _ticker;
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _stateSub = _recorder.onStateChanged().listen(
      _onRecorderState,
      onError: (Object e) => debugPrint('Journal mic state error: $e'),
    );
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _pulse.dispose();
    unawaited(_stateSub?.cancel());
    if (_isRecording || _starting) {
      // Modal closed mid-recording: keep what was recorded.
      unawaited(_finishInBackground());
    } else {
      unawaited(_recorder.dispose());
    }
    super.dispose();
  }

  Future<void> _finishInBackground() async {
    try {
      final path = await _recorder.stop().timeout(_stopTimeout);
      await _deliver(path ?? _currentPath, notify: false);
    } catch (e) {
      debugPrint('Journal mic stop on dispose failed: $e');
    } finally {
      unawaited(_recorder.dispose());
    }
  }

  void _setRecording(bool value) {
    if (value) {
      _stopwatch
        ..reset()
        ..start();
      _pulse.repeat(reverse: true);
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else {
      _stopwatch.stop();
      _ticker?.cancel();
      _ticker = null;
      _pulse
        ..stop()
        ..value = 0;
    }
    _isRecording = value;
    widget.onRecordingChanged?.call(value);
    if (mounted) setState(() {});
  }

  /// The OS (call, Siri, another app grabbing the mic…) can end a recording
  /// without us calling stop — reflect that instead of staying "recording".
  void _onRecorderState(RecordState state) {
    if (state == RecordState.stop && _isRecording && !_stopping) {
      final path = _currentPath;
      _setRecording(false);
      unawaited(_deliver(path, notify: true, interrupted: true));
    }
  }

  Future<void> _toggle() async {
    if (_starting || _stopping) return;
    if (_isRecording) {
      await _stop();
    } else {
      await _start();
    }
  }

  Future<void> _start() async {
    if (kIsWeb) {
      await showMediaErrorDialog(
        context,
        title: 'Recording unavailable',
        message: 'Voice notes aren\'t supported in the web version.',
      );
      return;
    }
    _starting = true;
    if (mounted) setState(() {});
    try {
      if (!await ensureMediaPermission(context, MediaPermission.microphone)) {
        return;
      }
      // Prompts natively on iOS/macOS; false = denied there.
      if (!await _recorder.hasPermission()) {
        if (mounted) {
          await showMediaBlockedDialog(context, MediaPermission.microphone);
        }
        return;
      }
      if (!mounted) return;

      final useAac = await _recorder.isEncoderSupported(AudioEncoder.aacLc);
      _currentFormat = useAac ? 'm4a' : 'wav';
      final directory = await getApplicationDocumentsDirectory();
      await directory.create(recursive: true);
      final filePath =
          '${directory.path}/journal_${DateTime.now().millisecondsSinceEpoch}.$_currentFormat';
      await _recorder.start(
        RecordConfig(
          encoder: useAac ? AudioEncoder.aacLc : AudioEncoder.wav,
          bitRate: useAac ? 96000 : 128000,
          sampleRate: 44100,
          numChannels: 1,
        ),
        path: filePath,
      );
      _currentPath = filePath;
      if (!mounted) return; // dispose() saves the clip.
      _setRecording(true);
    } catch (e) {
      debugPrint('Journal mic start failed: $e');
      try {
        await _recorder.cancel();
      } catch (_) {}
      if (mounted) {
        await showMediaErrorDialog(
          context,
          title: 'Couldn\'t start recording',
          message:
              'The microphone may be in use by another app. Close it and try again.',
        );
      }
    } finally {
      _starting = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _stop() async {
    if (_stopping || !_isRecording) return;
    _stopping = true;
    final fallbackPath = _currentPath;
    _setRecording(false);
    String? path;
    try {
      path = await _recorder.stop().timeout(_stopTimeout);
    } catch (e) {
      // A hung or failed stop must never leave the button stuck.
      debugPrint('Journal mic stop failed: $e');
      try {
        await _recorder.cancel().timeout(_stopTimeout);
      } catch (_) {}
    } finally {
      _stopping = false;
    }
    await _deliver(path ?? fallbackPath, notify: true);
  }

  Future<void> _deliver(
    String? path, {
    required bool notify,
    bool interrupted = false,
  }) async {
    _currentPath = null;
    final durationMs = _stopwatch.elapsedMilliseconds;
    final file = path == null || path.isEmpty ? null : File(path);
    final size = file != null && await file.exists() ? await file.length() : 0;
    // WAV/M4A headers alone are a few hundred bytes — nothing was captured.
    if (file == null || size < 1024) {
      if (file != null && await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
      if (notify && mounted) {
        await showMediaErrorDialog(
          context,
          title: 'Nothing recorded',
          message: interrupted
              ? 'Recording was interrupted before any audio was captured.'
              : 'No audio was captured. Check that your microphone works and try again.',
        );
      }
      return;
    }
    widget.onRecordingComplete(
      EnhancedAudioModel(
        filePath: file.path,
        fileName: file.path.replaceAll('\\', '/').split('/').last,
        createdAt: DateTime.now(),
        durationMs: durationMs,
        fileSizeBytes: size,
        format: _currentFormat,
        bitRate: _currentFormat == 'm4a' ? 96000 : 128000,
        sampleRate: 44100,
        channels: 1,
        title: 'Journal Recording',
        description: 'Journal audio capture',
        tags: const ['journal', 'session'],
        category: 'session',
      ),
    );
    if (interrupted && notify && mounted) {
      showAppSnack(context, text: 'Recording was interrupted — clip saved');
    }
  }

  String _elapsedLabel() {
    final secs = _stopwatch.elapsed.inSeconds;
    return '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final base = AppColorPalette.info;
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) {
        final scale = _isRecording ? 1 + (_pulse.value * 0.08) : 1.0;
        return Transform.scale(
          scale: scale,
          child: Tooltip(
            message: _isRecording
                ? 'Stop recording (${_elapsedLabel()})'
                : 'Record a voice note',
            child: Material(
              color: _isRecording ? AppColorPalette.error : base,
              borderRadius: BorderRadius.circular(AppUiSizes.radiusSm),
              child: InkWell(
                onTap: _toggle,
                borderRadius: BorderRadius.circular(AppUiSizes.radiusSm),
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: _starting
                      ? const Center(
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          ),
                        )
                      : _isRecording
                      ? Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              Icons.stop_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                            Text(
                              _elapsedLabel(),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        )
                      : const Icon(
                          Icons.mic_none_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Unfinished tasks from earlier days, pinned on today until ticked off.
class _CarriedTasks extends StatelessWidget {
  final List<JournalEntryModel> tasks;
  final double maxHeight;
  const _CarriedTasks({required this.tasks, required this.maxHeight});

  @override
  Widget build(BuildContext context) {
    if (tasks.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: max(72.0, maxHeight)),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(
          AppUiSizes.lg,
          AppUiSizes.md,
          AppUiSizes.lg,
          0,
        ),
        children: [
          Text(
            'Open tasks · ${tasks.length}',
            style: theme.textTheme.labelMedium?.copyWith(
              color: AppColorPalette.grey700,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppUiSizes.xs),
          for (final task in tasks) ...[
            _TaskTile(entry: task, showDate: true),
            const SizedBox(height: AppUiSizes.xs),
          ],
        ],
      ),
    );
  }
}

/// The daily quote, collapsed by default to a small pink callout with just
/// the quote icon; tapping it reveals the full [_QuoteTile].
class _QuoteCallout extends StatefulWidget {
  final JournalEntryModel entry;
  final VoidCallback onCite;

  const _QuoteCallout({super.key, required this.entry, required this.onCite});

  @override
  State<_QuoteCallout> createState() => _QuoteCalloutState();
}

class _QuoteCalloutState extends State<_QuoteCallout> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final accent = AppColorPalette.error;
    return AnimatedSize(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topLeft,
      child: _expanded
          ? _QuoteTile(
              entry: widget.entry,
              onCite: widget.onCite,
              onCollapse: () => setState(() => _expanded = false),
            )
          : Align(
              alignment: Alignment.centerLeft,
              child: Tooltip(
                message: 'Today\'s quote',
                child: Material(
                  color: const Color(0xFFFFE4EC),
                  borderRadius: BorderRadius.circular(AppUiSizes.radiusMd),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppUiSizes.radiusMd),
                    onTap: () => setState(() => _expanded = true),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppUiSizes.md,
                        vertical: 6,
                      ),
                      child: Icon(
                        Icons.format_quote_rounded,
                        size: 20,
                        color: accent.withValues(alpha: 0.85),
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

class _QuoteTile extends StatelessWidget {
  final JournalEntryModel entry;
  final VoidCallback onCite;
  final VoidCallback? onCollapse;

  const _QuoteTile({
    required this.entry,
    required this.onCite,
    this.onCollapse,
  });

  Future<void> _randomize(BuildContext context) async {
    final day = entry.createdAt;
    await JournalService.randomizeDailyQuote(day: day);
  }

  Future<void> _openDetails(BuildContext context) async {
    final scheme = Theme.of(context).colorScheme;
    var current = entry;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final author =
                (current.metadata['author'] as String?)?.trim().isNotEmpty ==
                    true
                ? current.metadata['author'] as String
                : 'Quote';
            final about =
                (current.metadata['aboutAuthor'] as String?)?.trim() ?? '';
            final imageIndex = current.metadata['imageIndex'] as int?;
            final imageAsset = _imageAssetOf(current);

            return AlertDialog(
              contentPadding: const EdgeInsets.all(16),
              content: SizedBox(
                width: 340,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        author,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 12),
                      Center(
                        child: imageAsset != null
                            ? Tooltip(
                                message: 'Open the page',
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(
                                    AppUiSizes.radiusSm,
                                  ),
                                  onTap: () => _openPageCard(context, current),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(
                                      AppUiSizes.radiusSm,
                                    ),
                                    child: Image.asset(
                                      imageAsset,
                                      width: 120,
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, __, ___) => Icon(
                                        Icons.menu_book_outlined,
                                        size: 64,
                                        color: scheme.primary,
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            : imageIndex != null && imageIndex > 0
                            ? MotivationIconWidget(
                                imageIndex: imageIndex,
                                size: 96,
                              )
                            : Icon(
                                Icons.format_quote,
                                size: 64,
                                color: scheme.primary,
                              ),
                      ),
                      if (about.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(
                          about,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ],
                      const SizedBox(height: 12),
                      Text(
                        current.text ?? '',
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed: () async {
                              final next =
                                  await JournalService.randomizeDailyQuote(
                                    day: current.createdAt,
                                  );
                              if (next == null) return;
                              setDialogState(() => current = next);
                            },
                            icon: const Icon(Icons.casino_outlined),
                            label: const Text('Random'),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: () => Navigator.of(dialogContext).pop(),
                            child: const Text('Close'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  /// Book page quotes: the page as a card, image first, tap for the full text.
  static Future<void> _openPageCard(
    BuildContext context,
    JournalEntryModel entry,
  ) {
    final imageAsset = _imageAssetOf(entry);
    if (imageAsset == null) return Future.value();
    final fullText = (entry.metadata['fullText'] as String?)?.trim() ?? '';
    final author = (entry.metadata['author'] as String?)?.trim() ?? '';
    return showImageCardDialog(
      context: context,
      imageAsset: imageAsset,
      title: author.isEmpty ? 'Quote' : author,
      subtitle: (entry.metadata['aboutAuthor'] as String?)?.trim(),
      description: fullText.isEmpty ? (entry.text ?? '') : fullText,
    );
  }

  /// Bundled miniature for book page quotes (`metadata.imageAsset`).
  static String? _imageAssetOf(JournalEntryModel entry) {
    final value = (entry.metadata['imageAsset'] as String?)?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = AppColorPalette.error;
    final imageAsset = _imageAssetOf(entry);
    return Material(
      color: const Color(0xFFFFE4EC),
      borderRadius: BorderRadius.circular(AppUiSizes.radiusMd),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppUiSizes.radiusMd),
        onTap: () => _openDetails(context),
        child: Padding(
          padding: const EdgeInsets.all(AppUiSizes.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Tooltip(
                message: 'Save quote to journal',
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppUiSizes.radiusSm),
                  onTap: onCite,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.format_quote_rounded,
                      color: accent.withValues(alpha: 0.85),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppUiSizes.sm),
              if (imageAsset != null) ...[
                InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: () => _openPageCard(context, entry),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Image.asset(
                      imageAsset,
                      width: 44,
                      height: 65,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  ),
                ),
                const SizedBox(width: AppUiSizes.sm),
              ],
              Expanded(
                child: Text(
                  entry.text ?? '',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontStyle: FontStyle.italic,
                    height: 1.35,
                  ),
                ),
              ),
              const SizedBox(width: AppUiSizes.sm),
              InkWell(
                borderRadius: BorderRadius.circular(AppUiSizes.radiusSm),
                onTap: () => _randomize(context),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(Icons.casino_outlined, size: 18, color: accent),
                ),
              ),
              if (onCollapse != null)
                InkWell(
                  borderRadius: BorderRadius.circular(AppUiSizes.radiusSm),
                  onTap: onCollapse,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(Icons.expand_less, size: 18, color: accent),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TextTile extends StatelessWidget {
  final JournalEntryModel entry;
  const _TextTile({required this.entry});

  bool get _isRoguePick => entry.metadata['roguePick'] == true;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isCitation = JournalService.isCitation(entry);
    final author = (entry.metadata['author'] as String?)?.trim() ?? '';
    final rogueCard = _isRoguePick
        ? JournalService.resolveRoguePickCard(entry)
        : null;
    final challenge =
        (entry.metadata[JournalService.rogueChallengeMetaKey] as String?)
            ?.trim() ??
        '';

    Widget body;
    if (isCitation) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            entry.text ?? '',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontStyle: FontStyle.italic,
              height: 1.4,
            ),
          ),
          if (author.isNotEmpty) ...[
            const SizedBox(height: AppUiSizes.sm),
            Text(
              '--- $author',
              style: theme.textTheme.labelMedium?.copyWith(
                color: AppColorPalette.grey700,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.2,
              ),
            ),
          ],
        ],
      );
    } else if (entry.metadata[JournalService.cardAcquisitionMetaKey] == true) {
      final earned = JournalService.resolveEarnedCards(entry);
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (earned.isNotEmpty) ...[
            Flexible(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (var i = 0; i < earned.length; i++) ...[
                      if (i > 0) const SizedBox(width: 4),
                      CollectibleCardMini(
                        card: earned[i],
                        onTap: () => _openJournalCard(context, earned[i]),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(width: AppUiSizes.sm),
          ],
          Expanded(
            child: Text(
              entry.text ?? '',
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.35),
            ),
          ),
        ],
      );
    } else if (_isRoguePick) {
      final challengeLabel = challenge.isNotEmpty
          ? challenge
          : (entry.text ?? '');
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (rogueCard != null) ...[
            CollectibleCardMini(
              card: rogueCard,
              onTap: () => _openJournalCard(context, rogueCard),
            ),
            const SizedBox(width: AppUiSizes.sm),
          ],
          Expanded(
            child: Text(
              challengeLabel,
              style: theme.textTheme.bodyMedium?.copyWith(
                height: 1.35,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      );
    } else if (JournalService.isTask(entry)) {
      return _TaskTile(entry: entry);
    } else {
      body = Text(
        entry.text ?? '',
        style: theme.textTheme.bodyMedium?.copyWith(height: 1.35),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppUiSizes.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.55,
        ),
        borderRadius: BorderRadius.circular(AppUiSizes.radiusMd),
      ),
      child: body,
    );
  }
}

/// A journal task: tap the box (or the row) to tick it off / reopen it.
/// Open tasks from earlier days are also listed on today until done.
class _TaskTile extends StatelessWidget {
  final JournalEntryModel entry;
  final bool showDate;
  const _TaskTile({required this.entry, this.showDate = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final done = JournalService.isTaskDone(entry);
    final accent = theme.primaryColor;
    final created = entry.createdAt;
    return Material(
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(AppUiSizes.radiusMd),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppUiSizes.radiusMd),
        onTap: () => JournalService.setTaskDone(entry, !done),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppUiSizes.sm,
            vertical: AppUiSizes.sm,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                done
                    ? Icons.check_box_rounded
                    : Icons.check_box_outline_blank_rounded,
                size: 22,
                color: done ? accent : AppColorPalette.grey700,
              ),
              const SizedBox(width: AppUiSizes.sm),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.text ?? '',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          height: 1.35,
                          decoration: done ? TextDecoration.lineThrough : null,
                          color: done ? AppColorPalette.grey700 : null,
                        ),
                      ),
                      if (showDate)
                        Text(
                          'since ${created.month}/${created.day}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: AppColorPalette.grey700,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ImageTile extends StatelessWidget {
  final String path;
  const _ImageTile({required this.path});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget image;
    if (path.isEmpty) {
      image = const SizedBox.shrink();
    } else if (kIsWeb) {
      image = Image.network(
        path,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) {
          return Center(
            child: Icon(
              Icons.broken_image_outlined,
              color: AppColorPalette.grey700,
            ),
          );
        },
      );
    } else {
      image = Image.file(
        File(path),
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) {
          return Center(
            child: Icon(
              Icons.broken_image_outlined,
              color: AppColorPalette.grey700,
            ),
          );
        },
      );
    }

    return Align(
      alignment: Alignment.centerRight,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppUiSizes.radiusMd),
        child: Container(
          width: 120,
          height: 120,
          color: theme.colorScheme.surfaceContainerHighest,
          child: image,
        ),
      ),
    );
  }
}

class _AudioTile extends StatefulWidget {
  final String path;
  final int? durationMs;

  const _AudioTile({required this.path, this.durationMs});

  @override
  State<_AudioTile> createState() => _AudioTileState();
}

class _AudioTileState extends State<_AudioTile> {
  late final ap.AudioPlayer _player;
  StreamSubscription<ap.PlayerState>? _stateSub;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration>? _durSub;
  bool _playing = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  @override
  void initState() {
    super.initState();
    _player = ap.AudioPlayer()..setReleaseMode(ap.ReleaseMode.stop);
    if (widget.durationMs != null && widget.durationMs! > 0) {
      _duration = Duration(milliseconds: widget.durationMs!);
    }
    _stateSub = _player.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() => _playing = state == ap.PlayerState.playing);
    });
    _posSub = _player.onPositionChanged.listen((pos) {
      if (!mounted) return;
      setState(() => _position = pos);
    });
    _durSub = _player.onDurationChanged.listen((dur) {
      if (!mounted) return;
      setState(() => _duration = dur);
    });
    if (widget.path.isNotEmpty) {
      final source = kIsWeb
          ? ap.UrlSource(widget.path)
          : ap.DeviceFileSource(widget.path);
      unawaited(_player.setSource(source));
    }
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    unawaited(_player.dispose());
    super.dispose();
  }

  Future<void> _toggle() async {
    if (widget.path.isEmpty) return;
    final state = _player.state;
    if (state == ap.PlayerState.playing) {
      await _player.pause();
      return;
    }
    if (state == ap.PlayerState.paused) {
      await _player.resume();
      return;
    }
    final source = kIsWeb
        ? ap.UrlSource(widget.path)
        : ap.DeviceFileSource(widget.path);
    if (state == ap.PlayerState.completed) {
      await _player.seek(Duration.zero);
    }
    await _player.play(source);
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(1, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final totalMs = max(_duration.inMilliseconds, 1);
    final progress = (_position.inMilliseconds / totalMs).clamp(0.0, 1.0);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppUiSizes.md,
        vertical: AppUiSizes.sm + 2,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.45,
        ),
        borderRadius: BorderRadius.circular(AppUiSizes.radiusMd),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: _toggle,
            icon: Icon(
              _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              color: theme.primaryColor,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 6,
                    backgroundColor: theme.dividerColor.withValues(alpha: 0.35),
                    color: theme.primaryColor,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_fmt(_position)} / ${_fmt(_duration)}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: AppColorPalette.grey700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens a journal line's card preview in the shared detail modal. Read-only
/// (no acquiring from the journal) and revealed like the mini it came from.
void _openJournalCard(BuildContext context, CatalogCard card) {
  final progress = Hive.isBoxOpen('userProgress')
      ? Hive.box<UserProgressModel>('userProgress').get('progress')
      : null;
  unawaited(
    showCollectibleCardDetail(
      context: context,
      card: card,
      userProgress: progress ?? UserProgressModel(),
      allowAcquire: false,
      forceRevealContents: true,
    ),
  );
}
