import 'dart:convert';

import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:test/test.dart';

void main() {
  late HubDatabase db;
  late CatalogRepo catalog;
  late SettingsRepo settings;
  late OrderRepo orders;
  late DateTime now;

  late String tableA, tableB, biryani, tea, juice, kitchenPrinter, billPrinter;

  setUp(() async {
    now = DateTime.utc(2027, 1, 10, 6, 30); // 12:00 IST
    db = HubDatabase.memory(clock: () => now);
    catalog = CatalogRepo(db);
    settings = SettingsRepo(db);
    orders = OrderRepo(db, catalog, settings);

    final ac = await catalog.addPriceCategory('AC');
    final floorAc = await catalog.addFloor('AC Hall', priceCategoryId: ac.id);
    final floorN = await catalog.addFloor('Family');
    tableA = (await catalog.addTable(floorAc.id, 'A1')).id;
    tableB = (await catalog.addTable(floorN.id, 'F1')).id;

    final kp = await catalog.addPrinter(
      name: 'Kitchen',
      host: '10.0.0.5',
      purpose: 'kitchen',
    );
    kitchenPrinter = kp.id;
    billPrinter = (await catalog.addPrinter(
      name: 'Bill',
      host: '10.0.0.6',
      purpose: 'bill',
    )).id;
    final mains = await catalog.addCategory('Mains');
    final drinks = await catalog.addCategory('Drinks');
    final bar = await catalog.addPrinter(
      name: 'Juice bar',
      host: '10.0.0.7',
      purpose: 'kitchen',
    );
    biryani = (await catalog.addItem(
      categoryId: mains.id,
      name: 'Chicken Biryani',
      pricePaise: 18000,
    )).id;
    tea = (await catalog.addItem(
      categoryId: drinks.id,
      name: 'Tea',
      pricePaise: 1500,
      kitchenPrinterId: kp.id,
    )).id;
    juice = (await catalog.addItem(
      categoryId: drinks.id,
      name: 'Lime Juice',
      pricePaise: 3000,
      kitchenPrinterId: bar.id,
    )).id;
    await catalog.setItemPrice(biryani, ac.id, 20000);
  });
  tearDown(() => db.close());

  Future<Order> dineIn(String table) =>
      orders.openOrder(tableId: table, waiterId: null);

  group('taking orders', () {
    test('dine-in needs a table', () {
      expect(() => orders.openOrder(), throwsA(isA<RuleViolation>()));
    });

    test('order numbers restart each business day', () async {
      Future<Order> sent(String table) async {
        final o = await dineIn(table);
        await orders.addItem(o.id, tea);
        await orders.sendKot(o.id);
        return (await orders.getOrder(o.id))!;
      }

      final a = await sent(tableA);
      final b = await sent(tableA);
      expect([a.orderNo, b.orderNo], [1, 2]);
      now = now.add(const Duration(days: 1));
      final c = await sent(tableA);
      expect(c.orderNo, 1);
      expect(c.businessDate, '2027-01-11');
    });

    test('price follows the floor price category', () async {
      final ac = await dineIn(tableA);
      final plain = await dineIn(tableB);
      expect((await orders.addItem(ac.id, biryani)).unitPricePaise, 20000);
      expect((await orders.addItem(plain.id, biryani)).unitPricePaise, 18000);
    });

    test('price is frozen when the menu price changes later', () async {
      final o = await dineIn(tableB);
      await orders.addItem(o.id, biryani);
      await catalog.updateItem(biryani, pricePaise: 99900);
      expect((await orders.itemsOf(o.id)).single.unitPricePaise, 18000);
    });

    test('same item with same note merges into one line', () async {
      final o = await dineIn(tableB);
      await orders.addItem(o.id, tea);
      await orders.addItem(o.id, tea);
      await orders.addItem(o.id, tea, note: 'no sugar');
      final items = await orders.itemsOf(o.id);
      expect(items, hasLength(2));
      expect(items.firstWhere((i) => i.note == null).quantity, 2);
    });

    test('unavailable items cannot be added', () async {
      await catalog.updateItem(tea, available: false);
      final o = await dineIn(tableB);
      expect(() => orders.addItem(o.id, tea), throwsA(isA<RuleViolation>()));
    });

    test('quantity can change until sent, zero removes', () async {
      final o = await dineIn(tableB);
      final i = await orders.addItem(o.id, tea);
      await orders.setQuantity(i.id, 5);
      expect((await orders.itemsOf(o.id)).single.quantity, 5);
      await orders.setQuantity(i.id, 0);
      expect(await orders.itemsOf(o.id), isEmpty);
    });
  });

  group('kitchen', () {
    test('KOTs split by kitchen printer and queue print jobs', () async {
      final o = await dineIn(tableB);
      await orders.addItem(o.id, biryani); // no own printer -> first kitchen
      await orders.addItem(o.id, tea);
      await orders.addItem(o.id, juice);
      final kots = await orders.sendKot(o.id);
      expect(kots, hasLength(2));
      expect(kots.map((k) => k.kotNo), [1, 2]);
      final jobs = await db.select(db.printJobs).get();
      expect(jobs, hasLength(2));
      expect(jobs.every((j) => j.status == 'pending'), isTrue);
      final payload = jsonDecode(jobs.first.payload) as Map<String, Object?>;
      expect(payload['kind'], 'kot');
      expect(payload['table'], 'F1');
      expect(
        (await orders.itemsOf(o.id)).every((i) => i.status == 'sent'),
        isTrue,
      );
    });

    test('second KOT only carries the new items', () async {
      final o = await dineIn(tableB);
      await orders.addItem(o.id, tea);
      await orders.sendKot(o.id);
      await orders.addItem(o.id, biryani);
      final kots = await orders.sendKot(o.id);
      expect(kots, hasLength(1));
      expect(kots.single.kotNo, 2);
      expect(() => orders.sendKot(o.id), throwsA(isA<RuleViolation>()));
    });

    test('sent items cannot be edited, only cancelled with a reason', () async {
      final o = await dineIn(tableB);
      final i = await orders.addItem(o.id, tea);
      await orders.sendKot(o.id);
      expect(() => orders.setQuantity(i.id, 3), throwsA(isA<RuleViolation>()));
      expect(() => orders.cancelItem(i.id, ' '), throwsA(isA<RuleViolation>()));
      await orders.cancelItem(i.id, 'guest changed mind');
      expect((await orders.totals(o.id)).grandTotal, Money.zero);
      final jobs = await db.select(db.printJobs).get();
      expect(jobs.where((j) => j.payload.contains('kotCancel')), hasLength(1));
    });

    test('kitchen state moves forward only', () async {
      final o = await dineIn(tableB);
      final i = await orders.addItem(o.id, tea);
      await orders.sendKot(o.id);
      await orders.setItemStatus(i.id, ItemStatus.served);
      expect(
        () => orders.setItemStatus(i.id, ItemStatus.preparing),
        throwsA(isA<RuleViolation>()),
      );
    });

    test('no kitchen printer still sends, without a print job', () async {
      await catalog.updatePrinter(kitchenPrinter, active: false);
      final bar = (await catalog.printers(purpose: 'kitchen'))
          .where((p) => p.active);
      for (final p in bar) {
        await catalog.updatePrinter(p.id, active: false);
      }
      final o = await dineIn(tableB);
      await orders.addItem(o.id, biryani);
      await orders.sendKot(o.id);
      expect(await db.select(db.printJobs).get(), isEmpty);
    });
  });

  group('billing', () {
    Future<Order> sentOrder() async {
      final o = await dineIn(tableB);
      await orders.addItem(o.id, biryani, quantity: 2); // 360
      await orders.addItem(o.id, tea); // 15
      await orders.sendKot(o.id);
      return o;
    }

    test('cannot bill with unsent items or no items', () async {
      final o = await dineIn(tableB);
      expect(() => orders.bill(o.id), throwsA(isA<RuleViolation>()));
      await orders.addItem(o.id, tea);
      expect(() => orders.bill(o.id), throwsA(isA<RuleViolation>()));
    });

    test(
      'billing assigns a gap-free invoice number and freezes totals',
      () async {
        final a = await sentOrder();
        final b = await sentOrder();
        final billedA = await orders.bill(a.id);
        final billedB = await orders.bill(b.id);
        expect(billedA.invoiceNo, 'INV/26-27/000001');
        expect(billedB.invoiceNo, 'INV/26-27/000002');
        final snap = jsonDecode(billedA.billSnapshot!) as Map<String, Object?>;
        expect(snap['grandTotal'], 37500);
        expect(
          (await db.select(db.printJobs).get()).where((j) => j.kind == 'bill'),
          hasLength(2),
        );
      },
    );

    test('paying an open order can skip printing the bill', () async {
      final a = await sentOrder();
      final paid = await orders.pay(a.id, [
        PaymentInput(PaymentMethod.cash, Money(37500)),
      ], printBill: false);
      expect(paid.status, 'paid');
      expect(paid.invoiceNo, isNotNull); // still gets its invoice number
      expect(
        (await db.select(db.printJobs).get()).where((j) => j.kind == 'bill'),
        isEmpty,
      );
    });

    test(
      'paying a bill that was already printed does not print again',
      () async {
        final a = await sentOrder();
        await orders.bill(a.id);
        await orders.pay(a.id, [
          PaymentInput(PaymentMethod.cash, Money(37500)),
        ]);
        expect(
          (await db.select(db.printJobs).get()).where((j) => j.kind == 'bill'),
          hasLength(1),
        );
      },
    );

    test(
      'a discount on a billed order updates the bill and the amount due',
      () async {
        final a = await sentOrder();
        final billed = await orders.bill(a.id);
        await orders.setDiscount(a.id, percentBp: 1000); // 10%
        final after = (await orders.getOrder(a.id))!;
        expect(after.invoiceNo, billed.invoiceNo); // same invoice number
        final snap = jsonDecode(after.billSnapshot!) as Map<String, Object?>;
        expect(snap['grandTotal'], 33800); // rounded to the rupee
        // Payment must now match the discounted amount.
        expect(
          () => orders.pay(a.id, [
            PaymentInput(PaymentMethod.cash, Money(37500)),
          ]),
          throwsA(isA<RuleViolation>()),
        );
        final paid = await orders.pay(a.id, [
          PaymentInput(PaymentMethod.cash, Money(33800)),
        ]);
        expect(paid.status, 'paid');
        // A paid order can no longer be discounted.
        expect(
          () => orders.setDiscount(a.id, percentBp: 500),
          throwsA(isA<RuleViolation>()),
        );
      },
    );

    test('billing twice does not use another number', () async {
      final a = await sentOrder();
      final first = await orders.bill(a.id);
      final again = await orders.bill(a.id);
      expect(again.invoiceNo, first.invoiceNo);
      expect(await db.nextCounter('invoice:26-27'), 2);
    });

    test('reopen keeps the number and allows more items', () async {
      final a = await sentOrder();
      final first = await orders.bill(a.id);
      await orders.reopen(a.id);
      await orders.addItem(a.id, tea);
      await orders.sendKot(a.id);
      final second = await orders.bill(a.id);
      expect(second.invoiceNo, first.invoiceNo);
      expect(jsonDecode(second.billSnapshot!)['grandTotal'], 39000);
    });

    test('billed orders cannot be edited', () async {
      final a = await sentOrder();
      await orders.bill(a.id);
      expect(() => orders.addItem(a.id, tea), throwsA(isA<RuleViolation>()));
    });

    test('financial year rolls the invoice sequence on 1 April', () async {
      final a = await sentOrder();
      final billedA = await orders.bill(a.id);
      expect(billedA.invoiceNo, 'INV/26-27/000001');
      now = DateTime.utc(2027, 4, 2, 6, 0);
      final b = await sentOrder();
      final billedB = await orders.bill(b.id);
      expect(billedB.invoiceNo, 'INV/27-28/000001');
    });

    test('GST exclusive adds tax lines to the bill', () async {
      await settings.save(const AppSettings(taxMode: TaxMode.exclusive));
      await catalog.updateItem(biryani, taxRateBp: 500);
      final o = await dineIn(tableB);
      await orders.addItem(o.id, biryani); // 180 + 9
      await orders.sendKot(o.id);
      final t = await orders.totals(o.id);
      expect(t.taxTotal, const Money.fromRupees(9));
      expect(t.grandTotal, const Money.fromRupees(189));
    });

    test('service charge applies to dine-in only', () async {
      await settings.save(const AppSettings(serviceChargeBp: 1000));
      final o = await dineIn(tableB);
      await orders.addItem(o.id, biryani);
      expect(
        (await orders.totals(o.id)).grandTotal,
        const Money.fromRupees(198),
      );
      final take = await orders.openOrder(type: OrderType.takeaway);
      await orders.addItem(take.id, biryani);
      expect(
        (await orders.totals(take.id)).grandTotal,
        const Money.fromRupees(180),
      );
    });

    test('discount changes the total and is validated', () async {
      final o = await sentOrder();
      await orders.setDiscount(o.id, percentBp: 1000);
      expect((await orders.totals(o.id)).discount, const Money(3750));
      expect(
        () => orders.setDiscount(o.id, percentBp: 20000),
        throwsA(isA<RuleViolation>()),
      );
      expect(
        () => orders.setDiscount(o.id, percentBp: 100, flat: const Money(100)),
        throwsA(isA<RuleViolation>()),
      );
    });
  });

  group('payment', () {
    Future<Order> billed() async {
      final o = await dineIn(tableB);
      await orders.addItem(o.id, biryani); // 180
      await orders.sendKot(o.id);
      return orders.bill(o.id);
    }

    test('payment must match the bill exactly', () async {
      final o = await billed();
      expect(
        () => orders.pay(o.id, [
          const PaymentInput(PaymentMethod.cash, Money.fromRupees(100)),
        ]),
        throwsA(isA<RuleViolation>()),
      );
    });

    test('split tender closes the order', () async {
      final o = await billed();
      final paid = await orders.pay(o.id, [
        const PaymentInput(PaymentMethod.cash, Money.fromRupees(100)),
        const PaymentInput(
          PaymentMethod.upi,
          Money.fromRupees(80),
          reference: 'UPI123',
        ),
      ]);
      expect(paid.status, 'paid');
      expect(await orders.paymentsOf(o.id), hasLength(2));
      expect(
        () => orders.voidOrder(o.id, 'oops'),
        throwsA(isA<RuleViolation>()),
      );
    });

    test('pay on an open order bills it first', () async {
      final o = await dineIn(tableB);
      await orders.addItem(o.id, tea);
      await orders.sendKot(o.id);
      final paid = await orders.pay(o.id, [
        const PaymentInput(PaymentMethod.cash, Money.fromRupees(15)),
      ]);
      expect(paid.invoiceNo, isNotNull);
      expect(paid.status, 'paid');
    });

    test('paying twice is refused', () async {
      final o = await billed();
      final p = [const PaymentInput(PaymentMethod.cash, Money.fromRupees(180))];
      await orders.pay(o.id, p);
      expect(() => orders.pay(o.id, p), throwsA(isA<RuleViolation>()));
    });

    test('voiding a billed order keeps its invoice number', () async {
      final o = await billed();
      await orders.voidOrder(o.id, 'customer left');
      final v = await orders.getOrder(o.id);
      expect(v!.status, 'voided');
      expect(v.invoiceNo, isNotNull);
    });
  });

  group('table operations', () {
    test('multiple orders on one table are allowed and derive state', () async {
      final a = await dineIn(tableB);
      final b = await dineIn(tableB);
      await orders.addItem(a.id, tea);
      await orders.addItem(b.id, tea);
      // Nothing is sent yet, so the table still shows free.
      expect(
        (await orders.tableStates()).firstWhere((s) => s.table.id == tableB),
        isA<TableState>().having((s) => s.orderIds, 'orders', isEmpty),
      );
      await orders.sendKot(a.id);
      await orders.sendKot(b.id);
      var state = (await orders.tableStates()).firstWhere(
        (s) => s.table.id == tableB,
      );
      expect(state.orderIds, hasLength(2));
      expect(state.status, 'occupied');
      expect(state.runningTotal, const Money.fromRupees(30));
      await orders.bill(a.id);
      await orders.bill(b.id);
      state = (await orders.tableStates()).firstWhere(
        (s) => s.table.id == tableB,
      );
      expect(state.status, 'billed');
      await orders.pay(a.id, [
        const PaymentInput(PaymentMethod.cash, Money.fromRupees(15)),
      ]);
      await orders.pay(b.id, [
        const PaymentInput(PaymentMethod.cash, Money.fromRupees(15)),
      ]);
      state = (await orders.tableStates()).firstWhere(
        (s) => s.table.id == tableB,
      );
      expect(state.isFree, isTrue);
    });

    test('moving to another table', () async {
      final o = await dineIn(tableA);
      await orders.moveToTable(o.id, tableB);
      expect((await orders.getOrder(o.id))!.tableId, tableB);
      expect(
        () => orders.moveToTable(o.id, 'nope'),
        throwsA(isA<RuleViolation>()),
      );
    });

    test('merging combines items and voids the source', () async {
      final a = await dineIn(tableB);
      final b = await dineIn(tableB);
      await orders.addItem(a.id, tea);
      await orders.addItem(b.id, biryani);
      await orders.merge(b.id, a.id);
      expect(await orders.itemsOf(a.id), hasLength(2));
      expect((await orders.getOrder(b.id))!.status, 'voided');
      expect(
        (await orders.totals(a.id)).grandTotal,
        const Money.fromRupees(195),
      );
    });

    test('splitting moves whole lines and part quantities', () async {
      final o = await dineIn(tableB);
      final bi = await orders.addItem(o.id, biryani, quantity: 3);
      final t = await orders.addItem(o.id, tea);
      await orders.sendKot(o.id);
      final fresh = await orders.split(o.id, {bi.id: 1, t.id: 1});
      expect((await orders.totals(o.id)).subtotal, const Money.fromRupees(360));
      expect(
        (await orders.totals(fresh.id)).subtotal,
        const Money.fromRupees(195),
      );
      expect(fresh.tableId, tableB);
      await orders.split(o.id, {bi.id: 1});
    });

    test('splitting cannot move everything or too much', () async {
      final o = await dineIn(tableB);
      final bi = await orders.addItem(o.id, biryani, quantity: 2);
      await orders.sendKot(o.id);
      expect(
        () => orders.split(o.id, {bi.id: 2}),
        throwsA(isA<RuleViolation>()),
      );
      expect(
        () => orders.split(o.id, {bi.id: 5}),
        throwsA(isA<RuleViolation>()),
      );
      expect(() => orders.split(o.id, {}), throwsA(isA<RuleViolation>()));
    });

    test('split total always equals the original', () async {
      final o = await dineIn(tableB);
      final bi = await orders.addItem(o.id, biryani, quantity: 4);
      await orders.sendKot(o.id);
      final before = (await orders.totals(o.id)).subtotal;
      final fresh = await orders.split(o.id, {bi.id: 3});
      final after =
          (await orders.totals(o.id)).subtotal +
          (await orders.totals(fresh.id)).subtotal;
      expect(after, before);
    });
  });

  group('sync and audit', () {
    test(
      'the whole order lifecycle lands in the outbox and audit log',
      () async {
        final o = await dineIn(tableB);
        await orders.addItem(o.id, tea);
        await orders.sendKot(o.id);
        await orders.pay(o.id, [
          const PaymentInput(PaymentMethod.cash, Money.fromRupees(15)),
        ], actor: 'cashier');
        final out = await db.select(db.syncOutbox).get();
        expect(
          out.map((e) => e.entity).toSet(),
          containsAll(['orders', 'order_items', 'kots', 'payments']),
        );
        final audit = (await db.select(db.auditLog).get()).map((a) => a.action);
        expect(
          audit,
          containsAll(['order.open', 'kot.send', 'order.bill', 'order.pay']),
        );
      },
    );

    test('a failed action leaves nothing behind', () async {
      final o = await dineIn(tableB);
      await orders.addItem(o.id, tea);
      await orders.sendKot(o.id);
      final before = (await db.select(db.syncOutbox).get()).length;
      await expectLater(
        orders.pay(o.id, [
          const PaymentInput(PaymentMethod.cash, Money.fromRupees(1)),
        ]),
        throwsA(isA<RuleViolation>()),
      );
      // bill was created inside the failed transaction, so it must roll back
      expect((await orders.getOrder(o.id))!.status, 'open');
      expect((await orders.getOrder(o.id))!.invoiceNo, isNull);
      expect((await db.select(db.syncOutbox).get()).length, before);
      expect(await db.nextCounter('invoice:26-27'), 1);
    });
  });

  group('abandoned tables', () {
    test('an order with nothing ordered leaves its table free', () async {
      final o = await dineIn(tableA);
      final item = await orders.addItem(o.id, tea);
      await orders.cancelItem(item.id, 'changed mind');
      var state = (await orders.tableStates()).firstWhere(
        (s) => s.table.id == tableA,
      );
      expect(state.orderIds, isEmpty); // shows free straight away

      expect(await orders.discardEmptyOrders(orderId: o.id), 1);
      // never sent, so it is removed outright: no void, no number used
      expect(await orders.getOrder(o.id), isNull);
      // A fresh order on that table works and is a different order.
      final again = await dineIn(tableA);
      expect(again.id, isNot(o.id));
      state = (await orders.tableStates()).firstWhere(
        (s) => s.table.id == tableA,
      );
      expect(state.orderIds, isEmpty); // still empty, still free
    });

    test(
      'a draft has no number, is invisible, and discarding leaves no trace',
      () async {
        final o = await dineIn(tableA);
        expect(o.orderNo, 0);
        await orders.addItem(o.id, tea);
        expect(await orders.activeOrders(), isEmpty);
        expect(await orders.orders(), isEmpty);

        // the waiter removes the item and leaves
        final item = (await orders.itemsOf(o.id)).single;
        await orders.setQuantity(item.id, 0);
        expect(await orders.discardEmptyOrders(orderId: o.id), 1);
        expect(await orders.orders(), isEmpty);

        // the next real order is number 1: nothing was used up
        final next = await dineIn(tableA);
        await orders.addItem(next.id, tea);
        await orders.sendKot(next.id);
        expect((await orders.getOrder(next.id))!.orderNo, 1);
      },
    );

    test('stale drafts are cleared out after a day', () async {
      final o = await dineIn(tableA);
      await orders.addItem(o.id, tea);
      now = now.add(const Duration(days: 2));
      await dineIn(tableB); // opening an order tidies old drafts
      expect(await orders.getOrder(o.id), isNull);
    });

    test('an order the kitchen was told about is never discarded', () async {
      final o = await dineIn(tableA);
      await orders.addItem(o.id, tea);
      await orders.sendKot(o.id);
      expect(await orders.discardEmptyOrders(), 0);
      final items = await orders.itemsOf(o.id);
      await orders.cancelItem(items.single.id, 'customer left');
      // Cooking may have started: it stays open until someone voids it.
      expect(await orders.discardEmptyOrders(), 0);
      expect((await orders.getOrder(o.id))!.status, 'open');
    });

    test('an order with items is never discarded', () async {
      final o = await dineIn(tableA);
      await orders.addItem(o.id, tea);
      expect(await orders.discardEmptyOrders(), 0);
    });
  });

  group('one bill never carries another', () {
    Future<Order> sent(String table, Map<String, int> lines) async {
      final o = await dineIn(table);
      for (final e in lines.entries) {
        await orders.addItem(o.id, e.key, quantity: e.value);
      }
      await orders.sendKot(o.id);
      return o;
    }

    Map<String, Object?> snap(Order o) =>
        jsonDecode(o.billSnapshot!) as Map<String, Object?>;

    test('a paid table starts the next guests from zero', () async {
      final first = await sent(tableB, {biryani: 2, tea: 1}); // 375
      await orders.pay(first.id, [
        PaymentInput(PaymentMethod.cash, Money(37500)),
      ]);
      var state = (await orders.tableStates()).firstWhere(
        (s) => s.table.id == tableB,
      );
      expect(state.orderIds, isEmpty);
      expect(state.runningTotal, Money.zero);

      final second = await sent(tableB, {tea: 2}); // 30
      expect(second.id, isNot(first.id));
      final billed = await orders.bill(second.id);
      expect(snap(billed)['grandTotal'], 3000);
      expect(await orders.itemsOf(second.id), hasLength(1));
      expect((await orders.totals(second.id)).grandTotal, Money(3000));
      // and the first bill is untouched
      expect(snap((await orders.getOrder(first.id))!)['grandTotal'], 37500);
      state = (await orders.tableStates()).firstWhere(
        (s) => s.table.id == tableB,
      );
      expect(state.runningTotal, Money(3000));
    });

    test('the printed bill holds only its own order', () async {
      final a = await sent(tableB, {biryani: 1});
      await orders.pay(a.id, [PaymentInput(PaymentMethod.cash, Money(18000))]);
      final b = await sent(tableB, {juice: 1});
      await orders.bill(b.id);
      final jobs = (await db.select(db.printJobs).get())
          .where((j) => j.kind == 'bill' && j.refId == b.id)
          .toList();
      expect(jobs, hasLength(1));
      final lines = (jsonDecode(jobs.single.payload) as Map)['items'] as List;
      expect(
        lines.map((l) => (l as Map)['name']),
        isNot(contains('Chicken Biryani')),
      );
    });

    test(
      'an unpaid billed table keeps its bill: new guests add to it',
      () async {
        // This is how the old bill can seem to "add up": the first guests were
        // billed but never paid, so the table still has their order.
        final first = await sent(tableB, {biryani: 1}); // 180
        await orders.bill(first.id);
        final state = (await orders.tableStates()).firstWhere(
          (s) => s.table.id == tableB,
        );
        expect(state.orderIds, [
          first.id,
        ]); // tapping the table opens THIS order
        expect(state.billed, isTrue);
        await orders.reopen(first.id);
        await orders.addItem(first.id, tea);
        await orders.sendKot(first.id);
        expect((await orders.totals(first.id)).grandTotal, Money(19500));
      },
    );

    test('two bills on one table show a combined running total', () async {
      final a = await sent(tableB, {tea: 1});
      final b = await sent(tableB, {tea: 2});
      final state = (await orders.tableStates()).firstWhere(
        (s) => s.table.id == tableB,
      );
      expect(state.orderIds, hasLength(2));
      expect(state.runningTotal, Money(4500));
      expect((await orders.totals(a.id)).grandTotal, Money(1500));
      expect((await orders.totals(b.id)).grandTotal, Money(3000));
    });

    test('takeaway orders never share items', () async {
      final a = await orders.openOrder(type: OrderType.takeaway);
      await orders.addItem(a.id, tea);
      await orders.sendKot(a.id);
      final b = await orders.openOrder(type: OrderType.takeaway);
      await orders.addItem(b.id, juice);
      await orders.sendKot(b.id);
      expect(await orders.itemsOf(a.id), hasLength(1));
      expect(await orders.itemsOf(b.id), hasLength(1));
    });
  });

  test('printer ids exist', () {
    expect(kitchenPrinter, isNotEmpty);
    expect(billPrinter, isNotEmpty);
  });
}
