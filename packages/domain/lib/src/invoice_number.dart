/// The Indian financial year (April to March) a date falls in, as the
/// two-digit pair used on invoices, e.g. 2026-27 for 10 Jan 2027.
String financialYearLabel(DateTime date) {
  final startYear = date.month >= 4 ? date.year : date.year - 1;
  final endYear = startYear + 1;
  String two(int y) => (y % 100).toString().padLeft(2, '0');
  return '${two(startYear)}-${two(endYear)}';
}

/// First day of the financial year containing [date].
DateTime financialYearStart(DateTime date) =>
    DateTime(date.month >= 4 ? date.year : date.year - 1, 4, 1);

/// Formats a gap-free invoice number, e.g. `MLD/26-27/000042`.
///
/// GST rules limit an invoice number to 16 characters, so the prefix is
/// capped and the sequence is padded to six digits.
String formatInvoiceNumber({
  required String prefix,
  required DateTime date,
  required int sequence,
}) {
  if (sequence < 1) {
    throw ArgumentError.value(sequence, 'sequence', 'must be at least 1');
  }
  final safePrefix = prefix.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
  final p = safePrefix.length > 3 ? safePrefix.substring(0, 3) : safePrefix;
  final number =
      '$p/${financialYearLabel(date)}/${sequence.toString().padLeft(6, '0')}';
  return number;
}
