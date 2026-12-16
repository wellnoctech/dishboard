import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dishboard_updater/dishboard_updater.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

Map<String, Object?> manifest({
  String version = '0.2.0',
  String? min,
  String hash =
      '0000000000000000000000000000000000000000000000000000000000000000',
}) => {
  'version': version,
  'url': 'https://dl.example.com/DishBoard-Setup-$version.exe',
  'sha256': hash,
  'notes': 'Faster billing',
  'minSupported': ?min,
};

void main() {
  group('versions', () {
    test('compare by number, not text', () {
      expect(AppVersion.parse('0.10.0') > AppVersion.parse('0.9.9'), isTrue);
      expect(AppVersion.parse('1.0.0') > AppVersion.parse('0.99.99'), isTrue);
      expect(AppVersion.parse('v1.2.3+7'), AppVersion.parse('1.2.3'));
    });
    test('rejects nonsense', () {
      expect(() => AppVersion.parse('latest'), throwsFormatException);
    });
  });

  group('manifest', () {
    test('rejects a missing or malformed checksum', () {
      expect(
        () => UpdateManifest.fromJson(manifest(hash: 'abc')),
        throwsFormatException,
      );
      final bad = manifest()..remove('url');
      expect(() => UpdateManifest.fromJson(bad), throwsFormatException);
    });
  });

  group('checker', () {
    UpdateChecker checker(
      String current,
      http.Response Function(Uri) h, {
      int urls = 1,
    }) => UpdateChecker(
      urls: [
        for (var i = 0; i < urls; i++)
          Uri.parse('https://m$i.test/latest.json'),
      ],
      current: AppVersion.parse(current),
      client: MockClient((r) async => h(r.url)),
    );

    test('offers a newer version', () async {
      final u = await checker(
        '0.1.0',
        (_) => http.Response(jsonEncode(manifest()), 200),
      ).check();
      expect(u!.manifest.version.toString(), '0.2.0');
      expect(u.required, isFalse);
    });

    test('nothing when up to date or ahead', () async {
      final c = checker(
        '0.2.0',
        (_) => http.Response(jsonEncode(manifest()), 200),
      );
      expect(await c.check(), isNull);
      expect(c.lastError, isNull);
      final ahead = checker(
        '0.3.0',
        (_) => http.Response(jsonEncode(manifest()), 200),
      );
      expect(await ahead.check(), isNull);
    });

    test('marks the update required below minSupported', () async {
      final u = await checker(
        '0.1.0',
        (_) => http.Response(jsonEncode(manifest(min: '0.2.0')), 200),
      ).check();
      expect(u!.required, isTrue);
    });

    test('a dead address falls through to the next', () async {
      final u = await checker('0.1.0', (url) {
        return url.host == 'm0.test'
            ? http.Response('down', 503)
            : http.Response(jsonEncode(manifest()), 200);
      }, urls: 2).check();
      expect(u, isNotNull);
    });

    test('the newest of several addresses wins', () async {
      final u = await checker('0.1.0', (url) {
        return http.Response(
          jsonEncode(
            manifest(version: url.host == 'm0.test' ? '0.2.0' : '0.3.0'),
          ),
          200,
        );
      }, urls: 2).check();
      expect(u!.manifest.version.toString(), '0.3.0');
    });

    test('offline or garbage means no update and a reason', () async {
      final c = checker('0.1.0', (_) => http.Response('<html>', 200));
      expect(await c.check(), isNull);
      expect(c.lastError, isNotNull);
    });
  });

  group('downloader', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('upd'));
    tearDown(() => dir.deleteSync(recursive: true));

    final payload = utf8.encode('pretend installer bytes' * 1000);
    UpdateManifest m(String hash) =>
        UpdateManifest.fromJson(manifest(hash: hash));
    final good = sha256.convert(payload).toString();
    UpdateDownloader dl(http.Response Function(http.Request) h) =>
        UpdateDownloader(client: MockClient((r) async => h(r)));

    test('saves a file whose checksum matches', () async {
      final progress = <double?>[];
      final f = await dl((_) => http.Response.bytes(payload, 200))
          .download(m(good), dir, onProgress: progress.add);
      expect(f.readAsBytesSync(), payload);
      expect(f.path.endsWith('.exe'), isTrue);
      expect(progress.last, 1.0);
    });

    test('a wrong checksum deletes the file and throws', () async {
      await expectLater(
        dl((_) => http.Response.bytes(payload, 200)).download(m('1' * 64), dir),
        throwsA(isA<UpdateException>()),
      );
      expect(dir.listSync(), isEmpty);
    });

    test('a server error leaves nothing behind', () async {
      await expectLater(
        dl((_) => http.Response('no', 500)).download(m(good), dir),
        throwsA(isA<UpdateException>()),
      );
      expect(dir.listSync(), isEmpty);
    });

    test('plain http is refused', () async {
      final insecure = UpdateManifest.fromJson(
        manifest(hash: good)..['url'] = 'http://dl.example.com/x.exe',
      );
      await expectLater(
        UpdateDownloader(
          client: MockClient((_) async => http.Response('', 200)),
        ).download(insecure, dir),
        throwsA(isA<UpdateException>()),
      );
    });
  });
}
