import 'package:flutter/material.dart';
import 'package:solo_level_system/constants/color_palette.dart';
import 'package:solo_level_system/utils/ui_hints.dart';

/// One gesture in a [GestureHint], e.g. "↑ Finish", tracked by a [UiHints] key.
class HintPart {
  final String hintKey;
  final String label;

  const HintPart(this.hintKey, this.label);
}

/// A control hint such as "Tap to Start • ↑ Finish • ↓ Reset".
///
/// Each part turns [doneColor] once its gesture has been performed at least
/// once; when every part is done the hint is never shown again. An optional
/// [prefix] (status text like "Focus Time") stays visible regardless.
class GestureHint extends StatelessWidget {
  final List<HintPart> parts;
  final TextStyle? style;
  final Color? doneColor;
  final String? prefix;
  final String separator;
  final TextAlign textAlign;

  /// Space around the hint, only applied while it is visible.
  final EdgeInsetsGeometry padding;

  const GestureHint({
    super.key,
    required this.parts,
    this.style,
    this.doneColor,
    this.prefix,
    this.separator = ' • ',
    this.textAlign = TextAlign.center,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    final keys = [for (final p in parts) p.hintKey];
    return ValueListenableBuilder<Object?>(
      valueListenable: UiHints.listenable(keys),
      builder: (context, _, _) {
        final allDone = UiHints.allSeen(keys);
        if (allDone && (prefix == null || prefix!.isEmpty)) {
          return const SizedBox.shrink();
        }
        final base = DefaultTextStyle.of(context).style.merge(style);
        final done = doneColor ?? AppColorPalette.success;
        final spans = <InlineSpan>[];
        if (prefix != null && prefix!.isNotEmpty) {
          spans.add(TextSpan(text: prefix));
        }
        if (!allDone) {
          for (final part in parts) {
            if (spans.isNotEmpty) spans.add(TextSpan(text: separator));
            spans.add(
              TextSpan(
                text: part.label,
                style: UiHints.isSeen(part.hintKey)
                    ? TextStyle(color: done)
                    : null,
              ),
            );
          }
        }
        return Padding(
          padding: padding,
          child: Text.rich(
            TextSpan(style: base, children: spans),
            textAlign: textAlign,
          ),
        );
      },
    );
  }
}
