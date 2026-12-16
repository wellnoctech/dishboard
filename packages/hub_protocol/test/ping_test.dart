import 'dart:convert';

import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('PingRequest', () {
    test('survives a JSON round trip', () {
      const request = PingRequest(commandId: 'c-1', deviceName: 'Waiter 1');
      final wire = jsonEncode(request.toJson());
      final back = PingRequest.fromJson(
        jsonDecode(wire) as Map<String, Object?>,
      );
      expect(back.commandId, 'c-1');
      expect(back.deviceName, 'Waiter 1');
    });

    test('rejects a missing or empty field', () {
      expect(
        () => PingRequest.fromJson({'commandId': 'c-1'}),
        throwsFormatException,
      );
      expect(
        () => PingRequest.fromJson({'commandId': '', 'deviceName': 'x'}),
        throwsFormatException,
      );
    });
  });

  group('PingResponse', () {
    final response = PingResponse(
      commandId: 'c-1',
      hubName: 'Meelad counter',
      protocolVersion: hubProtocolVersion,
      serverTimeUtc: DateTime.utc(2027, 1, 4, 9, 30),
    );

    test('survives a JSON round trip', () {
      final wire = jsonEncode(response.toJson());
      final back = PingResponse.fromJson(
        jsonDecode(wire) as Map<String, Object?>,
      );
      expect(back.hubName, 'Meelad counter');
      expect(back.serverTimeUtc, DateTime.utc(2027, 1, 4, 9, 30));
      expect(back.isCompatible, isTrue);
    });

    test('flags a different protocol version as incompatible', () {
      final older = PingResponse(
        commandId: 'c-1',
        hubName: 'Old hub',
        protocolVersion: hubProtocolVersion + 1,
        serverTimeUtc: DateTime.utc(2027, 1, 4),
      );
      expect(older.isCompatible, isFalse);
    });

    test('a newer counter still serves phones inside its window', () {
      final newer = PingResponse(
        commandId: 'c-1',
        hubName: 'New hub',
        protocolVersion: hubProtocolVersion + 1,
        minPhoneProtocol: hubProtocolVersion,
        serverTimeUtc: DateTime.utc(2027, 1, 4),
      );
      expect(newer.isCompatible, isTrue);
      expect(newer.phoneNeedsUpdate, isFalse);
    });

    test('says when the phone app is too old', () {
      final strict = PingResponse(
        commandId: 'c-1',
        hubName: 'New hub',
        protocolVersion: hubProtocolVersion + 2,
        minPhoneProtocol: hubProtocolVersion + 1,
        serverTimeUtc: DateTime.utc(2027, 1, 4),
      );
      expect(strict.isCompatible, isFalse);
      expect(strict.phoneNeedsUpdate, isTrue);
    });

    test('rejects a time that is not UTC', () {
      final json = response.toJson()..['serverTimeUtc'] = '2027-01-04T09:30:00';
      expect(() => PingResponse.fromJson(json), throwsFormatException);
    });

    test('rejects a non-integer protocol version', () {
      final json = response.toJson()..['protocolVersion'] = '1';
      expect(() => PingResponse.fromJson(json), throwsFormatException);
    });
  });

  test('the hub uses an agreed service type and port', () {
    expect(hubServiceType, '_dishboard-hub._tcp');
    expect(defaultHubPort, 8787);
  });
}
