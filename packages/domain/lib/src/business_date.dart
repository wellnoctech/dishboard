/// The business day a moment belongs to, as `yyyy-MM-dd`.
///
/// Restaurants trade past midnight, so a day rolls over at [cutoverHour]
/// local time (default 4 am) and not at midnight. [utcOffsetMinutes] is the
/// restaurant's offset from UTC (India is +330).
String businessDateFor(
  DateTime moment, {
  int utcOffsetMinutes = 330,
  int cutoverHour = 4,
}) {
  final local = moment.toUtc().add(Duration(minutes: utcOffsetMinutes));
  final shifted = local.subtract(Duration(hours: cutoverHour));
  String two(int n) => n.toString().padLeft(2, '0');
  return '${shifted.year}-${two(shifted.month)}-${two(shifted.day)}';
}
