import 'package:solo_level_system/constants/app_ui_sizes.dart';

/// Shared GitHub-style heatmap grid used on overview and character stats.
class HeatmapLayout {
  HeatmapLayout._();

  static const int cellCount = 7;
  static const int weekStripMaxCount = 16;
  static const double gap = 4.0;
  static const double minCellSize = 28.0;
  static const double maxCellSize = 44.0;
  static const double horizontalInset = AppUiSizes.xl * 2;

  /// Character stat chips use the heatmap cell width, this times taller.
  static const double statChipHeightFactor = 1.5;

  /// Square cells with a small gap; callers right-align the block in [maxWidth].
  static ({double cellSize, double gap, double totalWidth}) forWidth(
    double maxWidth,
  ) {
    final usable = (maxWidth - horizontalInset).clamp(0.0, maxWidth);
    final raw = (usable - gap * (cellCount - 1)) / cellCount;
    final cellSize = raw.clamp(minCellSize, maxCellSize);
    final totalWidth = cellSize * cellCount + gap * (cellCount - 1);
    return (cellSize: cellSize, gap: gap, totalWidth: totalWidth);
  }

  /// Compact week strip (one square per past week) for the begin-workout screen.
  static ({int cellCount, double cellSize, double gap, double totalWidth})
  forWeeks(
    double maxWidth, {
    int preferredCount = 14,
    int minCount = 10,
    int maxCount = 16,
  }) {
    const weekGap = 4.0;
    const minCell = 14.0;
    const maxCell = 20.0;
    final usable = maxWidth.clamp(0.0, maxWidth);
    var count = preferredCount.clamp(minCount, maxCount);

    double cellFor(int n) {
      if (n <= 1) return usable;
      return (usable - weekGap * (n - 1)) / n;
    }

    var cell = cellFor(count);
    while (cell < minCell && count > minCount) {
      count--;
      cell = cellFor(count);
    }
    while (cell > maxCell && count < maxCount) {
      count++;
      cell = cellFor(count);
    }
    final cellSize = cell.clamp(minCell, maxCell);
    final totalWidth = cellSize * count + weekGap * (count - 1);
    return (
      cellCount: count,
      cellSize: cellSize,
      gap: weekGap,
      totalWidth: totalWidth,
    );
  }
}
