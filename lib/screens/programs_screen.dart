// lib/screens/programs_screen.dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:solo_level_system/models/timed_workout_model.dart';
import 'package:solo_level_system/models/exercise_model.dart';
import 'package:solo_level_system/models/run_session.dart';
import 'package:solo_level_system/models/workout_session_model.dart';
import 'package:solo_level_system/constants/app_ui_sizes.dart';
import 'package:solo_level_system/constants/color_palette.dart';
import 'package:solo_level_system/widgets/workout_icon_widget.dart';
import 'package:solo_level_system/widgets/common/index.dart';
import 'package:solo_level_system/screens/program_running_screen.dart';
import 'package:solo_level_system/screens/manage_programs_screen.dart';
import 'package:solo_level_system/screens/run_session_screen.dart';
import 'package:solo_level_system/utils/run_session_store.dart';
import 'package:solo_level_system/models/card_model.dart';
import 'package:solo_level_system/utils/route_card_service.dart';
import 'package:solo_level_system/utils/run_insights_service.dart';
import 'package:solo_level_system/widgets/run/route_thumbnail.dart';
import 'package:solo_level_system/widgets/run/run_route_map.dart';

class ProgramsScreen extends StatefulWidget {
  const ProgramsScreen({super.key});

  @override
  _ProgramsScreenState createState() => _ProgramsScreenState();
}

