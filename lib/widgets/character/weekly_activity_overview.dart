import 'package:flutter/material.dart';
import 'package:solo_level_system/config/app_environment.dart';
import 'package:solo_level_system/constants/app_ui_sizes.dart';
import 'package:solo_level_system/constants/color_palette.dart';
import 'package:solo_level_system/constants/heatmap_layout.dart';
import 'package:solo_level_system/models/pomodoro_model.dart';
import 'package:solo_level_system/models/workout_session_model.dart';

class WeeklyActivityOverview extends StatelessWidget {
  const WeeklyActivityOverview({
    super.key,
    required this.pomodoros,
    required this.workouts,
  });

  final List<PomodoroModel> pomodoros;
  final List<WorkoutSessionModel> workouts;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // Rolling 7 days ending today (oldest on the left, today on the right).
    final days = List.generate(
      7,
      (index) => today.subtract(Duration(days: 6 - index)),
    );

    final samples = AppEnvironment.is_test
        ? _testHeatmapSamplesForPastDays(today, dayCount: 25)
        : const <DateTime, ({int focus, int workout})>{};

    final focusMinutes = <int>[];
    final workoutMinutes = <int>[];
    for (final day in days) {
      var focus = pomodoros
          .where((p) => _isSameDay(p.startTime, day))
          .fold<int>(0, (sum, p) => sum + p.minutesSpent);
      var workout = workouts
          .where((w) => w.isCompleted && _isSameDay(w.startTime, day))
          .fold<int>(0, (sum, w) => sum + w.durationMinutes);

      final sample = samples[day];
      if (sample != null) {
        if (focus == 0) focus = sample.focus;
        if (workout == 0) workout = sample.workout;
      }
      focusMinutes.add(focus);
      workoutMinutes.add(workout);
    }

    // workout = red/color1, focus = blue/color2 (matches mockup)
    final workoutColor = AppColorPalette.color1;
    final focusColor = AppColorPalette.color2;
    const dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

    return LayoutBuilder(
      builder: (context, constraints) {
        final layout = HeatmapLayout.forWidth(constraints.maxWidth);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                width: layout.totalWidth,
                child: Column(
                  children: [
                    _buildHeatmapRow(
                      context,
                      color: workoutColor,
                      values: workoutMinutes,
                      cellSize: layout.cellSize,
                      gap: layout.gap,
                    ),
                    SizedBox(height: layout.gap),
                    _buildHeatmapRow(
                      context,
                      color: focusColor,
                      values: focusMinutes,
                      cellSize: layout.cellSize,
                      gap: layout.gap,
                    ),
                    const SizedBox(height: AppUiSizes.sm),
                    Row(
                      children: [
                        for (var index = 0; index < days.length; index++) ...[
                          if (index > 0) SizedBox(width: layout.gap),
                          SizedBox(
                            width: layout.cellSize,
                            child: Column(
                              children: [
                                Text(
                                  dayNames[days[index].weekday - 1],
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.labelMedium
                                      ?.copyWith(
                                        fontSize: AppColorPalette.fontSizeSmall,
                                        fontWeight: index == days.length - 1
                                            ? FontWeight.w700
                                            : null,
                                      ),
                                ),
                                Text(
                                  '${days[index].month}/${days[index].day}',
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(
                                        fontSize:
                                            AppColorPalette.fontSizeXSmall,
                                        color: AppColorPalette.textSecondary,
                                        fontWeight: index == days.length - 1
                                            ? FontWeight.w600
                                            : null,
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppUiSizes.md),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildMinutesLegendChip('workout', workoutColor),
                const SizedBox(width: AppUiSizes.sm),
                _buildMinutesLegendChip('focus', focusColor),
              ],
            ),
          ],
        );
      },
    );
  }

  /// Deterministic sample focus/workout minutes for [dayCount] days ending
  /// at [today] (inclusive), keyed by date-only [DateTime].
  Map<DateTime, ({int focus, int workout})> _testHeatmapSamplesForPastDays(
    DateTime today, {
    int dayCount = 25,
  }) {
    final map = <DateTime, ({int focus, int workout})>{};
    for (var i = 0; i < dayCount; i++) {
      final day = today.subtract(Duration(days: i));
      // Stable pseudo-random from day ordinal so hot reload stays consistent.
      final seed = day.year * 10000 + day.month * 100 + day.day;
      final focus = (seed * 7) % 5 == 0 ? 0 : 15 + (seed % 4) * 10;
      final workout = (seed * 11) % 6 == 0 ? 0 : 20 + (seed % 5) * 10;
      map[day] = (focus: focus, workout: workout);
    }
    return map;
  }

  Widget _buildHeatmapRow(
    BuildContext context, {
    required Color color,
    required List<int> values,
    required double cellSize,
    required double gap,
  }) {
    final maxMinutes = values.fold<int>(0, (m, v) => v > m ? v : m);

    final cells = <Widget>[];
    for (var index = 0; index < values.length; index++) {
      if (index > 0) cells.add(SizedBox(width: gap));
      final minutes = values[index];
      // Relative to the strongest day in this visible row (0 when empty).
      final intensity = maxMinutes <= 0 || minutes <= 0
          ? 0.0
          : (minutes / maxMinutes).clamp(0.0, 1.0);
      cells.add(
        _buildDayMinuteChip(
          context,
          minutes > 0 ? '$minutes' : '',
          color,
          intensity: intensity,
          size: cellSize,
        ),
      );
    }
    return Row(children: cells);
  }

  Widget _buildMinutesLegendChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(AppUiSizes.buttonRadius),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  /// [intensity] is 0–1 vs max minutes in the same row (day comparison).
  /// Empty days render a muted square (GitHub-style contribution cell).
  Widget _buildDayMinuteChip(
    BuildContext context,
    String value,
    Color color, {
    required double intensity,
    required double size,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final isEmpty = value.isEmpty;
    // Floor so low days stay readable; ceiling keeps the hottest day strong.
    final fill = isEmpty
        ? scheme.onSurface.withValues(alpha: 0.08)
        : color.withValues(alpha: 0.22 + (intensity * 0.68));
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: fill,
        // Near-square GitHub cells use a tight radius.
        borderRadius: BorderRadius.circular(3),
      ),
      child: isEmpty
          ? null
          : Text(
              value,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: scheme.onSurface,
                fontSize: size >= 36 ? 11 : 10,
                fontWeight: FontWeight.w700,
              ),
            ),
    );
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}
