import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:solo_level_system/constants/app_ui_sizes.dart';
import 'package:solo_level_system/constants/collectible_card_layout.dart';
import 'package:solo_level_system/constants/heatmap_layout.dart';
import 'package:solo_level_system/models/journal_entry_model.dart';
import 'package:solo_level_system/utils/set_week_activity.dart';
import 'package:solo_level_system/widgets/cards/collectible_card_mini.dart';

/// Horizontal week heatmap: each square is a past week of this set.
/// Journal workout photos sit above or below their week as mini cards.
class SetWeekHeatmap extends StatelessWidget {
  final List<SetWeekActivity> weeks;
  final Color color;
  final ValueChanged<JournalEntryModel>? onPhotoTap;

  const SetWeekHeatmap({
    super.key,
    required this.weeks,
    required this.color,
    this.onPhotoTap,
  });

  @override
  Widget build(BuildContext context) {
    if (weeks.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 320.0;
        final layout = HeatmapLayout.forWeeks(maxWidth);
        final visible = weeks.length > layout.cellCount
            ? weeks.sublist(weeks.length - layout.cellCount)
            : weeks;
        final maxMinutes = visible.fold<int>(
          0,
          (m, w) => w.minutes > m ? w.minutes : m,
        );
        final cardWidth = (layout.cellSize * 1.85).clamp(28.0, 52.0);
        final cardHeight = cardWidth / CollectibleCardLayout.aspectRatio;
        const laneGap = AppUiSizes.sm;
        final hasAbove = visible.any((w) => w.photo != null && w.photoAbove);
        final hasBelow = visible.any((w) => w.photo != null && !w.photoAbove);
        final topLane = hasAbove ? cardHeight + laneGap : 0.0;
        final bottomLane = hasBelow ? cardHeight + laneGap : 0.0;
        final cellsTop = topLane;
        final height = topLane + layout.cellSize + bottomLane;
        final scheme = Theme.of(context).colorScheme;
        final rowWidth =
            layout.cellSize * visible.length +
            layout.gap * (visible.length - 1);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Weekly activity',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: scheme.onSurface.withValues(alpha: 0.65),
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: AppUiSizes.sm),
            Align(
              alignment: Alignment.center,
              child: SizedBox(
                width: rowWidth,
                height: height,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      top: cellsTop,
                      left: 0,
                      child: Row(
                        children: [
                          for (var i = 0; i < visible.length; i++) ...[
                            if (i > 0) SizedBox(width: layout.gap),
                            _WeekCell(
                              week: visible[i],
                              size: layout.cellSize,
                              color: color,
                              maxMinutes: maxMinutes,
                              isCurrent: i == visible.length - 1,
                            ),
                          ],
                        ],
                      ),
                    ),
                    for (var i = 0; i < visible.length; i++)
                      if (visible[i].photo != null)
                        _positionedPhoto(
                          weekIndex: i,
                          week: visible[i],
                          cellSize: layout.cellSize,
                          gap: layout.gap,
                          rowWidth: rowWidth,
                          cardWidth: cardWidth,
                          cardHeight: cardHeight,
                          cellsTop: cellsTop,
                          laneGap: laneGap,
                        ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _positionedPhoto({
    required int weekIndex,
    required SetWeekActivity week,
    required double cellSize,
    required double gap,
    required double rowWidth,
    required double cardWidth,
    required double cardHeight,
    required double cellsTop,
    required double laneGap,
  }) {
    final photo = week.photo!;
    final cellCenter = weekIndex * (cellSize + gap) + cellSize / 2;
    final left = (cellCenter - cardWidth / 2).clamp(0.0, rowWidth - cardWidth);
    final top = week.photoAbove ? 0.0 : cellsTop + cellSize + laneGap;
    return Positioned(
      top: top,
      left: left,
      width: cardWidth,
      height: cardHeight,
      child: CollectibleCardMini(
        card: SetWeekActivityBuilder.catalogCardForPhoto(photo),
        width: cardWidth,
        artOnly: true,
        overrideLocalImagePath: photo.mediaPath,
        onTap: onPhotoTap == null ? null : () => onPhotoTap!(photo),
      ),
    );
  }
}

class _WeekCell extends StatelessWidget {
  final SetWeekActivity week;
  final double size;
  final Color color;
  final int maxMinutes;
  final bool isCurrent;

  const _WeekCell({
    required this.week,
    required this.size,
    required this.color,
    required this.maxMinutes,
    required this.isCurrent,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final intensity = maxMinutes <= 0 || week.minutes <= 0
        ? 0.0
        : (week.minutes / maxMinutes).clamp(0.0, 1.0);
    final fill = week.hasActivity
        ? color.withValues(alpha: 0.22 + (intensity * 0.68))
        : scheme.onSurface.withValues(alpha: 0.08);
    final month = week.weekStart.month;
    final day = week.weekStart.day;
    final label = isCurrent ? 'This week' : 'Week of $month/$day';
    final activity = week.hasActivity
        ? '${week.sessionCount} session${week.sessionCount == 1 ? '' : 's'}, ${week.minutes} min'
        : 'No workouts';

    return Semantics(
      label: '$label. $activity',
      child: Tooltip(
        message: '$label · $activity',
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(3),
            border: isCurrent
                ? Border.all(color: color.withValues(alpha: 0.7), width: 1)
                : null,
          ),
        ),
      ),
    );
  }
}

Future<void> showJournalPhotoPreview({
  required BuildContext context,
  required JournalEntryModel photo,
}) async {
  final path = photo.mediaPath;
  if (path == null || path.isEmpty) return;

  Widget image;
  if (kIsWeb) {
    image = Image.network(path, fit: BoxFit.contain);
  } else {
    image = Image.file(
      File(path),
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined),
    );
  }

  await showDialog<void>(
    context: context,
    builder: (context) {
      return Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(AppUiSizes.xl),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppUiSizes.radiusMd),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420, maxHeight: 520),
            child: image,
          ),
        ),
      );
    },
  );
}
