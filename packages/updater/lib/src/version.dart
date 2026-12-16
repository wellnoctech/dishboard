/// A release version like `1.4.2` (an optional `+build` is ignored for
/// ordering; the three numbers decide).
final class AppVersion implements Comparable<AppVersion> {
  const AppVersion(this.major, this.minor, this.patch);

  /// Parses `1.2.3`, `1.2.3+7` or `v1.2.3`. Throws [FormatException].
  factory AppVersion.parse(String text) {
    final m = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)(?:[+-].*)?$')
        .firstMatch(text.trim());
    if (m == null) throw FormatException('Not a version: "$text"');
    return AppVersion(
      int.parse(m.group(1)!),
      int.parse(m.group(2)!),
      int.parse(m.group(3)!),
    );
  }

  final int major;
  final int minor;
  final int patch;

  @override
  int compareTo(AppVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    return patch.compareTo(other.patch);
  }

  bool operator <(AppVersion o) => compareTo(o) < 0;
  bool operator >(AppVersion o) => compareTo(o) > 0;

  @override
  bool operator ==(Object other) =>
      other is AppVersion && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(major, minor, patch);

  @override
  String toString() => '$major.$minor.$patch';
}
