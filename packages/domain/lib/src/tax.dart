import 'money.dart';

/// How tax relates to the prices on the menu.
enum TaxMode {
  /// No tax at all (restaurant not registered for GST yet).
  none,

  /// Menu prices exclude tax; tax is added on top.
  exclusive,

  /// Menu prices already include tax; tax is carved out of them.
  inclusive,
}

/// Tax collected at one rate, as shown on the bill.
final class TaxLine {
  const TaxLine({
    required this.rateBp,
    required this.taxable,
    required this.tax,
  });

  /// Rate in basis points (5 percent = 500).
  final int rateBp;
  final Money taxable;
  final Money tax;

  /// Central and state halves of the tax. The odd paisa goes to central.
  Money get cgst => tax.split(2)[0];
  Money get sgst => tax.split(2)[1];

  @override
  bool operator ==(Object other) =>
      other is TaxLine &&
      other.rateBp == rateBp &&
      other.taxable == taxable &&
      other.tax == tax;

  @override
  int get hashCode => Object.hash(rateBp, taxable, tax);

  @override
  String toString() => 'TaxLine($rateBp bp, $taxable, $tax)';
}

/// Tax of [net] at [rateBp] under [mode], plus the amount of [net] that is the
/// taxable value. For inclusive prices the tax is carved out of [net].
({Money taxable, Money tax}) taxOn(Money net, int rateBp, TaxMode mode) {
  switch (mode) {
    case TaxMode.none:
      return (taxable: net, tax: Money.zero);
    case TaxMode.exclusive:
      return (taxable: net, tax: net.percentage(rateBp));
    case TaxMode.inclusive:
      final base = Money(roundedDivision(net.paise * 10000, 10000 + rateBp));
      return (taxable: base, tax: net - base);
  }
}
