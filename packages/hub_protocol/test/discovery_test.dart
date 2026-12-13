import 'dart:io';

import 'package:dishboard_hub_protocol/discovery.dart';
import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('PairingPayload', () {
    test('round trips through text', () {
      const p = PairingPayload(
        host: '192.168.1.20',
        port: 8787,
        code: '123456',
      );
      final back = PairingPayload.parse(p.toString());
      expect(back.host, '192.168.1.20');
      expect(back.port, 8787);
      expect(back.code, '123456');
    });

    test('rejects anything that is not a pairing code', () {
      for (final bad in [
        '',
        'hello',
        'https://example.com/?host=a&port=1&code=2',
        'dishboard://pair?host=a&port=abc&code=2',
        'dishboard://pair?host=a&port=99999&code=2',
        'dishboard://pair?port=1&code=2',
        'dishboard://other?host=a&port=1&code=2',
      ]) {
        expect(
          () => PairingPayload.parse(bad),
          throwsFormatException,
          reason: bad,
        );
      }
    });
  });

  group('discovery', () {
    test('a phone finds a hub that answers the probe', () async {
      final responder = await DiscoveryResponder.start(
        hubName: 'Meelad counter',
        hubPort: 8787,
        port: 0,
        bindAddress: InternetAddress.loopbackIPv4,
      );
      final hubs = await discoverHubs(
        timeout: const Duration(milliseconds: 600),
        port: responder.port,
        target: InternetAddress.loopbackIPv4,
      );
      responder.stop();
      expect(hubs, hasLength(1));
      expect(hubs.single.name, 'Meelad counter');
      expect(hubs.single.port, 8787);
      expect(hubs.single.host, '127.0.0.1');
    });

    test('finds nothing when no hub is listening', () async {
      final hubs = await discoverHubs(
        timeout: const Duration(milliseconds: 300),
        port: 9,
        target: InternetAddress.loopbackIPv4,
      );
      expect(hubs, isEmpty);
    });
  });
}
