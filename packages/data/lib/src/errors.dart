/// A business rule was broken, for example editing a paid order. The message
/// is safe to show to staff.
class RuleViolation implements Exception {
  RuleViolation(this.message);
  final String message;

  @override
  String toString() => message;
}
