import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:test/test.dart';

PricedLine line(int rupees, int qty, [int rate = 0]) => PricedLine(
  unitPrice: Money.fromRupees(rupees),
  quantity: qty,
  taxRateBp: rate,
);

void main() {
  group('no tax', () {
    test('sums lines', () {
      final t = computeTotals(lines: [line(100, 2), line(50, 1)]);
      expect(t.subtotal, const Money.fromRupees(250));
      expect(t.grandTotal, const Money.fromRupees(250));
      expect(t.taxLines, isEmpty);
      expect(t.roundOff, Money.zero);
    });

    test('empty order totals zero', () {
      final t = computeTotals(lines: []);
      expect(t.grandTotal, Money.zero);
    });

    test('ignores line tax rates when mode is none', () {
      final t = computeTotals(lines: [line(100, 1, 500)]);
      expect(t.taxTotal, Money.zero);
      expect(t.grandTotal, const Money.fromRupees(100));
    });
  });

  group('exclusive tax', () {
    test('adds tax on top per rate', () {
      final t = computeTotals(
        lines: [line(100, 1, 500), line(200, 1, 1800)],
        taxMode: TaxMode.exclusive,
      );
      expect(t.taxLines.map((l) => l.rateBp), [500, 1800]);
      expect(t.taxLines[0].tax, const Money.fromRupees(5));
      expect(t.taxLines[1].tax, const Money.fromRupees(36));
      expect(t.grandTotal, const Money.fromRupees(341));
    });

    test('cgst and sgst add back to the tax', () {
      final t = computeTotals(
        lines: [line(101, 1, 500)],
        taxMode: TaxMode.exclusive,
        roundToRupee: false,
      );
      final l = t.taxLines.single;
      expect(l.cgst + l.sgst, l.tax);
    });
  });

  group('inclusive tax', () {
    test('carves tax out without changing the total', () {
      final t = computeTotals(
        lines: [line(105, 1, 500)],
        taxMode: TaxMode.inclusive,
      );
      expect(t.grandTotal, const Money.fromRupees(105));
      expect(t.taxLines.single.taxable, const Money.fromRupees(100));
      expect(t.taxLines.single.tax, const Money.fromRupees(5));
    });
  });

  group('discount', () {
    test('percentage discount reduces total', () {
      final t = computeTotals(
        lines: [line(100, 2)],
        discount: const OrderDiscount.percent(1000),
      );
      expect(t.discount, const Money.fromRupees(20));
      expect(t.grandTotal, const Money.fromRupees(180));
    });

    test('flat discount cannot exceed subtotal', () {
      final t = computeTotals(
        lines: [line(100, 1)],
        discount: const OrderDiscount.flat(Money.fromRupees(500)),
      );
      expect(t.discount, const Money.fromRupees(100));
      expect(t.grandTotal, Money.zero);
    });

    test('negative flat discount is ignored', () {
      final t = computeTotals(
        lines: [line(100, 1)],
        discount: const OrderDiscount.flat(Money(-500)),
      );
      expect(t.discount, Money.zero);
    });

    test('tax is worked out after the discount', () {
      final t = computeTotals(
        lines: [line(100, 1, 500), line(100, 1, 1800)],
        discount: const OrderDiscount.percent(5000),
        taxMode: TaxMode.exclusive,
      );
      expect(t.taxLines[0].taxable, const Money.fromRupees(50));
      expect(t.taxLines[1].taxable, const Money.fromRupees(50));
      expect(t.grandTotal, const Money.fromRupees(112));
    });
  });

  group('charges', () {
    test('service charge is a percentage after discount', () {
      final t = computeTotals(
        lines: [line(200, 1)],
        charges: [const Charge.percent('Service', 1000)],
      );
      expect(t.charges.single.amount, const Money.fromRupees(20));
      expect(t.grandTotal, const Money.fromRupees(220));
    });

    test('taxed charge adds tax', () {
      final t = computeTotals(
        lines: [line(100, 1)],
        charges: [
          const Charge.flat('Packing', Money.fromRupees(10), taxRateBp: 1800),
        ],
        taxMode: TaxMode.exclusive,
        roundToRupee: false,
      );
      expect(t.taxTotal, const Money(180));
      expect(t.grandTotal, const Money(11180));
    });
  });

  group('round off', () {
    test('rounds to nearest rupee and records the difference', () {
      final t = computeTotals(
        lines: [const PricedLine(unitPrice: Money(10049), quantity: 1)],
      );
      expect(t.grandTotal, const Money.fromRupees(100));
      expect(t.roundOff, const Money(-49));
    });

    test('rounds half up', () {
      final t = computeTotals(
        lines: [const PricedLine(unitPrice: Money(10050), quantity: 1)],
      );
      expect(t.grandTotal, const Money.fromRupees(101));
    });

    test('can be turned off', () {
      final t = computeTotals(
        lines: [const PricedLine(unitPrice: Money(10049), quantity: 1)],
        roundToRupee: false,
      );
      expect(t.grandTotal, const Money(10049));
      expect(t.roundOff, Money.zero);
    });
  });

  test('grand total always equals the parts', () {
    for (var seed = 1; seed < 200; seed++) {
      final lines = [
        PricedLine(
          unitPrice: Money(seed * 37 % 9000 + 1),
          quantity: seed % 5 + 1,
          taxRateBp: [0, 500, 1200, 1800][seed % 4],
        ),
        PricedLine(
          unitPrice: Money(seed * 91 % 7000 + 1),
          quantity: seed % 3 + 1,
          taxRateBp: [0, 500, 1800][seed % 3],
        ),
      ];
      final t = computeTotals(
        lines: lines,
        discount: OrderDiscount.percent(seed % 30 * 100),
        charges: const [Charge.percent('Service', 500, taxRateBp: 500)],
        taxMode: TaxMode.exclusive,
      );
      final expected =
          t.subtotal - t.discount + t.chargesTotal + t.taxTotal + t.roundOff;
      expect(t.grandTotal, expected, reason: 'seed $seed');
    }
  });
}