class _ProgramsScreenState extends State<ProgramsScreen> {
  late PageController _pageController;
  int _selectedPage = 0;
  Timer? _runTick;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _prepareRunCard();
  }

  Future<void> _prepareRunCard() async {
    await RunSessionStore.instance.ensureOpen();
    if (!Hive.isBoxOpen(RunSessionStore.sessionsHistoryBoxName)) {
      await Hive.openBox<WorkoutSessionModel>(
        RunSessionStore.sessionsHistoryBoxName,
      );
    }
    if (!Hive.isBoxOpen(RouteCardService.boxName)) {
      await Hive.openBox<CardModel>(RouteCardService.boxName);
    }
    // Park lookups that failed offline are retried once per visit.
    unawaited(RunInsightsService.retryPending());
    if (!mounted) return;
    setState(() {});
    _runTick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (!Hive.isBoxOpen(RunSessionStore.sessionsBoxName)) return;
      final session = RunSessionStore.instance.readActiveSync();
      if (session != null && session.isOpen) setState(() {});
    });
  }

  @override
  void dispose() {
    _runTick?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  List<TimedWorkoutModel> _subscribedPrograms(Box<TimedWorkoutModel> box) {
    final programs = box.values.where((p) => p.isSubscribed).toList()
      ..sort((a, b) {
        if (a.isBookmarked && !b.isBookmarked) return -1;
        if (!a.isBookmarked && b.isBookmarked) return 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return programs;
  }

  void _selectPage(int index, int pageCount) {
    if (index < 0 || index >= pageCount) return;
    setState(() => _selectedPage = index);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ValueListenableBuilder(
        valueListenable: Hive.box<TimedWorkoutModel>(
          'timedWorkouts',
        ).listenable(),
        builder: (context, Box<TimedWorkoutModel> box, _) {
          final subscribed = _subscribedPrograms(box);
          // Chip 1 is always Run. Subscribed programs follow, so 7 Minutes is 2
          // when it is the first subscribed program.
          final pageCount = subscribed.length + 1;
          final safeIndex = _selectedPage.clamp(0, pageCount - 1);
          if (safeIndex != _selectedPage) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              setState(() => _selectedPage = safeIndex);
            });
          }

          return Column(
            children: [
              _buildSubscriptionChips(pageCount, safeIndex),
              Expanded(
                child: PageView.builder(
                  controller: _pageController,
                  onPageChanged: (index) {
                    setState(() => _selectedPage = index);
                  },
                  itemCount: pageCount,
                  itemBuilder: (context, index) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: index == 0
                          ? _buildRunCard()
                          : _buildProgramCard(subscribed[index - 1]),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
      floatingActionButtonAnimator: FloatingActionButtonAnimator.noAnimation,
      floatingActionButton: CustomFloatingActionButton(
        heroTag: 'programs_manage',
        label: 'Manage',
        icon: Icons.tune,
        onPressed: _openManage,
      ),
    );
  }

  Future<void> _openManage() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ManageProgramsScreen()),
    );
    if (mounted) setState(() {});
  }

  /// Mini cards styled like Sets filters (1, 2, 3…).
  Widget _buildSubscriptionChips(int pageCount, int selectedIndex) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: isDark
            ? AppColorPalette.backgroundDarkSurface.withValues(alpha: 0.5)
            : AppColorPalette.backgroundSurface.withValues(alpha: 0.8),
        border: Border(bottom: BorderSide(color: AppColorPalette.grey300)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var i = 0; i < pageCount; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              _ProgramIndexChip(
                label: '${i + 1}',
                isSelected: i == selectedIndex,
                onTap: () => _selectPage(i, pageCount),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildRunCard() {
    if (!Hive.isBoxOpen(RouteCardService.boxName)) return _buildRunCardBody();
    return ValueListenableBuilder(
      valueListenable: Hive.box<CardModel>(
        RouteCardService.boxName,
      ).listenable(),
      builder: (context, _, _) => _buildRunCardBody(),
    );
  }

  Widget _buildRunCardBody() {
    final routes = RouteCardService.routeCardsSync();
    final performed = _completedRunCount();
    final session = Hive.isBoxOpen(RunSessionStore.sessionsBoxName)
        ? RunSessionStore.instance.readActiveSync()
        : null;
    final open = session != null && session.isOpen;
    final durationLabel = open
        ? RunSession.formatClock(session.elapsedAt(DateTime.now()))
        : 'Open';
    final durationPrefix = session?.status == 'paused' ? 'Paused' : 'Duration';

    return GestureDetector(
      onTap: _openRun,
      behavior: HitTestBehavior.opaque,
      child: Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: AppColorPalette.grey300),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ...List.generate(5, (index) {
                    final isCompleted = index < performed;
                    return Container(
                      width: 16,
                      height: 6,
                      margin: const EdgeInsets.only(right: 4),
                      decoration: BoxDecoration(
                        color: isCompleted
                            ? AppColorPalette.color2
                            : AppColorPalette.grey300,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    );
                  }),
                  const Spacer(),
                  const SizedBox(width: 28, height: 28),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Run',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    Icon(Icons.timer, size: 12, color: AppColorPalette.color2),
                    const SizedBox(width: 4),
                    Text(
                      '$durationPrefix: $durationLabel',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColorPalette.color2,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Icon(Icons.repeat, size: 12, color: AppColorPalette.color2),
                    const SizedBox(width: 4),
                    Text(
                      'Performed: $performed',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColorPalette.color2,
                      ),
                    ),
                    if (routes.isNotEmpty) ...[
                      const SizedBox(width: 12),
                      Icon(
                        Icons.route,
                        size: 12,
                        color: AppColorPalette.color2,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Routes: ${routes.length}',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColorPalette.color2,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _buildExerciseImageGrid(
                const [],
                leadingIcon: Icons.directions_run,
                cellBuilder: (index) {
                  // Cell 0 is the run icon; saved park routes follow.
                  final routeIndex = index - 1;
                  if (routeIndex < 0 || routeIndex >= routes.length) {
                    return null;
                  }
                  return _RouteTile(
                    card: routes[routeIndex],
                    onTap: () => _openRun(target: routes[routeIndex]),
                    onLongPress: () => _showRouteCard(routes[routeIndex]),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  int _completedRunCount() {
    if (!Hive.isBoxOpen(RunSessionStore.sessionsHistoryBoxName)) return 0;
    final box = Hive.box<WorkoutSessionModel>(
      RunSessionStore.sessionsHistoryBoxName,
    );
    return box.values
        .where((session) => session.additionalData['kind'] == 'run')
        .length;
  }

  Future<void> _openRun({CardModel? target}) async {
    final open = Hive.isBoxOpen(RunSessionStore.sessionsBoxName)
        ? RunSessionStore.instance.readActiveSync()
        : null;
    // A run already in progress keeps its own route; reopen it instead.
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            RunSessionScreen(targetRoute: open == null ? target : null),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _showRouteCard(CardModel card) async {
    final best = RouteCardService.bestSecondsOf(card);
    final pace = card.metadata['bestPaceSecPerKm'];
    final remove = await showModalBottomSheet<bool>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                card.title,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${card.metadata['parkName'] ?? ''} · '
                '${RunSession.formatMeters(RouteCardService.distanceOf(card))}',
                style: TextStyle(color: AppColorPalette.textSecondary),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 160,
                child: RouteThumbnail(
                  segments: RouteCardService.segmentsOf(card),
                  color: kRunRouteColor,
                ),
              ),
              const SizedBox(height: 12),
              Text('Runs: ${RouteCardService.runCountOf(card)}'),
              if (best != null)
                Text(
                  'Best: ${RunSession.formatClock(Duration(seconds: best))}'
                  '${pace is num ? ' (${RunSession.formatPace(pace.toDouble())})' : ''}',
                ),
              const SizedBox(height: 16),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: () => Navigator.pop(context, true),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Remove route'),
                  ),
                  const Spacer(),
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(context, false);
                      _openRun(target: card);
                    },
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Run it'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (remove == true) await card.delete();
  }

  Widget _buildProgramCard(TimedWorkoutModel program) {
    return ValueListenableBuilder(
      valueListenable: Hive.box<ExerciseModel>('exercises').listenable(),
      builder: (context, Box<ExerciseModel> exercisesBox, _) {
        final exerciseImages = _getExerciseImages(program, exercisesBox);

        return GestureDetector(
          onTap: () => _startProgram(program),
          behavior: HitTestBehavior.opaque,
          child: Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: AppColorPalette.grey300),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ...List.generate(5, (index) {
                        final isCompleted = index < program.timesPerformed;
                        return Container(
                          width: 16,
                          height: 6,
                          margin: const EdgeInsets.only(right: 4),
                          decoration: BoxDecoration(
                            color: isCompleted
                                ? AppColorPalette.color2
                                : AppColorPalette.grey300,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        );
                      }),
                      const Spacer(),
                      GestureDetector(
                        onTap: () => program.toggleBookmark(),
                        behavior: HitTestBehavior.opaque,
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            program.isBookmarked
                                ? Icons.bookmark
                                : Icons.bookmark_border,
                            color: program.isBookmarked
                                ? AppColorPalette.color2
                                : AppColorPalette.grey400,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    program.name,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        Icon(
                          Icons.timer,
                          size: 12,
                          color: AppColorPalette.color2,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Duration: ${program.formattedDuration}',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColorPalette.color2,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Icon(
                          Icons.repeat,
                          size: 12,
                          color: AppColorPalette.color2,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Performed: ${program.timesPerformed}',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColorPalette.color2,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildExerciseImageGrid(exerciseImages),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _startProgram(TimedWorkoutModel program) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ProgramRunningScreen(program: program),
      ),
    );
  }

  /// Fixed 4×4 slots — no scrolling; empty cells when fewer than 16 images.
  /// Uses LayoutBuilder to scale images based on available width.
  Widget _buildExerciseImageGrid(
    List<String?> exerciseImages, {
    IconData? leadingIcon,
    Widget? Function(int index)? cellBuilder,
  }) {
    const cols = 4;
    const rows = 4;
    const spacing = 6.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth;
        final cellSize = (availableWidth - (spacing * (cols - 1))) / cols;
        final gridHeight = (cellSize * rows) + (spacing * (rows - 1));

        return SizedBox(
          height: gridHeight,
          child: Column(
            children: [
              for (var row = 0; row < rows; row++) ...[
                if (row > 0) const SizedBox(height: spacing),
                SizedBox(
                  height: cellSize,
                  child: Row(
                    children: [
                      for (var col = 0; col < cols; col++) ...[
                        if (col > 0) const SizedBox(width: spacing),
                        SizedBox(
                          width: cellSize,
                          height: cellSize,
                          child:
                              cellBuilder?.call(row * cols + col) ??
                              _buildGridCell(
                                exerciseImages.length > row * cols + col
                                    ? exerciseImages[row * cols + col]
                                    : null,
                                icon: row == 0 && col == 0 ? leadingIcon : null,
                              ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildGridCell(String? imageUrl, {IconData? icon}) {
    final filled = imageUrl != null || icon != null;
    return Container(
      decoration: BoxDecoration(
        color: AppColorPalette.white,
        borderRadius: BorderRadius.circular(8),
        border: filled ? null : Border.all(color: AppColorPalette.grey200),
      ),
      child: icon != null
          ? Icon(icon, color: AppColorPalette.color2, size: 28)
          : imageUrl == null
          ? const SizedBox.expand()
          : ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: WorkoutIconWidget(
                imageUrl: imageUrl,
                size: double.infinity,
                backgroundColor: AppColorPalette.white,
                placeholder: Icon(
                  Icons.fitness_center,
                  color: AppColorPalette.textSecondary,
                  size: 24,
                ),
              ),
            ),
    );
  }

  List<String?> _getExerciseImages(
    TimedWorkoutModel program,
    Box<ExerciseModel> exercisesBox,
  ) {
    final images = <String?>[];
    for (final item in program.workoutOrder) {
      if (images.length >= 16) break;
      ExerciseModel? exercise = exercisesBox.get(item.workoutId);
      exercise ??= exercisesBox.values.cast<ExerciseModel?>().firstWhere(
        (ex) => ex?.id == item.workoutId,
        orElse: () => null,
      );
      if (exercise == null) continue;
      if (exercise.name.toLowerCase() == 'break' ||
          exercise.name.toLowerCase() == 'rest') {
        continue;
      }
      if (exercise.imageUrl != null && exercise.imageUrl!.isNotEmpty) {
        images.add(exercise.imageUrl);
      }
    }
    return images;
  }
}

/// A saved park route in the Run card's square grid. Drawn locally from the
/// stored polyline: no map tiles, no API calls.
class _RouteTile extends StatelessWidget {
  final CardModel card;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _RouteTile({
    required this.card,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final runs = RouteCardService.runCountOf(card);
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Tooltip(
        message: card.title,
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFFE8F0E3),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              RouteThumbnail(
                segments: RouteCardService.segmentsOf(card),
                color: kRunRouteColor,
                strokeWidth: 2,
                padding: const EdgeInsets.fromLTRB(6, 6, 6, 16),
                showEnds: false,
              ),
              Positioned(
                left: 4,
                right: 4,
                bottom: 2,
                child: Text(
                  RunSession.formatMeters(RouteCardService.distanceOf(card)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (runs > 1)
                Positioned(
                  right: 3,
                  top: 3,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: kRunRouteColor,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '×$runs',
                      style: const TextStyle(
                        fontSize: 8,
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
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

class _ProgramIndexChip extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _ProgramIndexChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selectedColor = AppColorPalette.grey800;
    final unselectedTextColor = isDark
        ? AppColorPalette.grey300
        : AppColorPalette.grey800;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 36 * 0.8,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? selectedColor : Colors.transparent,
          borderRadius: BorderRadius.circular(AppUiSizes.buttonRadius),
          border: Border.all(
            color: isSelected ? selectedColor : AppColorPalette.grey400,
            width: 2,
          ),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              color: isSelected ? AppColorPalette.white : unselectedTextColor,
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
          ),
        ),
      ),
    );
  }
}
