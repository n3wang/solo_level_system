import 'package:flutter/material.dart';
import 'package:solo_level_system/constants/color_palette.dart';
import 'package:solo_level_system/utils/times_tables/times_tables_worked.dart';
import 'package:solo_level_system/widgets/games/math_fraction_view.dart';

/// Compact last-answer walkthrough: formula, crossed cancellations, result.
class TimesWorkedSolutionPanel extends StatelessWidget {
  const TimesWorkedSolutionPanel({super.key, required this.solution});

  final TimesWorkedSolution solution;

  @override
  Widget build(BuildContext context) {
    final muted = AppColorPalette.textSecondary;
    final ink = AppColorPalette.textColor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          solution.equation,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: muted,
          ),
        ),
        if (solution.rewrite != null) ...[
          const SizedBox(height: 2),
          Text(
            '= ${solution.rewrite}',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: muted,
            ),
          ),
        ],
        const SizedBox(height: 6),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          runSpacing: 4,
          children: [
            if (solution.showsCancel && solution.left != null)
              _CancelledFractionView(fraction: solution.left!),
            if (solution.showsCancel &&
                solution.right != null &&
                solution.operatorSymbol != null)
              Text(
                solution.operatorSymbol!,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
            if (solution.showsCancel && solution.right != null)
              _CancelledFractionView(fraction: solution.right!),
            if (solution.factorialFactors != null)
              _FactorialCancelView(solution: solution),
            Text(
              '=',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: ink,
              ),
            ),
            MathFractionView.rational(
              solution.result,
              fontSize: 18,
              color: ink,
              fontWeight: FontWeight.w800,
            ),
          ],
        ),
      ],
    );
  }
}

class _FactorialCancelView extends StatelessWidget {
  const _FactorialCancelView({required this.solution});

  final TimesWorkedSolution solution;

  @override
  Widget build(BuildContext context) {
    final struck = solution.factorialStruck ?? '';
    final factors = solution.factorialFactors ?? '';
    final ink = AppColorPalette.textColor;
    final strikeStyle = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: AppColorPalette.textSecondary,
      decoration: TextDecoration.lineThrough,
    );
    final keepStyle = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: ink,
    );
    if (!solution.factorialInverted) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(factors, style: keepStyle),
          Text('×', style: keepStyle),
          Text(struck, style: strikeStyle),
          Text('/', style: keepStyle),
          Text(struck, style: strikeStyle),
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(struck, style: strikeStyle),
        Text('/', style: keepStyle),
        Text('(', style: keepStyle),
        Text(factors, style: keepStyle),
        Text('×', style: keepStyle),
        Text(struck, style: strikeStyle),
        Text(')', style: keepStyle),
      ],
    );
  }
}

class _CancelledFractionView extends StatelessWidget {
  const _CancelledFractionView({required this.fraction});

  final TimesCancelledFraction fraction;

  @override
  Widget build(BuildContext context) {
    final paint = AppColorPalette.textColor;
    final muted = AppColorPalette.textSecondary;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _CancelledDigit(
          value: fraction.numerator,
          remainingOnTop: true,
          ink: paint,
          muted: muted,
        ),
        Container(
          width: 18,
          height: 1.5,
          margin: const EdgeInsets.symmetric(vertical: 2),
          color: paint,
        ),
        _CancelledDigit(
          value: fraction.denominator,
          remainingOnTop: false,
          ink: paint,
          muted: muted,
        ),
      ],
    );
  }
}

class _CancelledDigit extends StatelessWidget {
  const _CancelledDigit({
    required this.value,
    required this.remainingOnTop,
    required this.ink,
    required this.muted,
  });

  final TimesCancelledValue value;
  final bool remainingOnTop;
  final Color ink;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final original = Text(
      '${value.original}',
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: value.cancelled ? muted : ink,
        decoration: value.cancelled ? TextDecoration.lineThrough : null,
        height: 1.05,
      ),
    );
    if (!value.cancelled) return original;
    final leftover = Text(
      '${value.remaining}',
      style: TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w800,
        color: ink,
        height: 1,
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: remainingOnTop
          ? [leftover, original]
          : [original, leftover],
    );
  }
}
