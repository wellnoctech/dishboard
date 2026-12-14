import 'dart:io';

import 'package:dishboard_printing/dishboard_printing.dart';
import 'package:test/test.dart';

class _Recorder implements PrinterTransport {
  final calls = <String>[];
  @override
  Future<void> send(String host, int port, List<int> bytes) async =>
      calls.add('$host:$port:${bytes.length}');
}

void main() {
  test('system addresses are told apart from IP addresses', () {
    expect(isSystemAddress('192.168.1.50'), isFalse);
    expect(isSystemAddress(systemAddress('POS-80 USB')), isTrue);
    expect(systemQueueName(systemAddress('POS-80 USB')), 'POS-80 USB');
  });

  test('routing sends IPs to the network and queues to the system', () async {
    final net = _Recorder();
    final sys = _Recorder();
    final t = RoutingPrinterTransport(network: net, system: sys);
    await t.send('192.168.1.50', 9100, [1, 2, 3]);
    await t.send(systemAddress('Kitchen USB'), 9100, [1]);
    expect(net.calls, ['192.168.1.50:9100:3']);
    expect(sys.calls, ['system:Kitchen USB:9100:1']);
  });

  test('lp is called with the queue name and raw mode', () async {
    if (Platform.isWindows) return;
    late List<String> args;
    late List<int> input;
    final t = SystemPrinterTransport(
      runner: (program, a, i) async {
        expect(program, 'lp');
        args = a;
        input = i;
        return (exitCode: 0, output: '');
      },
    );
    await t.send(systemAddress('My Printer'), 0, [27, 64]);
    expect(args, ['-d', 'My Printer', '-o', 'raw']);
    expect(input, [27, 64]);
  });

  test('a failed print explains which printer and why', () async {
    if (Platform.isWindows) return;
    final t = SystemPrinterTransport(
      runner: (p, a, i) async =>
          (exitCode: 1, output: 'lp: The printer or class does not exist.'),
    );
    await expectLater(
      t.send(systemAddress('Gone'), 0, [1]),
      throwsA(
        isA<StateError>().having((e) => e.message, 'message', contains('Gone')),
      ),
    );
  });

  test('printer list is read line by line', () async {
    final list = await listSystemPrinters(
      runner: (p, a, i) async =>
          (exitCode: 0, output: 'POS-80\n\nKitchen USB\n'),
    );
    expect(list, ['POS-80', 'Kitchen USB']);
    final none = await listSystemPrinters(
      runner: (p, a, i) async => (exitCode: 1, output: 'error'),
    );
    expect(none, isEmpty);
  });
}
