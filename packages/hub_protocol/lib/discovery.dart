/// Finding the counter on the local network without typing an address.
///
/// The hub answers a UDP broadcast with its name and port. This works on any
/// ordinary WiFi router and does not depend on mDNS, which some routers and
/// phones block.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'src/ping.dart';

const int discoveryPort = 8788;
const String _probe = 'DISHBOARD_DISCOVER_V1';

/// A hub that answered a discovery broadcast.
final class DiscoveredHub {
  const DiscoveredHub(this.name, this.host, this.port);
  final String name;
  final String host;
  final int port;

  @override
  String toString() => '$name at $host:$port';
}

/// Runs on the counter: answers discovery broadcasts.
class DiscoveryResponder {
  DiscoveryResponder._(this._socket);
  final RawDatagramSocket _socket;

  int get port => _socket.port;

  static Future<DiscoveryResponder> start({
    required String hubName,
    required int hubPort,
    int port = discoveryPort,
    Object bindAddress = '0.0.0.0',
  }) async {
    final address = bindAddress is InternetAddress
        ? bindAddress
        : InternetAddress(bindAddress as String);
    final socket = await RawDatagramSocket.bind(
      address,
      port,
      reuseAddress: true,
      reusePort: !Platform.isWindows,
    );
    socket.broadcastEnabled = true;
    final reply = utf8.encode(
      jsonEncode({
        'app': 'dishboard',
        'name': hubName,
        'port': hubPort,
        'protocol': hubProtocolVersion,
      }),
    );
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final d = socket.receive();
      if (d == null) return;
      if (utf8.decode(d.data, allowMalformed: true).trim() == _probe) {
        socket.send(reply, d.address, d.port);
      }
    });
    return DiscoveryResponder._(socket);
  }

  void stop() => _socket.close();
}

/// Runs on the phone: broadcasts a probe and collects answers for [timeout].
Future<List<DiscoveredHub>> discoverHubs({
  Duration timeout = const Duration(seconds: 2),
  int port = discoveryPort,
  InternetAddress? target,
}) async {
  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  socket.broadcastEnabled = true;
  final found = <String, DiscoveredHub>{};
  final sub = socket.listen((event) {
    if (event != RawSocketEvent.read) return;
    final d = socket.receive();
    if (d == null) return;
    try {
      final m = jsonDecode(utf8.decode(d.data)) as Map<String, Object?>;
      if (m['app'] != 'dishboard' || m['protocol'] != hubProtocolVersion) {
        return;
      }
      final hub = DiscoveredHub(
        m['name'] as String,
        d.address.address,
        m['port'] as int,
      );
      found['${hub.host}:${hub.port}'] = hub;
    } catch (_) {
      // not ours
    }
  });
  final to = target ?? InternetAddress('255.255.255.255');
  final probe = utf8.encode(_probe);
  // send a few times, UDP can drop
  for (var i = 0; i < 3; i++) {
    socket.send(probe, to, port);
    await Future<void>.delayed(timeout ~/ 3);
  }
  await sub.cancel();
  socket.close();
  return found.values.toList();
}
