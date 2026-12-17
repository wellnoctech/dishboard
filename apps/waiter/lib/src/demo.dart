import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:dishboard_hub/dishboard_hub.dart';

/// A small sample restaurant running inside the app, so the app can be tried
/// (and reviewed) without a counter computer. Nothing is saved.
class DemoHub {
  DemoHub._(this.hub, this.server, this.code);
  final Hub hub;
  final HubServer server;
  final String code;

  static const pin = '1111';

  static Future<DemoHub> start() async {
    final hub = Hub(db: HubDatabase.memory(), hubName: 'Demo Restaurant');
    await hub.settings.save(
      const AppSettings(
        restaurantName: 'Demo Restaurant',
        invoicePrefix: 'DEM',
        upiId: '',
      ),
    );
    final waiter = await hub.access.addStaff(
      name: 'Demo waiter',
      role: Role.waiter,
      pin: pin,
    );
    await hub.access.addStaff(
      name: 'Demo owner',
      role: Role.owner,
      pin: '4321',
    );
    await _seed(hub, waiter.id);
    final server = await HubServer.start(hub, port: 0, address: '127.0.0.1');
    final code = hub.createPairingCode(staffId: waiter.id);
    return DemoHub._(hub, server, code);
  }

  Future<void> stop() async {
    await server.stop();
    await hub.close();
  }

  static Future<void> _seed(Hub hub, String waiterId) async {
    final c = hub.catalog;
    final ac = await c.addPriceCategory('AC');
    final acFloor = await c.addFloor(
      'AC Hall',
      priceCategoryId: ac.id,
      sortOrder: 0,
    );
    final family = await c.addFloor('Family Hall', sortOrder: 1);
    for (var i = 1; i <= 6; i++) {
      await c.addTable(acFloor.id, 'A$i', seats: 4, sortOrder: i);
    }
    for (var i = 1; i <= 8; i++) {
      await c.addTable(family.id, 'F$i', seats: i <= 4 ? 4 : 6, sortOrder: i);
    }
    final kitchen = await c.addPrinter(
      name: 'Kitchen printer',
      host: '192.168.1.51',
      purpose: 'kitchen',
    );
    Future<void> add(
      String category,
      int sort,
      List<(String, String?, int, bool)> items,
    ) async {
      final cat = await c.addCategory(category, sortOrder: sort);
      var n = 0;
      for (final i in items) {
        await c.addItem(
          categoryId: cat.id,
          name: i.$1,
          localName: i.$2,
          pricePaise: i.$3 * 100,
          isVeg: i.$4,
          kitchenPrinterId: kitchen.id,
          sortOrder: n++,
        );
      }
    }

    await add('Biryani', 0, [
      ('Chicken Biryani', 'ചിക്കൻ ബിരിയാണി', 180, false),
      ('Mutton Biryani', 'മട്ടൻ ബിരിയാണി', 260, false),
      ('Veg Biryani', 'വെജ് ബിരിയാണി', 140, true),
    ]);
    await add('Meals', 1, [
      ('Kerala Meals', 'ഊണ്', 120, true),
      ('Fish Curry Meals', 'മീൻ ഊണ്', 160, false),
    ]);
    await add('Starters', 2, [
      ('Chicken 65', null, 160, false),
      ('Gobi Manchurian', null, 130, true),
    ]);
    await add('Breads', 3, [
      ('Porotta', 'പൊറോട്ട', 15, true),
      ('Chapati', 'ചപ്പാത്തി', 12, true),
    ]);
    await add('Drinks', 4, [
      ('Tea', 'ചായ', 15, true),
      ('Coffee', 'കാപ്പി', 20, true),
      ('Fresh Lime Juice', 'നാരങ്ങാവെള്ളം', 30, true),
    ]);

    final tables = await c.tables();
    final items = await c.items();
    Future<void> order(String table, Map<String, int> lines) async {
      final t = tables.firstWhere((x) => x.name == table);
      final o = await hub.orders.openOrder(tableId: t.id, waiterId: waiterId);
      for (final e in lines.entries) {
        final item = items.firstWhere((i) => i.name.contains(e.key));
        await hub.orders.addItem(o.id, item.id, quantity: e.value);
      }
      await hub.orders.sendKot(o.id);
    }

    await order('A1', {'Chicken Biryani': 2, 'Tea': 2});
    await order('F2', {'Kerala Meals': 2, 'Fish Curry': 1});
  }
}
