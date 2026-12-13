import 'dart:io';

import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:dishboard_hub/dishboard_hub.dart';
import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:dishboard_printing/dishboard_printing.dart';
import 'package:test/test.dart';

/// A printer that can be switched off, like a real one losing power.
class FlakyTransport implements PrinterTransport {
  bool down = false;
  final sent = <List<int>>[];
  @override
  Future<void> send(String host, int port, List<int> bytes) async {
    if (down) throw const SocketException('Printer is off');
    sent.add(bytes);
  }
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('dishboard_chaos'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<Hub> open(FlakyTransport t) async {
    final db = HubDatabase.file(File('${dir.path}/hub.sqlite'));
    return Hub(db: db, transport: t);
  }

  Future<String> seed(Hub hub) async {
    await hub.access.addStaff(name: 'Cashier', role: Role.cashier, pin: '1111');
    final floor = await hub.catalog.addFloor('Hall');
    await hub.catalog.addTable(floor.id, 'T1');
    await hub.catalog.addPrinter(name: 'K', host: 'k', purpose: 'kitchen');
    await hub.catalog.addPrinter(name: 'B', host: 'b', purpose: 'bill');
    final cat = await hub.catalog.addCategory('Food');
    return (await hub.catalog.addItem(
      categoryId: cat.id,
      name: 'Biryani',
      pricePaise: 18000,
    )).id;
  }

  test(
    'printer off: orders carry on, kitchen slip prints when it returns',
    () async {
      final t = FlakyTransport()..down = true;
      final hub = await open(t);
      final item = await seed(hub);
      final api = await hub.loginWithPin('1111');
      var o = await api.openOrder(tableId: (await api.tables()).first.tableId);
      o = await api.addItem(o.id, item, quantity: 2);
      o = await api.sendKot(o.id); // must not throw or hang
      expect(o.status, 'open');

      await hub.printWorker.runOnce();
      expect(t.sent, isEmpty);
      expect(await hub.printWorker.pendingCount(), greaterThan(0));

      // Billing and payment still work while the printer is dead.
      o = await api.bill(o.id);
      o = await api.pay(o.id, [PaymentDto('cash', o.totals.grandTotalPaise)]);
      expect(o.status, 'paid');

      t.down = false;
      // The worker backs off between tries, so give it a few seconds.
      final deadline = DateTime.now().add(const Duration(seconds: 12));
      while (await hub.printWorker.pendingCount() > 0 &&
          DateTime.now().isBefore(deadline)) {
        await hub.printWorker.runOnce();
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      expect(t.sent, isNotEmpty);
      expect(await hub.printWorker.pendingCount(), 0);
      await hub.close();
    },
  );

  test(
    'power cut: restart keeps orders and invoice numbers gap free',
    () async {
      final t = FlakyTransport();
      var hub = await open(t);
      final item = await seed(hub);
      var api = await hub.loginWithPin('1111');
      final tableId = (await api.tables()).first.tableId;

      Future<OrderDto> sell(HubApi a) async {
        var o = await a.openOrder(tableId: tableId);
        o = await a.addItem(o.id, item);
        o = await a.sendKot(o.id);
        o = await a.bill(o.id);
        return a.pay(o.id, [PaymentDto('cash', o.totals.grandTotalPaise)]);
      }

      final first = await sell(api);
      // A second order is left open and unbilled when the power goes.
      var open1 = await api.openOrder(tableId: tableId);
      open1 = await api.addItem(open1.id, item, quantity: 3);
      await hub.close();

      hub = await open(t);
      api = await hub.loginWithPin('1111');
      final after = await api.order(open1.id);
      expect(after.liveItems.single.quantity, 3);
      expect(after.status, 'open');

      final second = await sell(api);
      final n1 = int.parse(first.invoiceNo!.split('/').last);
      final n2 = int.parse(second.invoiceNo!.split('/').last);
      expect(n2, n1 + 1);
      await hub.close();
    },
  );
}
