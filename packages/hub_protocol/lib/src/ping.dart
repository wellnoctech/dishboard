/// Version of the phone-to-hub protocol. Bump it when a message changes in a
/// way an older app cannot read.
const int hubProtocolVersion = 1;

/// The oldest phone protocol this hub still serves. Raise it only when an
/// old phone app can no longer work; phones from the app stores update days
/// after the counter, so keep it as low as is safe.
const int minPhoneProtocolVersion = 1;

/// The oldest hub protocol this phone app can talk to.
const int minHubProtocolVersion = 1;

/// The mDNS service type the hub announces so phones can find it on the WiFi.
const String hubServiceType = '_dishboard-hub._tcp';

/// The port the hub listens on unless the owner changes it.
const int defaultHubPort = 8787;

/// A phone asks the hub whether it is there and speaks the same protocol.
///
/// [commandId] is an idempotency key: the hub treats a repeated id as the
/// same command, so a retry over weak WiFi never has an effect twice.
final class PingRequest {
  const PingRequest({required this.commandId, required this.deviceName});

  factory PingRequest.fromJson(Map<String, Object?> json) {
    return PingRequest(
      commandId: _string(json, 'commandId'),
      deviceName: _string(json, 'deviceName'),
    );
  }

  final String commandId;
  final String deviceName;

  Map<String, Object?> toJson() => {
    'commandId': commandId,
    'deviceName': deviceName,
  };
}

/// The hub's answer to a [PingRequest].
final class PingResponse {
  const PingResponse({
    required this.commandId,
    required this.hubName,
    required this.protocolVersion,
    required this.serverTimeUtc,
    this.minPhoneProtocol,
  });

  factory PingResponse.fromJson(Map<String, Object?> json) {
    final time = DateTime.tryParse(_string(json, 'serverTimeUtc'));
    if (time == null || !time.isUtc) {
      throw const FormatException('serverTimeUtc must be a UTC timestamp');
    }
    final version = json['protocolVersion'];
    if (version is! int) {
      throw const FormatException('protocolVersion must be an integer');
    }
    return PingResponse(
      commandId: _string(json, 'commandId'),
      hubName: _string(json, 'hubName'),
      protocolVersion: version,
      serverTimeUtc: time,
      minPhoneProtocol: json['minPhoneProtocol'] as int?,
    );
  }

  final String commandId;
  final String hubName;
  final int protocolVersion;
  final DateTime serverTimeUtc;

  /// The oldest phone protocol the hub accepts. Older hubs do not say, and
  /// then only their own version works.
  final int? minPhoneProtocol;

  /// Whether this phone can talk to the hub that sent the response. A newer
  /// counter keeps serving older phones within its window, so a store review
  /// delay never stops a restaurant from taking orders.
  bool get isCompatible =>
      hubProtocolVersion >= (minPhoneProtocol ?? protocolVersion) &&
      protocolVersion >= minHubProtocolVersion;

  /// True when the phone is too old and its app must be updated.
  bool get phoneNeedsUpdate =>
      hubProtocolVersion < (minPhoneProtocol ?? protocolVersion);

  /// True when the counter is too old for this phone app.
  bool get counterNeedsUpdate => protocolVersion < minHubProtocolVersion;

  Map<String, Object?> toJson() => {
    'commandId': commandId,
    'hubName': hubName,
    'protocolVersion': protocolVersion,
    'serverTimeUtc': serverTimeUtc.toIso8601String(),
    if (minPhoneProtocol != null) 'minPhoneProtocol': minPhoneProtocol,
  };
}

String _string(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! String || value.isEmpty) {
    throw FormatException('$key must be a non-empty string');
  }
  return value;
}
