import 'dart:math';

import 'package:solo_level_system/utils/times_tables/times_tables_rational.dart';

enum TimesTablesKind {
  integers,
  simplify,
  divide,
  multiplySimplify,
  factorials,
}

/// One selectable fact pack on the times-tables ready screen.
class TimesTablesSet {
  const TimesTablesSet._({
    required this.id,
    required this.label,
    required this.kind,
    required this.blurb,
    this.minFactor,
    this.maxFactor,
    this.excludedFactors = const {},
  });

  final String id;
  final String label;
  final TimesTablesKind kind;
  final String blurb;
  final int? minFactor;
  final int? maxFactor;
  final Set<int> excludedFactors;

  static const integers39 = TimesTablesSet._(
    id: 'int_3_9',
    label: '3–9',
    kind: TimesTablesKind.integers,
    blurb: 'Classic facts from 3 through 9.',
    minFactor: 3,
    maxFactor: 9,
  );

  static const integers312 = TimesTablesSet._(
    id: 'int_3_12',
    label: '3–12',
    kind: TimesTablesKind.integers,
    blurb: 'Facts from 3 through 12, skipping 10 and 11.',
    minFactor: 3,
    maxFactor: 12,
    excludedFactors: {10, 11},
  );

  static const simplify = TimesTablesSet._(
    id: 'simp',
    label: 'Simplify',
    kind: TimesTablesKind.simplify,
    blurb: 'Reduce the fraction to lowest terms.',
  );

  static const divide = TimesTablesSet._(
    id: 'div',
    label: 'Divide',
    kind: TimesTablesKind.divide,
    blurb: 'Divide fractions. Type the answer in lowest terms as a/b.',
  );

  static const multiplySimplify = TimesTablesSet._(
    id: 'mulsimp',
    label: '× simplify',
    kind: TimesTablesKind.multiplySimplify,
    blurb: 'Multiply, then simplify to lowest terms.',
  );

  static const factorials = TimesTablesSet._(
    id: 'fact',
    label: 'n! ÷ k!',
    kind: TimesTablesKind.factorials,
    blurb: 'Divide factorials. Whole numbers or a/b.',
  );

  static const values = [
    integers39,
    integers312,
    simplify,
    divide,
    multiplySimplify,
    factorials,
  ];

  static TimesTablesSet byId(String? id) {
    if (id == 'frac') return multiplySimplify;
    for (final set in values) {
      if (set.id == id) return set;
    }
    return integers312;
  }

  bool get usesFractionKey => kind != TimesTablesKind.integers;

  @override
  bool operator ==(Object other) => other is TimesTablesSet && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Multiplication / factorial-division facts used by the times-tables race.
class TimesTablesProblems {
  TimesTablesProblems._();

  static List<int> factorsFor(TimesTablesSet set) {
    final min = set.minFactor;
    final max = set.maxFactor;
    if (min == null || max == null) return const [];
    return [
      for (var n = min; n <= max; n++)
        if (!set.excludedFactors.contains(n)) n,
    ];
  }

  static bool isAllowedPair(TimesTablesSet set, int a, int b) {
    if (set.kind != TimesTablesKind.integers) return false;
    final min = set.minFactor ?? 0;
    final max = set.maxFactor ?? 0;
    return !set.excludedFactors.contains(a) &&
        !set.excludedFactors.contains(b) &&
        a >= min &&
        b >= min &&
        a <= max &&
        b <= max;
  }

  static List<TimesTableProblem> allProblems(TimesTablesSet set) {
    switch (set.kind) {
      case TimesTablesKind.integers:
        final pool = factorsFor(set);
        return [
          for (final a in pool)
            for (final b in pool) TimesTableProblem.integer(a, b),
        ];
      case TimesTablesKind.simplify:
        return [
          for (var d = 2; d <= 24; d++)
            for (var n = 1; n <= 24; n++)
              if (n.gcd(d) > 1) TimesTableProblem.simplify(TimesRational(n, d)),
        ];
      case TimesTablesKind.divide:
        final pool = properFractions;
        return [
          for (final a in pool)
            for (final b in pool)
              if (b.numerator != 0) TimesTableProblem.divide(a, b),
        ];
      case TimesTablesKind.multiplySimplify:
        final pool = properFractionsMaybeUnreduced;
        return [
          for (final a in pool)
            for (final b in pool) TimesTableProblem.multiplySimplify(a, b),
        ];
      case TimesTablesKind.factorials:
        return [
          for (var n = 3; n <= 10; n++)
            for (var k = 3; k <= 10; k++)
              if (n != k && (n - k).abs() <= 3)
                TimesTableProblem.factorialDivision(n, k),
        ];
    }
  }

  /// Proper fractions in lowest terms with denominator 2–9.
  static List<TimesRational> get properFractions => [
        for (var d = 2; d <= 9; d++)
          for (var n = 1; n < d; n++)
            if (n.gcd(d) == 1) TimesRational(n, d),
      ];

  /// Proper fractions that may still need cancelling (e.g. 2/4).
  static List<TimesRational> get properFractionsMaybeUnreduced => [
        for (var d = 2; d <= 9; d++)
          for (var n = 1; n < d; n++) TimesRational(n, d),
      ];

