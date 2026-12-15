import 'package:flutter/material.dart';
import 'package:solo_level_system/constants/pomodoro_constants.dart';
import 'package:solo_level_system/models/pomodoro_model.dart';

/// Completed-session chips under the timer.
///
/// Local focus sessions stay green; Focusmate imports use blue.
class SessionSquaresWidget extends StatelessWidget {
  /// Preferred: one entry per completed session today (`local` / `focusmate`).
  final List<String> sources;

  /// Fallback when callers only know a count (all drawn as local/green).
  final int? completedSessions;

  const SessionSquaresWidget({
    super.key,
    this.sources = const [],
    this.completedSessions,
  });

  @override
  Widget build(BuildContext context) {
    final list = sources.isNotEmpty
        ? sources
        : List<String>.filled(
            completedSessions ?? 0,
            PomodoroModel.sourceLocal,
          );
    if (list.isEmpty) return const SizedBox.shrink();

    return Wrap(
      alignment: WrapAlignment.center,
      spacing: PomodoroConstants.sessionSquareSpacing,
      runSpacing: PomodoroConstants.sessionSquareSpacing,
      children: [
        for (final source in list) _Square(isFocusmate: source == PomodoroModel.sourceFocusmate),
      ],
    );
  }
}

class _Square extends StatelessWidget {
  final bool isFocusmate;

  const _Square({required this.isFocusmate});

  @override
  Widget build(BuildContext context) {
    // Focusmate: light blue fill + matching border so the chip reads as solid.
    final border = isFocusmate ? const Color(0xFF90CAF9) : Colors.green;
    final fill = isFocusmate ? const Color(0xFFBBDEFB) : Colors.white;
    return Container(
      width: PomodoroConstants.sessionSquareSize,
      height: PomodoroConstants.sessionSquareSize,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(
          PomodoroConstants.sessionSquareBorderRadius,
        ),
        border: Border.all(
          color: border,
          width: PomodoroConstants.sessionSquareBorderWidth,
        ),
      ),
    );
  }
}
