import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:dishboard_hub/dishboard_hub.dart';
import 'package:dishboard_printing/dishboard_printing.dart';

class NullTransport implements PrinterTransport {
  final sent = <List<int>>[];
  @override
  Future<void> send(String host, int port, List<int> bytes) async =>
      sent.add(bytes);
}

/// A hub with a small restaurant already set up.
class Fixture {
  Fixture._(this.hub, this.clockHolder);
  final Hub hub;
  final FixtureClock clockHolder;
  late String tableId, otherTableId, biryaniId, teaId;

  DateTime get now => clockHolder.now;
  set now(DateTime v) => clockHolder.now = v;

  static Future<Fixture> create({int maxPinFailures = 5}) async {
    final clock = FixtureClock(DateTime.utc(2027, 1, 10, 6, 30));
    final db = HubDatabase.memory(clock: () => clock.now);
    final hub = Hub(
      db: db,
      transport: NullTransport(),
      maxPinFailures: maxPinFailures,
    );
    final f = Fixture._(hub, clock);
    await hub.settings.save(
      const AppSettings(restaurantName: 'Meelad Restaurant'),
    );
    final floor = await hub.catalog.addFloor('Hall');
    f.tableId = (await hub.catalog.addTable(floor.id, 'T1')).id;
    f.otherTableId = (await hub.catalog.addTable(floor.id, 'T2')).id;
    await hub.catalog.addPrinter(
      name: 'Kitchen',
      host: 'k',
      purpose: 'kitchen',
    );
    await hub.catalog.addPrinter(name: 'Bill', host: 'b', purpose: 'bill');
    final cat = await hub.catalog.addCategory('Food');
    f.biryaniId = (await hub.catalog.addItem(
      categoryId: cat.id,
      name: 'Biryani',
      pricePaise: 18000,
    )).id;
    f.teaId = (await hub.catalog.addItem(
      categoryId: cat.id,
      name: 'Tea',
      pricePaise: 1500,
    )).id;
    await hub.access.addStaff(name: 'Owner', role: Role.owner, pin: '1111');
    await hub.access.addStaff(name: 'Cashier', role: Role.cashier, pin: '2222');
    await hub.access.addStaff(name: 'Anas', role: Role.waiter, pin: '3333');
    return f;
  }

  Future<void> close() => hub.close();
}

class FixtureClock {
  FixtureClock(this.now);
  DateTime now;
}
