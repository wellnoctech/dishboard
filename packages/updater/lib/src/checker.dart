import 'dart:convert';

import 'package:http/http.dart' as http;

import 'manifest.dart';
import 'version.dart';

/// A newer release the owner can install.
final class AvailableUpdate {
  const AvailableUpdate(this.manifest, {required this.required});
  final UpdateManifest manifest;

  /// The running version is below `minSupported`.
  final bool required;
}

/// Looks for a newer release. Tries each manifest address in turn, so the
/// website can be added later without reinstalling, and a dead address never
/// blocks the others. Never throws: no update is the safe answer.
class UpdateChecker {
  UpdateChecker({
    required this.urls,
    required this.current,
    http.Client? client,
    this.timeout = const Duration(seconds: 10),
  }) : _client = client ?? http.Client();

  final List<Uri> urls;
  final AppVersion current;
  final http.Client _client;
  final Duration timeout;

  /// Why the last check found nothing, for the screen. Null when it worked.
  String? lastError;

  Future<AvailableUpdate?> check() async {
    lastError = null;
    UpdateManifest? best;
    var reached = false;
    for (final url in urls) {
      try {
        final r = await _client.get(url).timeout(timeout);
        if (r.statusCode != 200) continue;
        final m = UpdateManifest.fromJson(
          jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, Object?>,
        );
        reached = true;
        if (best == null || m.version > best.version) best = m;
      } on Object {
        continue; // try the next address
      }
    }
    if (!reached) {
      lastError = 'Could not reach the update server.';
      return null;
    }
    if (best == null || !(best.version > current)) return null;
    final min = best.minSupported;
    return AvailableUpdate(best, required: min != null && current < min);
  }
}
