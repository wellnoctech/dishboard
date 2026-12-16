// A throwaway counter hub filled with demo data, for taking screenshots of
// the waiter app on an emulator. Nothing is saved; stop it with Ctrl+C.
//
//   dart run tool/demo_hub.dart
//
// It writes the pairing details to /tmp/dishboard_demo.txt.
import 'dart:io';

import 'package:dishboard_counter/src/sample_data.dart';
import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:dishboard_hub/dishboard_hub.dart';

Future<void> main() async {
  final db = HubDatabase.memory();
  final hub = Hub(db: db, hubName: 'Meelad Restaurant');
  await hub.settings.save(
    const AppSettings(
      restaurantName: 'Meelad Restaurant',
      invoicePrefix: 'MEE',
      upiId: '',
    ),
  );
  await hub.access.addStaff(name: 'Riyas', role: Role.owner, pin: '4321');
  final anas = await hub.access.addStaff(
    name: 'Anas',
    role: Role.waiter,
    pin: '1111',
  );
  await loadSampleRestaurant(hub);

  final tables = await hub.catalog.tables();
  final items = await hub.catalog.items();
  String t(String name) => tables.firstWhere((x) => x.name == name).id;
  String item(String name) =>
      items.firstWhere((i) => i.name.contains(name)).id;

  Future<void> order(
    String table,
    Map<String, int> lines, {
    bool send = true,
    bool second = false,
  }) async {
    final o = await hub.orders.openOrder(tableId: t(table), waiterId: anas.id);
    for (final e in lines.entries) {
      await hub.orders.addItem(o.id, item(e.key), quantity: e.value);
    }
    if (send) await hub.orders.sendKot(o.id);
  }

  await order('A1', {'Biryani': 2, 'Tea': 2});
  await order('A3', {'Biryani': 1, 'Lime': 1});
  await order('F2', {'Biryani': 3, 'Tea': 3, 'Lime': 2});
  await order('F5', {'Tea': 4}, send: false);

  final server = await HubServer.start(hub, port: 8799);
  final code = hub.createPairingCode(staffId: anas.id);
  File('/tmp/dishboard_demo.txt').writeAsStringSync(
    'host=10.0.2.2\nport=${server.port}\ncode=$code\npin=1111\n',
  );
  stdout.writeln('Demo hub on port ${server.port}, pairing code $code');
  await ProcessSignal.sigint.watch().first;
  await server.stop();
  await hub.close();
}
