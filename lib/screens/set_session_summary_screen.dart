// lib/screens/set_session_summary_screen.dart
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:solo_level_system/constants/color_palette.dart';
import 'package:solo_level_system/constants/heatmap_layout.dart';
import 'package:solo_level_system/models/exercise_model.dart';
import 'package:solo_level_system/models/journal_entry_model.dart';
import 'package:solo_level_system/models/workout_session_model.dart';
import 'package:solo_level_system/models/workout_set_category_model.dart';
import 'package:solo_level_system/models/workout_set_model.dart';
import 'package:solo_level_system/screens/active_workout_session_screen.dart';
import 'package:solo_level_system/screens/workout_summary_screen.dart';
import 'package:solo_level_system/utils/active_workout_persistence.dart';
import 'package:solo_level_system/utils/journal_service.dart';
import 'package:solo_level_system/utils/set_week_activity.dart';
import 'package:solo_level_system/utils/workout_service.dart';
import 'package:solo_level_system/widgets/common/index.dart';
import 'package:solo_level_system/widgets/workout/set_week_heatmap.dart';
import 'package:solo_level_system/widgets/workout_icon_widget.dart';
import 'package:solo_level_system/utils/ui_hints.dart';
import 'package:solo_level_system/widgets/common/gesture_hint.dart';

class SetSessionSummaryScreen extends StatefulWidget {
  final WorkoutSetCategoryModel setCategory;
  final String setLabel;
  final List<ExerciseModel> exercises;
  final int initialExerciseIndex;

  const SetSessionSummaryScreen({
    super.key,
    required this.setCategory,
    required this.setLabel,
    required this.exercises,
    this.initialExerciseIndex = 0,
  });

  @override
  State<SetSessionSummaryScreen> createState() =>
      _SetSessionSummaryScreenState();
}

class _SetSessionSummaryScreenState extends State<SetSessionSummaryScreen> {
  late List<ExerciseModel> _exercises;
  List<SetWeekActivity> _weeks = const [];

  @override
  void initState() {
    super.initState();
    _exercises = List<ExerciseModel>.from(widget.exercises);
    _loadWeekActivity();
  }

  Future<void> _loadWeekActivity() async {
    await JournalService.ensureBox();
    if (!Hive.isBoxOpen('workoutSessions')) {
      await Hive.openBox<WorkoutSessionModel>('workoutSessions');
    }
    if (!mounted) return;

    final weeks = SetWeekActivityBuilder.build(
      now: DateTime.now(),
      weekCount: HeatmapLayout.weekStripMaxCount,
      setId: widget.setCategory.id,
      setName: widget.setCategory.name,
      sessions: Hive.box<WorkoutSessionModel>('workoutSessions').values,
      journalEntries: Hive.box<JournalEntryModel>(
        JournalService.boxName,
      ).values,
    );
    if (!mounted) return;
    setState(() => _weeks = weeks);
  }

  int get _totalSets => _exercises.fold<int>(
    0,
    (sum, exercise) => sum + _planForExercise(exercise).setCount,
  );

