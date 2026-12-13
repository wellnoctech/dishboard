import 'dart:async';

import 'package:dishboard_hub/dishboard_hub.dart';
import 'package:dishboard_hub_client/dishboard_hub_client.dart';
import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:test/test.dart';

import 'support/fixture.dart';

void main() {
  late Fixture f;
  late HubServer server;

  setUp(() async {
    f = await Fixture.create();
    server = await HubServer.start(f.hub, port: 0, address: '127.0.0.1');
  });
  tearDown(() async {
    await server.stop();
    await f.close();
  });

  test(
    'ten phones serving a rush at once: no lost or duplicated numbers',
    () async {
      const phones = 10;
      const ordersPerPhone = 12;
      final cashier = HubConnection(HubAddress('127.0.0.1', server.port));
      await cashier.pair(f.hub.createPairingCode(), 'Counter phone');
      final cashierApi = await cashier.login('2222');

      final apis = <RemoteHubApi>[];
      final conns = <HubConnection>[];
      for (var i = 0; i < phones; i++) {
        final c = HubConnection(HubAddress('127.0.0.1', server.port));
        await c.pair(f.hub.createPairingCode(), 'Phone $i');
        apis.add(await c.login('3333'));
        conns.add(c);
      }
      final tableIds = (await apis.first.menu()).tables
          .map((t) => t.id)
          .toList();

      final paidIds = <String>[];
      await Future.wait([
        for (var p = 0; p < phones; p++)
          () async {
            for (var n = 0; n < ordersPerPhone; n++) {
              var o = await apis[p].openOrder(
                tableId: tableIds[(p + n) % tableIds.length],
              );
              o = await apis[p].addItem(o.id, f.biryaniId, quantity: 1 + n % 3);
              o = await apis[p].addItem(o.id, f.teaId);
              o = await apis[p].sendKot(o.id);
              o = await cashierApi.bill(o.id);
              o = await cashierApi.pay(o.id, [
                PaymentDto('cash', o.totals.grandTotalPaise),
              ]);
              paidIds.add(o.id);
            }
          }(),
      ]);

      const total = phones * ordersPerPhone;
      expect(paidIds.toSet(), hasLength(total));

      final orders = await f.hub.orders.orders(status: 'paid', limit: 1000);
      expect(orders, hasLength(total));

      // invoice numbers: unique and exactly 1..total with no gap
      final seqs =
          orders.map((o) => int.parse(o.invoiceNo!.split('/').last)).toList()
            ..sort();
      expect(seqs, [for (var i = 1; i <= total; i++) i]);

      // order numbers are unique within the day
      expect(orders.map((o) => o.orderNo).toSet(), hasLength(total));

      // money adds up: payments equal the sum of billed grand totals
      final summary = await f.hub.reports.summary('2027-01-10', '2027-01-10');
      expect(summary.orders, total);
      final payments = await f.hub.reports.byPaymentMethod(
        '2027-01-10',
        '2027-01-10',
      );
      expect(payments.single.amount, summary.sales);

      // every KOT got a print job and the outbox holds the whole story
      expect(
        await f.hub.printWorker.pendingCount(),
        greaterThanOrEqualTo(total),
      );
      final out = await f.hub.db.select(f.hub.db.syncOutbox).get();
      expect(out.length, greaterThan(total * 5));

      for (final c in conns) {
        c.close();
      }
      cashier.close();
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