  static TimesTableProblem next(
    Random random, {
    TimesTablesSet set = TimesTablesSet.integers312,
    TimesTableProblem? avoid,
    Set<String> masteredKeys = const {},
  }) {
    final candidates = allProblems(set);
    var pool = _usable(
      candidates,
      avoid: avoid,
      masteredKeys: masteredKeys,
      skipMastered: true,
    );
    if (pool.isEmpty) {
      pool = _usable(
        candidates,
        avoid: avoid,
        masteredKeys: masteredKeys,
        skipMastered: false,
      );
    }
    if (pool.isEmpty) {
      pool = candidates;
    }
    return pool[random.nextInt(pool.length)];
  }

  static List<TimesTableProblem> _usable(
    List<TimesTableProblem> candidates, {
    required TimesTableProblem? avoid,
    required Set<String> masteredKeys,
    required bool skipMastered,
  }) {
    return [
      for (final problem in candidates)
        if ((avoid == null || !problem.sameFact(avoid)) &&
            (!skipMastered || !_isMastered(problem, masteredKeys)))
          problem,
    ];
  }

  static bool _isMastered(TimesTableProblem problem, Set<String> keys) {
    if (keys.contains(problem.canonicalKey)) return true;
    if (problem.kind != TimesTablesKind.integers) return false;
    final lo = problem.a <= problem.b ? problem.a : problem.b;
    final hi = problem.a <= problem.b ? problem.b : problem.a;
    return keys.contains('${lo}x$hi');
  }
}

class TimesTableProblem {
  const TimesTableProblem._({
    required this.kind,
    required this.left,
    required this.right,
    required this.answer,
    this.factorialN,
    this.factorialK,
  });

  factory TimesTableProblem.integer(int a, int b) {
    return TimesTableProblem._(
      kind: TimesTablesKind.integers,
      left: TimesRational(a, 1),
      right: TimesRational(b, 1),
      answer: TimesRational(a * b, 1),
    );
  }

  factory TimesTableProblem.simplify(TimesRational value) {
    return TimesTableProblem._(
      kind: TimesTablesKind.simplify,
      left: value,
      right: value,
      answer: value.reduced,
    );
  }

  factory TimesTableProblem.divide(TimesRational a, TimesRational b) {
    return TimesTableProblem._(
      kind: TimesTablesKind.divide,
      left: a,
      right: b,
      answer: a / b,
    );
  }

  factory TimesTableProblem.multiplySimplify(TimesRational a, TimesRational b) {
    return TimesTableProblem._(
      kind: TimesTablesKind.multiplySimplify,
      left: a,
      right: b,
      answer: a * b,
    );
  }

  factory TimesTableProblem.factorialDivision(int n, int k) {
    return TimesTableProblem._(
      kind: TimesTablesKind.factorials,
      left: TimesRational(n, 1),
      right: TimesRational(k, 1),
      answer: TimesRational(timesFactorial(n), timesFactorial(k)).reduced,
      factorialN: n,
      factorialK: k,
    );
  }

  final TimesTablesKind kind;
  final TimesRational left;
  final TimesRational right;
  final TimesRational answer;
  final int? factorialN;
  final int? factorialK;

  int get a => left.numerator;
  int get b => right.numerator;

  bool get showsBinaryFractions =>
      kind == TimesTablesKind.divide ||
      kind == TimesTablesKind.multiplySimplify;

  bool get requiresLowestTerms =>
      kind == TimesTablesKind.simplify ||
      kind == TimesTablesKind.divide ||
      kind == TimesTablesKind.multiplySimplify;

  String get operatorSymbol => switch (kind) {
        TimesTablesKind.divide => '÷',
        TimesTablesKind.multiplySimplify => '×',
        TimesTablesKind.integers => '×',
        TimesTablesKind.factorials => '÷',
        TimesTablesKind.simplify => '',
      };

  String get prompt => switch (kind) {
        TimesTablesKind.integers => '$a × $b',
        TimesTablesKind.simplify => left.displayRaw,
        TimesTablesKind.divide =>
          '${left.displayRaw} ÷ ${right.displayRaw}',
        TimesTablesKind.multiplySimplify =>
          '${left.displayRaw} × ${right.displayRaw}',
        TimesTablesKind.factorials => '$factorialN! ÷ $factorialK!',
      };

  /// Order-independent for multiply; order-sensitive for division.
  String get canonicalKey {
    switch (kind) {
      case TimesTablesKind.integers:
        final lo = a <= b ? a : b;
        final hi = a <= b ? b : a;
        return 'int:${lo}x$hi';
      case TimesTablesKind.simplify:
        return 'simp:${left.displayRaw}';
      case TimesTablesKind.divide:
        return 'div:${left.displayRaw}d${right.displayRaw}';
      case TimesTablesKind.multiplySimplify:
        final tokens = [left.displayRaw, right.displayRaw]..sort();
        return 'mul:${tokens[0]}x${tokens[1]}';
      case TimesTablesKind.factorials:
        return 'fact:${factorialN}d$factorialK';
    }
  }

  bool sameFact(TimesTableProblem other) {
    if (kind != other.kind) return false;
    if (kind == TimesTablesKind.factorials) {
      return factorialN == other.factorialN && factorialK == other.factorialK;
    }
    if (kind == TimesTablesKind.divide) {
      return left.displayRaw == other.left.displayRaw &&
          right.displayRaw == other.right.displayRaw;
    }
    return canonicalKey == other.canonicalKey;
  }

  bool accepts(TimesRational parsed) {
    if (!parsed.equivalent(answer)) return false;
    if (requiresLowestTerms && !parsed.isReduced) return false;
    return true;
  }
}
