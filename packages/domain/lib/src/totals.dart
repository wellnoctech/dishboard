import 'money.dart';
import 'tax.dart';

/// One line on an order, with the price frozen at the moment it was added.
final class PricedLine {
  const PricedLine({
    required this.unitPrice,
    required this.quantity,
    this.taxRateBp = 0,
  });

  final Money unitPrice;
  final int quantity;
  final int taxRateBp;

  Money get gross => unitPrice * quantity;
}

/// A discount on the whole order: a percentage or a fixed amount, not both.
final class OrderDiscount {
  const OrderDiscount.percent(int basisPoints)
    : percentBp = basisPoints,
      amount = null;
  const OrderDiscount.flat(Money this.amount) : percentBp = null;
  static const OrderDiscount none = OrderDiscount.flat(Money.zero);

  final int? percentBp;
  final Money? amount;

  Money on(Money subtotal) {
    final raw = percentBp != null ? subtotal.percentage(percentBp!) : amount!;
    return Money.min(raw.isNegative ? Money.zero : raw, subtotal);
  }
}

/// An extra charge such as service charge or packing.
final class Charge {
  const Charge.percent(this.name, int basisPoints, {this.taxRateBp = 0})
    : percentBp = basisPoints,
      flat = null;
  const Charge.flat(this.name, Money this.flat, {this.taxRateBp = 0})
    : percentBp = null;

  final String name;
  final int? percentBp;
  final Money? flat;
  final int taxRateBp;

  Money on(Money afterDiscount) =>
      percentBp != null ? afterDiscount.percentage(percentBp!) : flat!;
}

/// A charge with its computed amount.
final class AppliedCharge {
  const AppliedCharge(this.name, this.amount);
  final String name;
  final Money amount;
}

/// Everything printed in the bottom half of a bill. Kept itemised so tax can
/// be switched on without changing stored data.
final class Totals {
  const Totals({
    required this.subtotal,
    required this.discount,
    required this.charges,
    required this.taxLines,
    required this.taxTotal,
    required this.roundOff,
    required this.grandTotal,
    required this.taxMode,
  });

  final Money subtotal;
  final Money discount;
  final List<AppliedCharge> charges;
  final List<TaxLine> taxLines;
  final Money taxTotal;
  final Money roundOff;
  final Money grandTotal;
  final TaxMode taxMode;

  Money get chargesTotal =>
      charges.fold(Money.zero, (sum, c) => sum + c.amount);
}

/// Computes bill totals.
///
/// The discount is shared across lines in proportion to their value so tax is
/// worked out on what the customer actually pays for. Charges are taxed at
/// their own rate. With [roundToRupee] the grand total is rounded to the
/// nearest rupee and the difference is shown as [Totals.roundOff].
Totals computeTotals({
  required List<PricedLine> lines,
  OrderDiscount discount = OrderDiscount.none,
  List<Charge> charges = const [],
  TaxMode taxMode = TaxMode.none,
  bool roundToRupee = true,
}) {
  final subtotal = lines.fold(Money.zero, (sum, l) => sum + l.gross);
  final discountAmount = discount.on(subtotal);

  final nets = <Money>[];
  if (lines.isEmpty || discountAmount.isZero) {
    nets.addAll(lines.map((l) => l.gross));
  } else {
    final shares = discountAmount.allocate([
      for (final l in lines) l.gross.paise,
    ]);
    for (var i = 0; i < lines.length; i++) {
      nets.add(lines[i].gross - shares[i]);
    }
  }
  final afterDiscount = subtotal - discountAmount;

  final applied = [
    for (final c in charges) AppliedCharge(c.name, c.on(afterDiscount)),
  ];

  // Tax groups by rate, in ascending rate order.
  final taxable = <int, Money>{};
  final taxes = <int, Money>{};
  void add(Money net, int rateBp) {
    final t = taxOn(net, rateBp, taxMode);
    taxable[rateBp] = (taxable[rateBp] ?? Money.zero) + t.taxable;
    taxes[rateBp] = (taxes[rateBp] ?? Money.zero) + t.tax;
  }

  for (var i = 0; i < lines.length; i++) {
    add(nets[i], lines[i].taxRateBp);
  }
  for (var i = 0; i < charges.length; i++) {
    add(applied[i].amount, charges[i].taxRateBp);
  }

  final rates = taxable.keys.toList()..sort();
  final taxLines = [
    for (final r in rates)
      if (taxMode != TaxMode.none && r > 0)
        TaxLine(rateBp: r, taxable: taxable[r]!, tax: taxes[r]!),
  ];
  final taxTotal = taxLines.fold(Money.zero, (sum, t) => sum + t.tax);

  final chargesTotal = applied.fold(Money.zero, (sum, c) => sum + c.amount);
  var grand = afterDiscount + chargesTotal;
  if (taxMode == TaxMode.exclusive) grand += taxTotal;

  var roundOff = Money.zero;
  if (roundToRupee) {
    roundOff = Money(roundedDivision(grand.paise, 100) * 100 - grand.paise);
    grand += roundOff;
  }

  return Totals(
    subtotal: subtotal,
    discount: discountAmount,
    charges: applied,
    taxLines: taxLines,
    taxTotal: taxTotal,
    roundOff: roundOff,
    grandTotal: grand,
    taxMode: taxMode,
  );
}
