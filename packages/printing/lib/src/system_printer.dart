import 'dart:convert';
import 'dart:io';

import 'transport.dart';
import 'windows_spooler.dart';

/// Printers installed in the operating system (USB, serial or shared) are
/// stored with an address of the form `system:<queue name>`. LAN printers keep
/// a plain IP address.
const systemAddressPrefix = 'system:';

bool isSystemAddress(String host) => host.startsWith(systemAddressPrefix);
String systemQueueName(String host) =>
    host.substring(systemAddressPrefix.length);
String systemAddress(String queueName) => '$systemAddressPrefix$queueName';

/// Runs a program with some input. Replaceable in tests.
typedef ProgramRunner = Future<({int exitCode, String output})> Function(
  String program,
  List<String> args,
  List<int> input,
);

Future<({int exitCode, String output})> _run(
  String program,
  List<String> args,
  List<int> input,
) async {
  final p = await Process.start(program, args);
  p.stdin.add(input);
  await p.stdin.close();
  final out = p.stdout.transform(utf8.decoder).join();
  final err = p.stderr.transform(utf8.decoder).join();
  final code = await p.exitCode;
  return (exitCode: code, output: '${await out}${await err}');
}

/// Prints to a printer installed in the operating system, as raw bytes.
/// Windows uses the print spooler; macOS and Linux use CUPS `lp -o raw`.
class SystemPrinterTransport implements PrinterTransport {
  const SystemPrinterTransport({this.runner, this.windowsPrint});

  final ProgramRunner? runner;
  final void Function(String queue, List<int> bytes)? windowsPrint;

  @override
  Future<void> send(String host, int port, List<int> bytes) async {
    final queue = systemQueueName(host);
    if (queue.isEmpty) throw StateError('No printer has been chosen');
    if (Platform.isWindows) {
      (windowsPrint ?? windowsRawPrint)(queue, bytes);
      return;
    }
    final r = await (runner ?? _run)('lp', ['-d', queue, '-o', 'raw'], bytes);
    if (r.exitCode != 0) {
      throw StateError('Printing to "$queue" failed: ${r.output.trim()}');
    }
  }
}

/// Lists the printers installed on this computer, for the Back Office picker.
Future<List<String>> listSystemPrinters({ProgramRunner? runner}) async {
  final run = runner ?? _run;
  try {
    final r = Platform.isWindows
        ? await run('powershell', [
            '-NoProfile',
            '-Command',
            'Get-Printer | Select-Object -ExpandProperty Name',
          ], const [])
        : await run('lpstat', ['-e'], const []);
    if (r.exitCode != 0) return const [];
    return const LineSplitter()
        .convert(r.output)
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
  } on Object {
    return const [];
  }
}

/// Sends each job to the right place: an IP address goes over the network,
/// a `system:` address goes to the operating system's printer queue.
class RoutingPrinterTransport implements PrinterTransport {
  const RoutingPrinterTransport({
    this.network = const TcpPrinterTransport(),
    this.system = const SystemPrinterTransport(),
  });
  final PrinterTransport network;
  final PrinterTransport system;

  @override
  Future<void> send(String host, int port, List<int> bytes) =>
      (isSystemAddress(host) ? system : network).send(host, port, bytes);
}
