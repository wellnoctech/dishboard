import 'dart:async';
import 'dart:io';

/// Sends bytes to a printer.
abstract interface class PrinterTransport {
  Future<void> send(String host, int port, List<int> bytes);
}

/// Raw TCP to a LAN thermal printer (port 9100).
class TcpPrinterTransport implements PrinterTransport {
  const TcpPrinterTransport({this.timeout = const Duration(seconds: 5)});
  final Duration timeout;

  @override
  Future<void> send(String host, int port, List<int> bytes) async {
    final socket = await Socket.connect(host, port, timeout: timeout);
    try {
      socket.add(bytes);
      await socket.flush().timeout(timeout);
    } finally {
      await socket.close();
      socket.destroy();
    }
  }
}
