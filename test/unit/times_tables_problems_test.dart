import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:solo_level_system/utils/times_tables/times_tables_problems.dart';
import 'package:solo_level_system/utils/times_tables/times_tables_rational.dart';
import 'package:solo_level_system/utils/times_tables/times_tables_worked.dart';

void main() {
  group('TimesRational', () {
    test('parses integers and fractions', () {
      expect(TimesRational.tryParse('12')?.equivalent(const TimesRational(12, 1)), isTrue);
      expect(TimesRational.tryParse('3/4')?.equivalent(const TimesRational(3, 4)), isTrue);
      expect(TimesRational.tryParse('2/4')?.equivalent(const TimesRational(1, 2)), isTrue);
    });

    test('rejects incomplete fractions', () {
      expect(TimesRational.tryParse('3/'), isNull);
      expect(TimesRational.tryParse('/4'), isNull);
    });

    test('isReduced is false until cancelled', () {
      expect(const TimesRational(2, 4).isReduced, isFalse);
      expect(const TimesRational(1, 2).isReduced, isTrue);
      expect(const TimesRational(6, 1).isReduced, isTrue);
    });

    test('factorial helper matches n!', () {
      expect(timesFactorial(4), 24);
      expect(timesFactorial(6), 720);
    });
  });

  group('TimesTablesProblems integers 3–12', () {
    const set = TimesTablesSet.integers312;

    test('never uses 1, 2, 10, or 11 as a factor', () {
      expect(TimesTablesProblems.factorsFor(set), isNot(contains(1)));
      expect(TimesTablesProblems.factorsFor(set), isNot(contains(2)));
      expect(TimesTablesProblems.factorsFor(set), isNot(contains(10)));
      expect(TimesTablesProblems.factorsFor(set), isNot(contains(11)));
      expect(
        TimesTablesProblems.factorsFor(set),
        containsAll([3, 4, 5, 6, 7, 8, 9, 12]),
      );
    });

    test('generated pairs stay in the allowed range', () {
      final random = Random(7);
      TimesTableProblem? previous;
      for (var i = 0; i < 80; i++) {
        final problem = TimesTablesProblems.next(
          random,
          set: set,
          avoid: previous,
        );
        expect(TimesTablesProblems.isAllowedPair(set, problem.a, problem.b), isTrue);
        expect(problem.answer.equivalent(TimesRational(problem.a * problem.b, 1)), isTrue);
        expect(problem.a, isNot(11));
        expect(problem.b, isNot(11));
        previous = problem;
      }
    });

    test('sameFact treats order as the same multiplication', () {
      expect(
        TimesTableProblem.integer(7, 8).sameFact(TimesTableProblem.integer(8, 7)),
        isTrue,
      );
      expect(
        TimesTableProblem.integer(7, 8).sameFact(TimesTableProblem.integer(7, 9)),
        isFalse,
      );
    });

    test('skips mastered facts including swapped order', () {
      final random = Random(3);
      const mastered = {'int:7x8'};
      for (var i = 0; i < 60; i++) {
        final problem = TimesTablesProblems.next(
          random,
          set: set,
          masteredKeys: mastered,
        );
        expect(problem.canonicalKey, isNot('int:7x8'));
        expect(problem.sameFact(TimesTableProblem.integer(7, 8)), isFalse);
      }
    });

    test('falls back to allowed facts once every pair is mastered', () {
      final mastered = {
        for (final problem in TimesTablesProblems.allProblems(set))
          problem.canonicalKey,
      };
      final problem = TimesTablesProblems.next(
        Random(11),
        set: set,
        masteredKeys: mastered,
      );
      expect(TimesTablesProblems.isAllowedPair(set, problem.a, problem.b), isTrue);
    });
  });

  group('TimesTablesProblems simplify', () {
    test('shows an unreduced fraction and requires lowest terms', () {
      final random = Random(5);
      for (var i = 0; i < 40; i++) {
        final problem = TimesTablesProblems.next(
          random,
          set: TimesTablesSet.simplify,
        );
        expect(problem.kind, TimesTablesKind.simplify);
        expect(problem.left.numerator.gcd(problem.left.denominator), greaterThan(1));
        expect(problem.answer.isReduced, isTrue);
        expect(problem.accepts(problem.left), isFalse);
        expect(problem.accepts(problem.answer), isTrue);
      }
    });
  });

  group('TimesTablesProblems divide', () {
    test('divides fractions and keeps order distinct', () {
      final random = Random(4);
      for (var i = 0; i < 40; i++) {
        final problem = TimesTablesProblems.next(
          random,
          set: TimesTablesSet.divide,
        );
        expect(problem.kind, TimesTablesKind.divide);
        expect(problem.answer.equivalent(problem.left / problem.right), isTrue);
        expect(problem.answer.isReduced, isTrue);
      }
      final a = const TimesRational(2, 3);
      final b = const TimesRational(3, 4);
      expect(
        TimesTableProblem.divide(a, b).sameFact(TimesTableProblem.divide(b, a)),
        isFalse,
      );
    });
  });

  group('TimesTablesProblems multiply and simplify', () {
    test('product must be entered in lowest terms', () {
      final random = Random(5);
      for (var i = 0; i < 40; i++) {
        final problem = TimesTablesProblems.next(
          random,
          set: TimesTablesSet.multiplySimplify,
        );
        expect(problem.kind, TimesTablesKind.multiplySimplify);
        expect(problem.answer.equivalent(problem.left * problem.right), isTrue);
        expect(problem.accepts(problem.answer), isTrue);
        final unreduced = TimesRational(
          problem.answer.numerator * 2,
          problem.answer.denominator * 2,
        );
        expect(unreduced.equivalent(problem.answer), isTrue);
        expect(problem.accepts(unreduced), isFalse);
      }
    });

    test('swapped factors share mastery', () {
      final a = const TimesRational(2, 3);
      final b = const TimesRational(3, 4);
      expect(
        TimesTableProblem.multiplySimplify(a, b)
            .sameFact(TimesTableProblem.multiplySimplify(b, a)),
        isTrue,
      );
    });
  });

  group('TimesTablesProblems factorial division', () {
    test('uses nearby n! ÷ k! and keeps order distinct', () {
      final random = Random(9);
      for (var i = 0; i < 40; i++) {
        final problem = TimesTablesProblems.next(
          random,
          set: TimesTablesSet.factorials,
        );
        expect(problem.kind, TimesTablesKind.factorials);
        final n = problem.factorialN!;
        final k = problem.factorialK!;
        expect(n, isNot(k));
        expect((n - k).abs(), lessThanOrEqualTo(3));
        expect(
          problem.answer.equivalent(
            TimesRational(timesFactorial(n), timesFactorial(k)),
          ),
          isTrue,
        );
      }
      expect(
        TimesTableProblem.factorialDivision(6, 4)
            .sameFact(TimesTableProblem.factorialDivision(4, 6)),
        isFalse,
      );
    });
  });

  group('TimesWorkedSolution', () {
    test('simplifying 6/8 crosses a factor of 2', () {
      final worked = TimesWorkedSolution.fromProblem(
        TimesTableProblem.simplify(const TimesRational(6, 8)),
      );
      expect(worked.equation, '6/8');
      expect(worked.left!.numerator.original, 6);
      expect(worked.left!.numerator.remaining, 3);
      expect(worked.left!.denominator.remaining, 4);
      expect(worked.showsCancel, isTrue);
      expect(worked.result.equivalent(const TimesRational(3, 4)), isTrue);
    });

    test('2/3 × 3/4 crosses the 3s', () {
      final worked = TimesWorkedSolution.fromProblem(
        TimesTableProblem.multiplySimplify(
          const TimesRational(2, 3),
          const TimesRational(3, 4),
        ),
      );
      expect(worked.equation, '2/3 × 3/4');
      expect(worked.left!.denominator.original, 3);
      expect(worked.left!.denominator.remaining, 1);
      expect(worked.right!.numerator.original, 3);
      expect(worked.right!.numerator.remaining, 1);
      expect(worked.result.equivalent(const TimesRational(1, 2)), isTrue);
    });

    test('division rewrites as multiply by the reciprocal', () {
      final worked = TimesWorkedSolution.fromProblem(
        TimesTableProblem.divide(
          const TimesRational(2, 3),
          const TimesRational(3, 4),
        ),
      );
      expect(worked.equation, '2/3 ÷ 3/4');
      expect(worked.rewrite, '2/3 × 4/3');
      expect(worked.result.equivalent(const TimesRational(8, 9)), isTrue);
    });

    test('6! ÷ 4! strikes 4! and keeps 6×5', () {
      final worked = TimesWorkedSolution.fromProblem(
        TimesTableProblem.factorialDivision(6, 4),
      );
      expect(worked.equation, '6! ÷ 4!');
      expect(worked.factorialStruck, '4!');
      expect(worked.factorialFactors, '6×5');
      expect(worked.factorialInverted, isFalse);
      expect(worked.result.equivalent(const TimesRational(30, 1)), isTrue);
    });
  });
}
