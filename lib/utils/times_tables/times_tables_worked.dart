import 'package:solo_level_system/utils/times_tables/times_tables_problems.dart';
import 'package:solo_level_system/utils/times_tables/times_tables_rational.dart';

class TimesCancelledValue {
  const TimesCancelledValue({
    required this.original,
    required this.remaining,
  });

  final int original;
  final int remaining;

  bool get cancelled => remaining != original;
}

class TimesCancelledFraction {
  const TimesCancelledFraction({
    required this.numerator,
    required this.denominator,
  });

  final TimesCancelledValue numerator;
  final TimesCancelledValue denominator;

  bool get anyCancel => numerator.cancelled || denominator.cancelled;
}

/// Worked formula + cancellation marks for the last solved fact.
class TimesWorkedSolution {
  const TimesWorkedSolution({
    required this.equation,
    required this.result,
    this.rewrite,
    this.left,
    this.right,
    this.operatorSymbol,
    this.factorialFactors,
    this.factorialStruck,
    this.factorialInverted = false,
  });

  /// Original prompt, e.g. `2/3 ÷ 3/4` or `7 × 8`.
  final String equation;

  /// Keep-change-flip line for division, e.g. `2/3 × 4/3`.
  final String? rewrite;

  final TimesRational result;
  final TimesCancelledFraction? left;
  final TimesCancelledFraction? right;
  final String? operatorSymbol;

  /// Remaining product after cancelling n! or k!, e.g. `6×5`.
  final String? factorialFactors;

  /// The factorial that cancels, e.g. `4!`.
  final String? factorialStruck;

  /// True when k > n, so the leftover product is in the denominator.
  final bool factorialInverted;

  bool get showsCancel =>
      (left?.anyCancel ?? false) || (right?.anyCancel ?? false);

  factory TimesWorkedSolution.fromProblem(TimesTableProblem problem) {
    switch (problem.kind) {
      case TimesTablesKind.integers:
        return TimesWorkedSolution(
          equation: '${problem.a} × ${problem.b}',
          result: problem.answer,
        );
      case TimesTablesKind.simplify:
        return TimesWorkedSolution(
          equation: problem.left.displayRaw,
          result: problem.answer,
          left: _simplify(problem.left),
        );
      case TimesTablesKind.multiplySimplify:
        return _fromProduct(
          problem.left,
          problem.right,
          problem.answer,
          equation: '${problem.left.displayRaw} × ${problem.right.displayRaw}',
        );
      case TimesTablesKind.divide:
        final flipped = TimesRational(
          problem.right.denominator,
          problem.right.numerator,
        );
        return _fromProduct(
          problem.left,
          flipped,
          problem.answer,
          equation: '${problem.left.displayRaw} ÷ ${problem.right.displayRaw}',
          rewrite: '${problem.left.displayRaw} × ${flipped.displayRaw}',
        );
      case TimesTablesKind.factorials:
        return _fromFactorial(problem);
    }
  }

  static TimesCancelledFraction _simplify(TimesRational value) {
    final n = value.numerator;
    final d = value.denominator;
    final g = n.gcd(d);
    return TimesCancelledFraction(
      numerator: TimesCancelledValue(original: n, remaining: n ~/ g),
      denominator: TimesCancelledValue(original: d, remaining: d ~/ g),
    );
  }

  static TimesWorkedSolution _fromProduct(
    TimesRational left,
    TimesRational right,
    TimesRational result, {
    required String equation,
    String? rewrite,
  }) {
    var a = left.numerator;
    var b = left.denominator;
    var c = right.numerator;
    var d = right.denominator;
    final originalA = a;
    final originalB = b;
    final originalC = c;
    final originalD = d;
    final gAb = a.gcd(b);
    a ~/= gAb;
    b ~/= gAb;
    final gCd = c.gcd(d);
    c ~/= gCd;
    d ~/= gCd;
    final gAd = a.gcd(d);
    a ~/= gAd;
    d ~/= gAd;
    final gCb = c.gcd(b);
    c ~/= gCb;
    b ~/= gCb;
    return TimesWorkedSolution(
      equation: equation,
      rewrite: rewrite,
      result: result,
      operatorSymbol: '×',
      left: TimesCancelledFraction(
        numerator: TimesCancelledValue(original: originalA, remaining: a),
        denominator: TimesCancelledValue(original: originalB, remaining: b),
      ),
      right: TimesCancelledFraction(
        numerator: TimesCancelledValue(original: originalC, remaining: c),
        denominator: TimesCancelledValue(original: originalD, remaining: d),
      ),
    );
  }

  static TimesWorkedSolution _fromFactorial(TimesTableProblem problem) {
    final n = problem.factorialN!;
    final k = problem.factorialK!;
    if (n > k) {
      final factors = [for (var i = n; i > k; i--) i];
      return TimesWorkedSolution(
        equation: '$n! ÷ $k!',
        result: problem.answer,
        factorialFactors: factors.join('×'),
        factorialStruck: '$k!',
      );
    }
    if (k > n) {
      final factors = [for (var i = k; i > n; i--) i];
      return TimesWorkedSolution(
        equation: '$n! ÷ $k!',
        result: problem.answer,
        factorialFactors: factors.join('×'),
        factorialStruck: '$n!',
        factorialInverted: true,
      );
    }
    return TimesWorkedSolution(
      equation: '$n! ÷ $k!',
      result: problem.answer,
    );
  }
}