  @override
  Widget build(BuildContext context) {
    final totalSets = _totalSets;
    final estMinLow = (totalSets * 2.5).round().clamp(5, 999);
    final estMinHigh = (totalSets * 4.0).round().clamp(estMinLow + 5, 999);
    final setColor = AppColorPalette.colorForSetPosition(
      widget.setCategory.position,
    );

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).primaryColor,
        foregroundColor: AppColorPalette.white,
      ),
      body: Column(
        children: [
          Expanded(
            child: ReorderableListView.builder(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
              buildDefaultDragHandles: false,
              header: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'SET ${widget.setLabel}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.2,
                      color: Theme.of(context).primaryColor,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    widget.setCategory.name,
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${_exercises.length} exercise${_exercises.length == 1 ? '' : 's'} · ~$totalSets sets',
                    style: const TextStyle(fontSize: 15),
                  ),
                  Text(
                    'Est. $estMinLow–$estMinHigh min',
                    style: const TextStyle(fontSize: 14),
                  ),
                  const SizedBox(height: 20),
                  SetWeekHeatmap(
                    weeks: _weeks,
                    color: setColor,
                    onPhotoTap: (photo) =>
                        showJournalPhotoPreview(context: context, photo: photo),
                  ),
                  const SizedBox(height: 28),
                  Text(
                    "Today's plan",
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppColorPalette.grey800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  GestureHint(
                    textAlign: TextAlign.start,
                    separator: ' · ',
                    parts: const [
                      HintPart(UiHints.setPlanSwipeRemove, 'Swipe to remove'),
                      HintPart(UiHints.setPlanDragReorder, 'drag to reorder'),
                    ],
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColorPalette.grey800.withValues(alpha: 0.65),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_exercises.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        'Add an exercise to this set before starting.',
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColorPalette.grey800.withValues(alpha: 0.7),
                        ),
                      ),
                    ),
                ],
              ),
              itemCount: _exercises.length,
              onReorderItem: _onReorder,
              itemBuilder: (context, index) {
                final exercise = _exercises[index];
                final row = _planForExercise(exercise);
                return Dismissible(
                  key: ValueKey(exercise.id),
                  direction: DismissDirection.endToStart,
                  background: const _SwipeRemoveBackground(),
                  confirmDismiss: (_) => _confirmRemove(exercise),
                  onDismissed: (_) {
                    UiHints.markSeen(UiHints.setPlanSwipeRemove);
                    _removeExercise(exercise);
                  },
                  child: _PlanExerciseTile(
                    index: index + 1,
                    exercise: exercise,
                    volumeLabel: row.volumeLabel,
                    muscleLabel: row.muscleLabel,
                    dragHandle: ReorderableDragStartListener(
                      index: index,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: Tooltip(
                          message: 'Reorder',
                          child: Icon(
                            Icons.drag_handle,
                            color: AppColorPalette.grey800,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PrimaryActionButton(
                    text: 'Begin Workout',
                    icon: Icons.play_arrow,
                    onPressed: _exercises.isEmpty ? null : _beginWorkout,
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<bool> _confirmRemove(ExerciseModel exercise) async {
    if (_exercises.length <= 1) {
      showAppSnack(context, text: 'Keep at least one exercise');
      return false;
    }
    return true;
  }

  void _onReorder(int oldIndex, int newIndex) {
    if (oldIndex == newIndex) return;
    UiHints.markSeen(UiHints.setPlanDragReorder);
    setState(() {
      final item = _exercises.removeAt(oldIndex);
      _exercises.insert(newIndex, item);
    });
    _persistPlan();
  }

  void _removeExercise(ExerciseModel exercise) {
    final index = _exercises.indexWhere((e) => e.id == exercise.id);
    if (index < 0) return;
    setState(() => _exercises.removeAt(index));
    _persistPlan();
    showAppSnack(context, text: 'Removed ${exercise.name}');
  }

  Future<void> _persistPlan() async {
    widget.setCategory.exerciseIds = _exercises
        .map((e) => e.id)
        .toList(growable: true);
    widget.setCategory.modifiedAt = DateTime.now();
    try {
      if (widget.setCategory.isInBox) {
        await widget.setCategory.save();
      }
    } catch (_) {
      // Category may already be closed; keep the in-memory plan.
    }
  }

  Future<void> _beginWorkout() async {
    if (_exercises.isEmpty) return;
    await _persistPlan();
    await ActiveWorkoutPersistence.clearActive();
    if (!mounted) return;

    final session = WorkoutSessionModel(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      routineId: widget.setCategory.id,
      routineName: widget.setCategory.name,
      startTime: DateTime.now(),
      durationMinutes: 0,
      completedExerciseIds: [],
      exerciseCompletedSets: {},
      isCompleted: false,
      status: 'active',
      totalSetsCompleted: 0,
      totalRepsCompleted: 0,
      additionalData: {
        'setCategoryId': widget.setCategory.id,
        'setLabel': widget.setLabel,
      },
    );

    final result = await Navigator.push<Object?>(
      context,
      MaterialPageRoute(
        builder: (context) => ActiveWorkoutSessionScreen(
          session: session,
          exercises: List<ExerciseModel>.from(_exercises),
          sequentialMode: true,
          initialExerciseIndex: widget.initialExerciseIndex.clamp(
            0,
            _exercises.length - 1,
          ),
        ),
      ),
    );

    if (!mounted) return;

    if (result is Map<String, dynamic> && result['paused'] == true) {
      Navigator.pop(context, {
        'paused': true,
        'session': session,
        'exercises': List<ExerciseModel>.from(_exercises),
        'exerciseIndex': result['exerciseIndex'] as int? ?? 0,
        'setCategoryId': widget.setCategory.id,
      });
      return;
    }

    if (result is Map<String, dynamic> && result['session'] != null) {
      try {
        widget.setCategory.lastPerformanceDate = DateTime.now();
        widget.setCategory.modifiedAt = DateTime.now();
        await widget.setCategory.save();
      } catch (_) {
        // Category may already be closed; ignore
      }

      if (!mounted) return;

      await Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (context) => WorkoutSummaryScreen(
            session: result['session'] as WorkoutSessionModel,
            exercises: result['exercises'] as List<ExerciseModel>,
            totalSetsCompleted: result['totalSetsCompleted'] as int,
            totalSets: result['totalSets'] as int,
          ),
        ),
      );
      return;
    }

    Navigator.pop(context);
  }

  static _ExercisePlanRow _planForExercise(ExerciseModel exercise) {
    final sets = _plannedSets(exercise);
    final unit = exercise.measurementUnit;
    final setCount = sets.length;

    String? valuePart;
    final values = sets
        .map((s) => s.value)
        .whereType<double>()
        .where((v) => v > 0)
        .toList();

    if (values.isNotEmpty) {
      final avg = values.reduce((a, b) => a + b) / values.length;
      switch (unit) {
        case 'seconds':
          final minutes = (avg / 60).floor();
          final seconds = (avg % 60).round();
          valuePart = minutes > 0 ? '${minutes}m ${seconds}s' : '${seconds}s';
          break;
        case 'none':
          valuePart = null;
          break;
        case 'lbs':
          valuePart = '${avg.toStringAsFixed(0)} lbs';
          break;
        case 'kg':
        default:
          valuePart = '${avg.toStringAsFixed(0)} kg';
          break;
      }
    }

    final volumeLabel = valuePart == null
        ? '$setCount sets'
        : '$setCount sets · $valuePart';

    final muscleLabel = exercise.muscleGroup.replaceAll('_', ' ');

    return _ExercisePlanRow(
      exercise: exercise,
      setCount: setCount,
      volumeLabel: volumeLabel,
      muscleLabel: muscleLabel,
    );
  }

  static List<WorkoutSetModel> _plannedSets(ExerciseModel exercise) {
    if (!Hive.isBoxOpen('exercises')) {
      return WorkoutService.createSetsFromLastWorkout(
        exercise: exercise,
        exerciseId: exercise.id,
      );
    }
    final box = Hive.box<ExerciseModel>('exercises');
    final refreshed = box.get(exercise.id) ?? exercise;
    return WorkoutService.createSetsFromLastWorkout(
      exercise: refreshed,
      exerciseId: exercise.id,
    );
  }
}

class _ExercisePlanRow {
  final ExerciseModel exercise;
  final int setCount;
  final String volumeLabel;
  final String muscleLabel;

  const _ExercisePlanRow({
    required this.exercise,
    required this.setCount,
    required this.volumeLabel,
    required this.muscleLabel,
  });
}

class _SwipeRemoveBackground extends StatelessWidget {
  const _SwipeRemoveBackground();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: AppColorPalette.color1.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(12),
      ),
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: const Icon(Icons.delete_outline, color: Colors.white),
    );
  }
}

class _PlanExerciseTile extends StatelessWidget {
  final int index;
  final ExerciseModel exercise;
  final String volumeLabel;
  final String muscleLabel;
  final Widget dragHandle;

  const _PlanExerciseTile({
    required this.index,
    required this.exercise,
    required this.volumeLabel,
    required this.muscleLabel,
    required this.dragHandle,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: isDark
          ? AppColorPalette.backgroundDarkSurface.withValues(alpha: 0.6)
          : AppColorPalette.white.withValues(alpha: 0.8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
        child: Row(
          children: [
            Text(
              '$index.',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(width: 10),
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppColorPalette.grey100,
                borderRadius: BorderRadius.circular(8),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: WorkoutIconWidget(
                  imageUrl: exercise.imageUrl,
                  size: 44,
                  backgroundColor: AppColorPalette.grey100,
                  placeholder: Icon(
                    Icons.fitness_center,
                    color: Theme.of(context).primaryColor,
                    size: 22,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    exercise.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$volumeLabel · $muscleLabel',
                    style: const TextStyle(fontSize: 13),
                  ),
                ],
              ),
            ),
            dragHandle,
          ],
        ),
      ),
    );
  }
}
