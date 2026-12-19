import 'package:flutter/material.dart';
import 'package:solo_level_system/constants/color_palette.dart';
import '../../constants/pomodoro_constants.dart';
import '../../utils/ui_hints.dart';
import '../common/gesture_hint.dart';

class CompactMusicWidget extends StatefulWidget {
  final bool allowMusic;
  final String? currentlyPlayingTrack;
  final VoidCallback onToggleMusic;
  final VoidCallback onChangeTrack;
  final VoidCallback? onLongPressTrackPicker;

  /// Border/icon/text accent when music is active (work=red, break=green).
  final Color accentColor;

  const CompactMusicWidget({
    super.key,
    required this.allowMusic,
    required this.onToggleMusic,
    required this.onChangeTrack,
    this.onLongPressTrackPicker,
    this.currentlyPlayingTrack,
    this.accentColor = const Color(0xFFE57373),
  });

  @override
  State<CompactMusicWidget> createState() => _CompactMusicWidgetState();
}

class _CompactMusicWidgetState extends State<CompactMusicWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _feedbackController;
  late final Animation<double> _shakeX;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _feedbackController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _shakeX =
        TweenSequence<double>([
          TweenSequenceItem(tween: Tween(begin: 0, end: -3), weight: 1),
          TweenSequenceItem(tween: Tween(begin: -3, end: 3), weight: 1),
          TweenSequenceItem(tween: Tween(begin: 3, end: -2), weight: 1),
          TweenSequenceItem(tween: Tween(begin: -2, end: 2), weight: 1),
          TweenSequenceItem(tween: Tween(begin: 2, end: 0), weight: 1),
        ]).animate(
          CurvedAnimation(parent: _feedbackController, curve: Curves.easeOut),
        );
    _scale =
        TweenSequence<double>([
          TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.02), weight: 1),
          TweenSequenceItem(tween: Tween(begin: 1.02, end: 1.0), weight: 2),
        ]).animate(
          CurvedAnimation(
            parent: _feedbackController,
            curve: Curves.easeOutCubic,
          ),
        );
  }

  @override
  void didUpdateWidget(covariant CompactMusicWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldTrack = oldWidget.currentlyPlayingTrack;
    final newTrack = widget.currentlyPlayingTrack;
    final hasTrackChanged =
        widget.allowMusic &&
        oldTrack != null &&
        newTrack != null &&
        oldTrack != newTrack &&
        newTrack != 'Unknown Track';
    if (hasTrackChanged) {
      _runTrackChangeFeedback();
    }
  }

  @override
  void dispose() {
    _feedbackController.dispose();
    super.dispose();
  }

  void _runTrackChangeFeedback() {
    _feedbackController.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    // Hide widget if music is allowed but no track is available
    if (widget.allowMusic &&
        (widget.currentlyPlayingTrack == null ||
            widget.currentlyPlayingTrack == 'Unknown Track')) {
      return const SizedBox.shrink();
    }

    return GestureDetector(
      onTap: () {
        UiHints.markSeen(UiHints.musicTapMute);
        widget.onToggleMusic();
      },
      onLongPress: widget.onLongPressTrackPicker == null
          ? null
          : () {
              UiHints.markSeen(UiHints.musicLongPressPick);
              widget.onLongPressTrackPicker!();
            },
      onHorizontalDragEnd: (details) {
        // Swipe left/right to change track
        if (details.velocity.pixelsPerSecond.dx.abs() >
            PomodoroConstants.swipeVelocityThreshold) {
          if (widget.allowMusic) {
            UiHints.markSeen(UiHints.musicSwipeRandom);
            _runTrackChangeFeedback();
            widget.onChangeTrack();
          }
        }
      },
      child: AnimatedBuilder(
        animation: _feedbackController,
        builder: (context, child) {
          return Transform.translate(
            offset: Offset(_shakeX.value, 0),
            child: Transform.scale(scale: _scale.value, child: child),
          );
        },
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: widget.allowMusic
                ? widget.accentColor.withValues(
                    alpha: PomodoroConstants.containerOpacity,
                  )
                : Colors.grey.withValues(
                    alpha: PomodoroConstants.containerOpacity,
                  ),
            borderRadius: BorderRadius.circular(
              PomodoroConstants.smallBorderRadius,
            ),
            border: Border.all(
              color: widget.allowMusic ? widget.accentColor : Colors.grey,
              width: 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    widget.allowMusic ? Icons.music_note : Icons.volume_off,
                    size: 16,
                    color: widget.allowMusic ? widget.accentColor : Colors.grey,
                  ),
                  const SizedBox(width: PomodoroConstants.elementSpacing),
                  Flexible(
                    child: Text(
                      widget.allowMusic
                          ? widget.currentlyPlayingTrack!
                          : 'Music Muted',
                      style: TextStyle(
                        fontSize: PomodoroConstants.musicWidgetFontSize,
                        fontWeight: FontWeight.w500,
                        color: widget.allowMusic
                            ? widget.accentColor
                            : Colors.grey,
                      ),
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
              GestureHint(
                padding: const EdgeInsets.only(top: 4),
                style: TextStyle(
                  fontSize: PomodoroConstants.musicInstructionFontSize,
                  color: AppColorPalette.textSecondary,
                  fontStyle: FontStyle.italic,
                ),
                parts: [
                  HintPart(
                    UiHints.musicTapMute,
                    'Tap to ${widget.allowMusic ? 'Mute' : 'Unmute'}',
                  ),
                  if (widget.onLongPressTrackPicker != null)
                    const HintPart(
                      UiHints.musicLongPressPick,
                      'Long press to pick',
                    ),
                  if (widget.allowMusic)
                    const HintPart(
                      UiHints.musicSwipeRandom,
                      '← → Swipe random',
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
