/// Exact rational used by times-tables answers (integers or a/b).
class TimesRational {
  const TimesRational(this.numerator, this.denominator)
      : assert(denominator != 0, 'denominator must not be zero');

  final int numerator;
  final int denominator;

  static TimesRational? tryParse(String raw) {
    final text = raw.trim();
    if (text.isEmpty || text.endsWith('/') || text.startsWith('/')) {
      return null;
    }
    final slash = text.indexOf('/');
    if (slash < 0) {
      final n = int.tryParse(text);
      if (n == null) return null;
      return TimesRational(n, 1);
    }
    if (text.indexOf('/', slash + 1) >= 0) return null;
    final n = int.tryParse(text.substring(0, slash));
    final d = int.tryParse(text.substring(slash + 1));
    if (n == null || d == null || d == 0) return null;
    return TimesRational(n, d);
  }

  TimesRational get reduced {
    if (numerator == 0) return const TimesRational(0, 1);
    final g = numerator.gcd(denominator);
    var n = numerator ~/ g;
    var d = denominator ~/ g;
    if (d < 0) {
      n = -n;
      d = -d;
    }
    return TimesRational(n, d);
  }

  bool equivalent(TimesRational other) {
    final a = reduced;
    final b = other.reduced;
    return a.numerator == b.numerator && a.denominator == b.denominator;
  }

  TimesRational operator *(TimesRational other) => TimesRational(
        numerator * other.numerator,
        denominator * other.denominator,
      ).reduced;

  TimesRational operator /(TimesRational other) {
    if (other.numerator == 0) {
      throw ArgumentError('division by zero');
    }
    return TimesRational(
      numerator * other.denominator,
      denominator * other.numerator,
    ).reduced;
  }

  bool get isReduced {
    final r = reduced;
    return numerator == r.numerator && denominator == r.denominator;
  }

  /// Unreduced `n/d` (or `n` when d is 1).
  String get displayRaw {
    if (denominator == 1) return '$numerator';
    return '$numerator/$denominator';
  }

  String get token => reduced.displayRaw;

  String get display => token;
}

int timesFactorial(int n) {
  var result = 1;
  for (var i = 2; i <= n; i++) {
    result *= i;
  }
  return result;
}
