import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:solo_level_system/utils/times_tables/times_tables_rational.dart';

/// Stacked a/b (or a whole number) for times-tables prompts and answers.
class MathFractionView extends StatelessWidget {
  const MathFractionView({
    super.key,
    required this.numerator,
    this.denominator,
    this.fontSize = 28,
    this.color,
    this.fontWeight = FontWeight.w800,
  });

  final String numerator;
  final String? denominator;
  final double fontSize;
  final Color? color;
  final FontWeight fontWeight;

  factory MathFractionView.rational(
    TimesRational value, {
    double fontSize = 36,
    Color? color,
    FontWeight fontWeight = FontWeight.w800,
    bool reduce = true,
  }) {
    final r = reduce ? value.reduced : value;
    if (r.denominator == 1) {
      return MathFractionView(
        numerator: '${r.numerator}',
        fontSize: fontSize,
        color: color,
        fontWeight: fontWeight,
      );
    }
    return MathFractionView(
      numerator: '${r.numerator}',
      denominator: '${r.denominator}',
      fontSize: fontSize,
      color: color,
      fontWeight: fontWeight,
    );
  }

  factory MathFractionView.input(
    String raw, {
    double fontSize = 28,
    Color? color,
    FontWeight fontWeight = FontWeight.w700,
  }) {
    final slash = raw.indexOf('/');
    if (slash < 0) {
      return MathFractionView(
        numerator: raw,
        fontSize: fontSize,
        color: color,
        fontWeight: fontWeight,
      );
    }
    return MathFractionView(
      numerator: raw.substring(0, slash),
      denominator: raw.substring(slash + 1),
      fontSize: fontSize,
      color: color,
      fontWeight: fontWeight,
    );
  }

  bool get _isFraction => denominator != null;

  @override
  Widget build(BuildContext context) {
    final paint = color ?? Theme.of(context).colorScheme.onSurface;
    final style = TextStyle(
      fontSize: _isFraction ? fontSize * 0.52 : fontSize,
      fontWeight: fontWeight,
      color: paint,
      height: 1.05,
    );
    if (!_isFraction) {
      return Text(numerator.isEmpty ? '·' : numerator, style: style.copyWith(fontSize: fontSize));
    }
    final denom = denominator!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(numerator.isEmpty ? ' ' : numerator, style: style),
        Container(
          width: _barWidth(numerator, denom, style.fontSize ?? fontSize),
          height: 2,
          margin: const EdgeInsets.symmetric(vertical: 2),
          color: paint,
        ),
        Text(denom.isEmpty ? ' ' : denom, style: style),
      ],
    );
  }

  double _barWidth(String top, String bottom, double size) {
    final chars = math.max(top.length, bottom.length).clamp(1, 6);
    return chars * size * 0.72 + 8;
  }
}
