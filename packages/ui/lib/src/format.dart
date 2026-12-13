import 'package:dishboard_domain/dishboard_domain.dart';

/// Rupees with Indian grouping, from integer paise: `₹1,234.50`.
String rupees(int paise) => Money(paise).format();

/// Rupees without the fraction when it is zero: `₹180`.
String rupeesShort(int paise) => paise % 100 == 0
    ? Money(paise).format().replaceAll('.00', '')
    : rupees(paise);

/// `h:mm am` for a UTC time, shown in the restaurant's local time (+5:30).
String clockTime(DateTime utc, {int offsetMinutes = 330}) {
  final l = utc.toUtc().add(Duration(minutes: offsetMinutes));
  final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
  final m = l.minute.toString().padLeft(2, '0');
  return '$h:$m ${l.hour < 12 ? 'am' : 'pm'}';
}
