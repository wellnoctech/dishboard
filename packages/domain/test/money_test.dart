import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:test/test.dart';

void main() {
  allocateTests();
  group('construction', () {
    test('fromRupees combines rupees and paise', () {
      expect(const Money.fromRupees(12, 50).paise, 1250);
      expect(const Money.fromRupees(0, 5).paise, 5);
    });

    test('zero is zero', () {
      expect(Money.zero.isZero, isTrue);
      expect(Money.zero, const Money(0));
    });
  });

  group('arithmetic', () {
    test('adds, subtracts and negates exactly', () {
      const a = Money(1999);
      const b = Money(1);
      expect(a + b, const Money(2000));
      expect(a - b, const Money(1998));
      expect(-a, const Money(-1999));
    });

    test('multiplies by a quantity', () {
      expect(const Money(4500) * 3, const Money(13500));
    });

    test('compares', () {
      expect(const Money(100) < const Money(101), isTrue);
      expect(const Money(100) >= const Money(100), isTrue);
      expect(const Money(-1).isNegative, isTrue);
      final sorted = [const Money(300), const Money(100), const Money(200)]
        ..sort();
      expect(sorted, [const Money(100), const Money(200), const Money(300)]);
    });

    test('has no floating point drift over many small additions', () {
      var total = Money.zero;
      for (var i = 0; i < 1000; i++) {
        total += const Money(10); // 10 paise a thousand times
      }
      expect(total, const Money.fromRupees(100));
    });
  });

  group('percentage', () {
    test('computes a plain percentage', () {
      // 18 percent of 1,000.00 rupees
      expect(
        const Money.fromRupees(1000).percentage(1800),
        const Money.fromRupees(180),
      );
    });

    test('rounds exact halves away from zero', () {
      // 5 percent of 99.90 rupees is 4.995 rupees
      expect(const Money(9990).percentage(500), const Money(500));
      expect(const Money(-9990).percentage(500), const Money(-500));
    });

    test('rounds to the nearest paisa below the half', () {
      // 2.5 percent of 1.01 rupees is 2.525 paise, which rounds to 3
      expect(const Money(101).percentage(250), const Money(3));
      // 2.5 percent of 0.99 rupees is 2.475 paise, which rounds to 2
      expect(const Money(99).percentage(250), const Money(2));
    });

    test('zero percent and zero amount give zero', () {
      expect(const Money(12345).percentage(0), Money.zero);
      expect(Money.zero.percentage(1800), Money.zero);
    });
  });

  group('split', () {
    test('shares add up to exactly the original amount', () {
      for (final paise in [1, 7, 100, 9999, 123457]) {
        for (var parts = 1; parts <= 9; parts++) {
          final shares = Money(paise).split(parts);
          expect(shares, hasLength(parts));
          expect(
            shares.fold(Money.zero, (sum, m) => sum + m),
            Money(paise),
            reason: '$paise split into $parts',
          );
        }
      }
    });

    test('puts leftover paise on the first shares', () {
      expect(const Money(100).split(3), [
        const Money(34),
        const Money(33),
        const Money(33),
      ]);
    });

    test('shares differ by at most one paisa', () {
      final shares = const Money(1001).split(7);
      final lowest = shares.reduce((a, b) => a < b ? a : b);
      final highest = shares.reduce((a, b) => a > b ? a : b);
      expect((highest - lowest).paise, lessThanOrEqualTo(1));
    });

    test('handles negative amounts', () {
      final shares = const Money(-100).split(3);
      expect(shares.fold(Money.zero, (sum, m) => sum + m), const Money(-100));
      expect(shares, [const Money(-34), const Money(-33), const Money(-33)]);
    });

    test('rejects fewer than one part', () {
      expect(() => const Money(100).split(0), throwsArgumentError);
    });
  });

  group('format', () {
    test('uses Indian digit grouping', () {
      expect(const Money(0).format(), '₹0.00');
      expect(const Money(5).format(), '₹0.05');
      expect(const Money(99900).format(), '₹999.00');
      expect(const Money(123450).format(), '₹1,234.50');
      expect(const Money(12345050).format(), '₹1,23,450.50');
      expect(const Money(123456750).format(), '₹12,34,567.50');
    });

    test('shows a minus sign before the symbol', () {
      expect(const Money(-123450).format(), '-₹1,234.50');
    });

    test('accepts another symbol', () {
      expect(const Money(1000).format(symbol: 'Rs.'), 'Rs.10.00');
    });
  });
}

void allocateTests() {
  group('allocate', () {
    test('splits by weight and sums exactly', () {
      final shares = const Money(1000).allocate([1, 1, 2]);
      expect(shares, [const Money(250), const Money(250), const Money(500)]);
    });

    test('remainder goes to first weighted shares', () {
      final shares = const Money(100).allocate([1, 1, 1]);
      expect(shares.fold(Money.zero, (s, m) => s + m), const Money(100));
    });

    test('zero weight gets nothing', () {
      expect(const Money(7).allocate([0, 1]), [Money.zero, const Money(7)]);
    });

    test('rejects bad weights', () {
      expect(() => const Money(1).allocate([]), throwsArgumentError);
      expect(() => const Money(1).allocate([0, 0]), throwsArgumentError);
      expect(() => const Money(1).allocate([-1, 2]), throwsArgumentError);
    });
  });
}
