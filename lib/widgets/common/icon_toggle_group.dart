import 'package:flutter/material.dart';
import 'package:solo_level_system/constants/color_palette.dart';

/// One choice in an [IconToggleGroup].
class IconToggleOption<T> {
  final T value;
  final IconData icon;
  final String? tooltip;

  const IconToggleOption({
    required this.value,
    required this.icon,
    this.tooltip,
  });
}

/// Borderless single-choice icon switch: plain icons separated by thin
/// vertical lines. The selected icon is tinted with the accent color, the
/// others are muted. Lighter than a [SegmentedButton] for compact toolbars.
class IconToggleGroup<T> extends StatelessWidget {
  final List<IconToggleOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;

  /// Selected icon color. Defaults to the palette's secondary (blue).
  final Color? selectedColor;
  final double iconSize;

  const IconToggleGroup({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.selectedColor,
    this.iconSize = 20,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = selectedColor ?? AppColorPalette.color2;
    final idle = scheme.onSurface.withValues(alpha: 0.45);
    final divider = scheme.outlineVariant;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < options.length; i++) ...[
          if (i > 0) Container(width: 1, height: iconSize + 4, color: divider),
          _IconToggleButton(
            icon: options[i].icon,
            tooltip: options[i].tooltip,
            selected: options[i].value == value,
            color: options[i].value == value ? active : idle,
            size: iconSize,
            onTap: () {
              if (options[i].value != value) onChanged(options[i].value);
            },
          ),
        ],
      ],
    );
  }
}

class _IconToggleButton extends StatelessWidget {
  final IconData icon;
  final String? tooltip;
  final bool selected;
  final Color color;
  final double size;
  final VoidCallback onTap;

  const _IconToggleButton({
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.color,
    required this.size,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final button = Semantics(
      button: true,
      selected: selected,
      label: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: size,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 150),
            child: Icon(
              icon,
              key: ValueKey(selected),
              size: size,
              color: color,
            ),
          ),
        ),
      ),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}
