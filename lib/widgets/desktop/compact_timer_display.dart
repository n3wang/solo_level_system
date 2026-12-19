import 'package:flutter/material.dart';
import 'package:solo_level_system/constants/color_palette.dart';
import 'package:solo_level_system/constants/pomodoro_constants.dart';
import 'package:solo_level_system/widgets/pomodoro/session_squares_widget.dart';
import 'package:solo_level_system/utils/ui_hints.dart';
import 'package:solo_level_system/widgets/common/gesture_hint.dart';

/// The menu-bar popover's Pomodoro display — a single square, styled after
/// the mobile app's [PomodoroTimerWidget] (tinted border + dark overlay +
/// time + session squares, all inside one tappable square). No separate
/// start/pause/stop buttons: tap the square to toggle, tap the small corner
/// icon to reset.
class CompactTimerDisplay extends StatelessWidget {
  final String formattedTime;
  final bool isRunning;
  final bool onBreak;
  final int completedSessions;
  final List<String> sessionSources;
  final String? albumImagePath;
  final VoidCallback onToggle;
  final VoidCallback onReset;

  const CompactTimerDisplay({
    super.key,
    required this.formattedTime,
    required this.isRunning,
    required this.onBreak,
    required this.completedSessions,
    this.sessionSources = const [],
    this.albumImagePath,
    required this.onToggle,
    required this.onReset,
  });

  /// Status stays; the "Tap to …" part goes once the square was tapped.
  Widget _buildInstruction(TextStyle style) {
    return GestureHint(
      prefix: '${onBreak ? 'Break' : 'Focus'} Time',
      separator: ' · ',
      style: style,
      doneColor: Colors.lightGreenAccent,
      parts: [
        HintPart(
          UiHints.desktopTimerTap,
          isRunning ? 'Tap to Pause' : 'Tap to Start',
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = isRunning ? AppColorPalette.error : AppColorPalette.success;

    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.maxWidth;
        return GestureDetector(
          onTap: () {
            UiHints.markSeen(UiHints.desktopTimerTap);
            onToggle();
          },
          child: SizedBox(
            width: side,
            height: side,
            child: Stack(
              children: [
                // Album art as a real Image (not DecorationImage) so
                // TickerMode below can actually pause a GIF's animation —
                // DecorationImage doesn't go through Image's ticker-aware
                // state and won't respond to TickerMode.
                Positioned.fill(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      PomodoroConstants.borderRadius,
                    ),
                    child: albumImagePath != null
                        ? TickerMode(
                            enabled: isRunning,
                            child: Image.asset(
                              albumImagePath!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => Container(
                                color: accent.withValues(
                                  alpha: PomodoroConstants.containerOpacity,
                                ),
                              ),
                            ),
                          )
                        : Container(
                            color: accent.withValues(
                              alpha: PomodoroConstants.containerOpacity,
                            ),
                          ),
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(
                          PomodoroConstants.borderRadius,
                        ),
                        border: Border.all(
                          color: accent,
                          width: PomodoroConstants.borderWidth,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(
                        PomodoroConstants.borderRadius,
                      ),
                      color: Colors.black.withValues(
                        alpha: PomodoroConstants.backgroundOpacity,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              formattedTime,
                              style: const TextStyle(
                                fontSize: PomodoroConstants.baseFontSize,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                                shadows: [
                                  Shadow(
                                    blurRadius:
                                        PomodoroConstants.shadowBlurRadius,
                                    color: Colors.black,
                                    offset: Offset(
                                      PomodoroConstants.shadowOffset,
                                      PomodoroConstants.shadowOffset,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(
                            height: PomodoroConstants.elementSpacing,
                          ),
                          _buildInstruction(
                            const TextStyle(
                              fontSize:
                                  PomodoroConstants.timerInstructionFontSize,
                              color: Colors.white,
                              fontStyle: FontStyle.italic,
                              shadows: [
                                Shadow(
                                  blurRadius:
                                      PomodoroConstants.smallShadowBlurRadius,
                                  color: Colors.black,
                                  offset: Offset(
                                    PomodoroConstants.smallShadowOffset,
                                    PomodoroConstants.smallShadowOffset,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(
                            height: PomodoroConstants.elementSpacing,
                          ),
                          SessionSquaresWidget(
                            sources: sessionSources,
                            completedSessions: completedSessions,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: _CornerIconButton(icon: Icons.refresh, onTap: onReset),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CornerIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _CornerIconButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.35),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon, size: 14, color: Colors.white),
        ),
      ),
    );
  }
}
