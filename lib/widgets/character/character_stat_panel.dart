import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:solo_level_system/constants/app_ui_sizes.dart';
import 'package:solo_level_system/constants/heatmap_layout.dart';
import 'package:solo_level_system/models/card_model.dart';
import 'package:solo_level_system/utils/character_stats_service.dart';

/// RPG-style character sheet: the six ability stats built up by acquiring
/// cards. Starts as a small pile of stat cards on the right; tapping it deals
/// them out into a row, and tapping again gathers them back.
class CharacterStatPanel extends StatefulWidget {
  const CharacterStatPanel({super.key, required this.cards});

  final List<CardModel> cards;

  @override
  State<CharacterStatPanel> createState() => _CharacterStatPanelState();
}

class _CharacterStatPanelState extends State<CharacterStatPanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _deal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );

  bool get _open =>
      _deal.status == AnimationStatus.forward ||
      _deal.status == AnimationStatus.completed;

  @override
  void dispose() {
    _deal.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_open) {
      _deal.reverse();
    } else {
      _deal.forward();
    }
    setState(() {});
  }

  String _formatStat(double value) => value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final totals = CharacterStatsService.totals(widget.cards);
    const stats = CharacterStat.values;
    final n = stats.length;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _deal.duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 520);

    return LayoutBuilder(
      builder: (context, constraints) {
        final layout = HeatmapLayout.forWidth(constraints.maxWidth);
        final gap = layout.gap * 2;
        // Shrink the cards if a full row would not fit.
        final width = math.min(
          layout.cellSize,
          (constraints.maxWidth - gap * (n - 1)) / n,
        );
        final height = width * HeatmapLayout.statChipHeightFactor;

        return Padding(
          padding: const EdgeInsets.only(top: AppUiSizes.md),
          child: Semantics(
            button: true,
            expanded: _open,
            label: _open ? 'Hide character stats' : 'Show character stats',
            child: SizedBox(
              height: height,
              child: AnimatedBuilder(
                animation: _deal,
                builder: (context, _) {
                  final cards = <Widget>[];
                  // Paint the pile bottom-up so STR ends on top.
                  for (var i = n - 1; i >= 0; i--) {
                    // Stagger: the card nearest the pile moves first when
                    // dealing; all start together when gathering.
                    final from = (n - 1 - i) / n * 0.45;
                    final local = ((_deal.value - from) / (1 - from)).clamp(
                      0.0,
                      1.0,
                    );
                    final t = Curves.easeOutBack.transform(local);
                    final rowRight = (n - 1 - i) * (width + gap);
                    final right = rowRight * t;
                    cards.add(
                      Positioned(
                        right: right,
                        top: 0,
                        width: width,
                        height: height,
                        // Gathered, only the top card shows; the rest fade
                        // in as they slide out.
                        child: Opacity(
                          opacity: i == 0 ? 1 : math.min(1.0, local * 3),
                          child: _StatChip(
                            label: stats[i].abbreviation,
                            value: _formatStat(totals[stats[i]] ?? 0),
                            width: width,
                          ),
                        ),
                      ),
                    );
                  }
                  // While gathered, only the pile is tappable; open, the
                  // whole row is.
                  final hitWidth =
                      width + (n - 1) * (width + gap) * _deal.value;
                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      ...cards,
                      Positioned(
                        right: 0,
                        top: 0,
                        bottom: 0,
                        width: hitWidth,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _toggle,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({
    required this.label,
    required this.value,
    required this.width,
  });

  final String label;
  final String value;
  final double width;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: width,
      child: AspectRatio(
        aspectRatio: 1 / HeatmapLayout.statChipHeightFactor,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppUiSizes.radiusSm),
            border: Border.all(color: scheme.outline),
            color: scheme.surfaceContainerLow,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(label, style: Theme.of(context).textTheme.labelSmall),
              Text(value, style: Theme.of(context).textTheme.labelSmall),
            ],
          ),
        ),
      ),
    );
  }
}
