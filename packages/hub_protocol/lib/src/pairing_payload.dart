/// What the counter's QR code carries so a phone can find and pair with the
/// hub in one scan.
final class PairingPayload {
  const PairingPayload({
    required this.host,
    required this.port,
    required this.code,
  });

  factory PairingPayload.parse(String text) {
    final uri = Uri.tryParse(text.trim());
    final host = uri?.queryParameters['host'];
    final port = int.tryParse(uri?.queryParameters['port'] ?? '');
    final code = uri?.queryParameters['code'];
    if (uri == null ||
        uri.scheme != 'dishboard' ||
        uri.host != 'pair' ||
        host == null ||
        host.isEmpty ||
        port == null ||
        port < 1 ||
        port > 65535 ||
        code == null ||
        code.isEmpty) {
      throw const FormatException('This is not a DishBoard pairing code');
    }
    return PairingPayload(host: host, port: port, code: code);
  }

  final String host;
  final int port;
  final String code;

  @override
  String toString() => Uri(
    scheme: 'dishboard',
    host: 'pair',
    queryParameters: {'host': host, 'port': '$port', 'code': code},
  ).toString();
}
