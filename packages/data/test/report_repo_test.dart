import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:test/test.dart';

void main() {
  late HubDatabase db;
  late OrderRepo orders;
  late ReportRepo reports;
  late String table, biryani, tea, waiterId;
  late DateTime now;

  setUp(() async {
    now = DateTime.utc(2027, 1, 10, 6, 30); // 12:00 IST
    db = HubDatabase.memory(clock: () => now);
    final catalog = CatalogRepo(db);
    orders = OrderRepo(db, catalog, SettingsRepo(db));
    reports = ReportRepo(db);
    final floor = await catalog.addFloor('Hall');
    table = (await catalog.addTable(floor.id, 'T1')).id;
    final cat = await catalog.addCategory('Mains');
    final drinks = await catalog.addCategory('Drinks');
    biryani = (await catalog.addItem(
      categoryId: cat.id,
      name: 'Biryani',
      pricePaise: 18000,
    )).id;
    tea = (await catalog.addItem(
      categoryId: drinks.id,
      name: 'Tea',
      pricePaise: 1500,
    )).id;
    waiterId = (await AccessRepo(
      db,
    ).addStaff(name: 'Anas', role: Role.waiter, pin: '1234')).id;
  });
  tearDown(() => db.close());

  Future<void> sale({
    int biryanis = 0,
    int teas = 0,
    PaymentMethod method = PaymentMethod.cash,
    int guests = 2,
  }) async {
    final o = await orders.openOrder(
      tableId: table,
      waiterId: waiterId,
      guestCount: guests,
    );
    if (biryanis > 0) await orders.addItem(o.id, biryani, quantity: biryanis);
    if (teas > 0) await orders.addItem(o.id, tea, quantity: teas);
    await orders.sendKot(o.id);
    final total = (await orders.totals(o.id)).grandTotal;
    await orders.pay(o.id, [PaymentInput(method, total)]);
  }

  test('item report: portions, bills, revenue and cancellations', () async {
    await sale(biryanis: 2, teas: 1);
    await sale(biryanis: 1);
    // a portion ordered and cancelled does not count as sold
    final o = await orders.openOrder(tableId: table, waiterId: waiterId);
    final it = await orders.addItem(o.id, biryani);
    await orders.sendKot(o.id);
    await orders.cancelItem(it.id, 'changed mind');

    final rows = await reports.itemReport('2027-01-10', '2027-01-10');
    final b = rows.firstWhere((r) => r.name == 'Biryani');
    expect(b.quantity, 3);
    expect(b.orders, 2);
    expect(b.revenue, 54000);
    expect(b.averagePrice, 18000);
    expect(b.category, 'Mains');
    expect(b.cancelled, 1);
    final tea = rows.firstWhere((r) => r.name == 'Tea');
    expect(tea.quantity, 1);
    expect(tea.cancelled, 0);
  });

  test('filters narrow reports by order type and by waiter', () async {
    await sale(biryanis: 1);
    final take = await orders.openOrder(type: OrderType.takeaway);
    await orders.addItem(take.id, tea);
    await orders.sendKot(take.id);
    final total = (await orders.totals(take.id)).grandTotal;
    await orders.pay(take.id, [PaymentInput(PaymentMethod.cash, total)]);

    const day = '2027-01-10';
    expect((await reports.summary(day, day)).orders, 2);
    final dine = await reports.summary(
      day,
      day,
      f: const ReportFilter(orderType: 'dineIn'),
    );
    expect(dine.orders, 1);
    expect(dine.sales, 18000);
    final byWaiter = await reports.itemReport(
      day,
      day,
      f: ReportFilter(waiterId: waiterId),
    );
    expect(byWaiter.map((r) => r.name), ['Biryani']);
    final top = await reports.topItems(
      day,
      day,
      f: const ReportFilter(orderType: 'takeaway'),
    );
    expect(top.single.name, 'Tea');
  });

  test('empty range gives zeros', () async {
    final s = await reports.summary('2027-01-10', '2027-01-10');
    expect(s.orders, 0);
    expect(s.sales, 0);
    expect(s.averageOrder, 0);
  });

  test('summary counts only paid orders', () async {
    await sale(biryanis: 2); // 360
    await sale(teas: 2); // 30
    final open = await orders.openOrder(tableId: table);
    await orders.addItem(open.id, tea);
    final voided = await orders.openOrder(tableId: table);
    await orders.addItem(voided.id, tea);
    await orders.voidOrder(voided.id, 'test');
    final s = await reports.summary('2027-01-10', '2027-01-10');
    expect(s.orders, 2);
    expect(s.sales, 39000);
    expect(s.averageOrder, 19500);
    expect(s.voidedOrders, 1);
    expect(s.guests, 4);
  });

  test('merged orders are not counted as voids', () async {
    final a = await orders.openOrder(tableId: table);
    final b = await orders.openOrder(tableId: table);
    await orders.addItem(a.id, tea);
    await orders.addItem(b.id, tea);
    await orders.merge(b.id, a.id);
    expect((await reports.summary('2027-01-10', '2027-01-10')).voidedOrders, 0);
  });

  test('date range is respected', () async {
    await sale(teas: 1);
    now = now.add(const Duration(days: 1));
    await sale(teas: 1);
    expect((await reports.summary('2027-01-10', '2027-01-10')).orders, 1);
    expect((await reports.summary('2027-01-10', '2027-01-11')).orders, 2);
    final days = await reports.byDay('2027-01-10', '2027-01-11');
    expect(days.map((d) => d.key), ['2027-01-10', '2027-01-11']);
  });

  test('top items, categories, payment methods and waiters', () async {
    await sale(biryanis: 3, teas: 1, method: PaymentMethod.upi);
    await sale(biryanis: 1, method: PaymentMethod.cash);
    final top = await reports.topItems('2027-01-10', '2027-01-10');
    expect(top.first.name, 'Biryani');
    expect(top.first.quantity, 4);
    expect(top.first.revenue, 72000);

    final cats = await reports.byCategory('2027-01-10', '2027-01-10');
    expect(cats.first.key, 'Mains');
    expect(cats.first.amount, 72000);

    final pay = await reports.byPaymentMethod('2027-01-10', '2027-01-10');
    expect(pay.map((p) => p.key).toSet(), {'upi', 'cash'});

    final waiters = await reports.byWaiter('2027-01-10', '2027-01-10');
    expect(waiters.single.key, 'Anas');
    expect(waiters.single.count, 2);
    final types = await reports.byOrderType('2027-01-10', '2027-01-10');
    expect(types.single.key, 'dineIn');
  });

  test('busy hours use local time', () async {
    await sale(teas: 1); // 12:00 IST
    final hours = await reports.byHour('2027-01-10', '2027-01-10');
    expect(hours, hasLength(24));
    expect(hours[12].count, 1);
    expect(hours[6].count, 0);
  });

  test('cancelled items are counted and excluded from sales', () async {
    final o = await orders.openOrder(tableId: table);
    final i = await orders.addItem(o.id, biryani);
    await orders.addItem(o.id, tea);
    await orders.sendKot(o.id);
    await orders.cancelItem(i.id, 'wrong order');
    final total = (await orders.totals(o.id)).grandTotal;
    await orders.pay(o.id, [PaymentInput(PaymentMethod.cash, total)]);
    final s = await reports.summary('2027-01-10', '2027-01-10');
    expect(s.cancelledItems, 1);
    expect(s.sales, 1500);
  });
}
