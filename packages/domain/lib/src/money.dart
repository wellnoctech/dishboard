/// An amount of money held as a whole number of paise (1 rupee = 100 paise).
///
/// Floating point is never used for money. Every operation here is exact
/// integer arithmetic, and the few operations that must round say how.
final class Money implements Comparable<Money> {
  const Money(this.paise);

  /// Builds an amount from rupees and an optional paise part.
  const Money.fromRupees(int rupees, [int paise = 0])
    : paise = rupees * 100 + paise;

  static const Money zero = Money(0);

  /// The smaller of two amounts.
  static Money min(Money a, Money b) => a <= b ? a : b;

  final int paise;

  bool get isZero => paise == 0;
  bool get isNegative => paise < 0;

  Money operator +(Money other) => Money(paise + other.paise);

  Money operator -(Money other) => Money(paise - other.paise);

  Money operator -() => Money(-paise);

  /// Multiplies by a whole quantity, for example a line of 3 items.
  Money operator *(int quantity) => Money(paise * quantity);

  /// Takes a share of this amount given in basis points (1 percent = 100).
  ///
  /// The result is rounded to the nearest paisa, with exact halves rounded
  /// away from zero, so 5 percent of 99.90 rupees is 5.00 rupees.
  Money percentage(int basisPoints) =>
      Money(roundedDivision(paise * basisPoints, 10000));

  /// Splits this amount into [parts] shares that add up to exactly this
  /// amount. Leftover paise go one each to the first shares.
  List<Money> split(int parts) {
    if (parts < 1) {
      throw ArgumentError.value(parts, 'parts', 'must be at least 1');
    }
    final base = paise ~/ parts;
    final remainder = paise - base * parts;
    final step = remainder.sign;
    return [
      for (var i = 0; i < parts; i++)
        Money(base + (i < remainder.abs() ? step : 0)),
    ];
  }

  /// Divides this amount between shares in proportion to [weights], so the
  /// shares add up to exactly this amount. Leftover paise go one each to the
  /// first shares with a non-zero weight.
  List<Money> allocate(List<int> weights) {
    if (weights.isEmpty || weights.any((w) => w < 0)) {
      throw ArgumentError.value(weights, 'weights', 'need non-negative values');
    }
    final total = weights.fold<int>(0, (sum, w) => sum + w);
    if (total == 0) {
      throw ArgumentError.value(weights, 'weights', 'must not all be zero');
    }
    final absolute = paise.abs();
    final shares = [for (final w in weights) absolute * w ~/ total];
    var remainder = absolute - shares.fold<int>(0, (sum, s) => sum + s);
    for (var i = 0; remainder > 0; i = (i + 1) % weights.length) {
      if (weights[i] > 0) {
        shares[i]++;
        remainder--;
      }
    }
    return [for (final s in shares) Money(paise.sign * s)];
  }

  /// Formats with Indian digit grouping, for example ₹12,34,567.50.
  String format({String symbol = '₹'}) {
    final absolute = paise.abs();
    final rupees = _groupIndian(absolute ~/ 100);
    final fraction = (absolute % 100).toString().padLeft(2, '0');
    return '${isNegative ? '-' : ''}$symbol$rupees.$fraction';
  }

  @override
  int compareTo(Money other) => paise.compareTo(other.paise);

  bool operator <(Money other) => paise < other.paise;
  bool operator <=(Money other) => paise <= other.paise;
  bool operator >(Money other) => paise > other.paise;
  bool operator >=(Money other) => paise >= other.paise;

  @override
  bool operator ==(Object other) => other is Money && other.paise == paise;

  @override
  int get hashCode => paise.hashCode;

  @override
  String toString() => 'Money($paise paise)';
}

/// Divides [numerator] by [denominator] (positive) and rounds to the nearest
/// whole number, with exact halves rounded away from zero.
int roundedDivision(int numerator, int denominator) {
  final quotient = (numerator.abs() * 2 + denominator) ~/ (2 * denominator);
  return numerator < 0 ? -quotient : quotient;
}

String _groupIndian(int rupees) {
  final digits = rupees.toString();
  if (digits.length <= 3) return digits;
  final lastThree = digits.substring(digits.length - 3);
  var rest = digits.substring(0, digits.length - 3);
  final groups = <String>[];
  while (rest.length > 2) {
    groups.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) groups.insert(0, rest);
  return '${groups.join(',')},$lastThree';
}
