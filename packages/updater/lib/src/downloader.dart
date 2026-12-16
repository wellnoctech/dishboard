import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'manifest.dart';

/// The download was damaged or tampered with, or the connection dropped.
class UpdateException implements Exception {
  UpdateException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Downloads an installer and checks it against the manifest's SHA-256
/// before anyone can run it.
class UpdateDownloader {
  UpdateDownloader({http.Client? client, this.allowInsecure = false})
    : _client = client ?? http.Client();

  final http.Client _client;

  /// Tests only: allow plain http.
  final bool allowInsecure;

  /// Saves the installer into [dir] and returns it. [onProgress] gets 0..1
  /// (or null progress when the size is unknown). A file that fails the check
  /// is deleted, never returned.
  Future<File> download(
    UpdateManifest m,
    Directory dir, {
    void Function(double?)? onProgress,
  }) async {
    if (m.url.scheme != 'https' && !allowInsecure) {
      throw UpdateException('The update must be downloaded over https.');
    }
    dir.createSync(recursive: true);
    final name = m.url.pathSegments.isEmpty
        ? 'DishBoard-Setup-${m.version}.exe'
        : m.url.pathSegments.last;
    final file = File('${dir.path}/$name');
    final part = File('${file.path}.part');
    if (part.existsSync()) part.deleteSync();

    final sink = part.openWrite();
    final digest = _DigestSink();
    final hasher = sha256.startChunkedConversion(digest);
    try {
      final res = await _client.send(http.Request('GET', m.url));
      if (res.statusCode != 200) {
        throw UpdateException('The update server answered ${res.statusCode}.');
      }
      final total = res.contentLength;
      var got = 0;
      await for (final chunk in res.stream) {
        sink.add(chunk);
        hasher.add(chunk);
        got += chunk.length;
        onProgress?.call(total == null || total == 0 ? null : got / total);
      }
      await sink.close();
      hasher.close();
    } on UpdateException {
      await sink.close();
      if (part.existsSync()) part.deleteSync();
      rethrow;
    } on Object {
      await sink.close();
      if (part.existsSync()) part.deleteSync();
      throw UpdateException('The download was interrupted. Try again.');
    }

    if (digest.value.toString() != m.sha256) {
      part.deleteSync();
      throw UpdateException(
        'The downloaded update did not match its checksum, so it was deleted. '
        'Try again; if it keeps failing, contact support.',
      );
    }
    if (file.existsSync()) file.deleteSync();
    return part.renameSync(file.path);
  }
}

class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}
