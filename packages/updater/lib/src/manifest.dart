import 'version.dart';

/// What `latest.json` says about the newest release.
final class UpdateManifest {
  const UpdateManifest({
    required this.version,
    required this.url,
    required this.sha256,
    this.notes = '',
    this.minSupported,
    this.published,
  });

  /// Throws [FormatException] when a required field is missing or wrong, so a
  /// broken manifest is ignored rather than half-applied.
  factory UpdateManifest.fromJson(Map<String, Object?> json) {
    String need(String key) {
      final v = json[key];
      if (v is! String || v.trim().isEmpty) {
        throw FormatException('latest.json is missing "$key"');
      }
      return v.trim();
    }

    final hash = need('sha256').toLowerCase();
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) {
      throw const FormatException('latest.json has a bad sha256');
    }
    final min = json['minSupported'];
    return UpdateManifest(
      version: AppVersion.parse(need('version')),
      url: Uri.parse(need('url')),
      sha256: hash,
      notes: (json['notes'] as String?) ?? '',
      minSupported: min is String && min.isNotEmpty
          ? AppVersion.parse(min)
          : null,
      published: json['published'] as String?,
    );
  }

  final AppVersion version;
  final Uri url;

  /// Lower-case hex SHA-256 of the installer.
  final String sha256;
  final String notes;

  /// Versions older than this must update before they are used again.
  final AppVersion? minSupported;
  final String? published;
}
