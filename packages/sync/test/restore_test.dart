import 'dart:convert';

import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:dishboard_sync/dishboard_sync.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

class _Capture implements RemoteSink {
  final records = <CloudRecord>[];
  @override
  Future<void> upload(List<OutboxRecord> batch) async {
    for (final r in batch) {
      records.add(CloudRecord(r.entity, r.rowId, r.data, deleted: r.isDelete));
    }
  }
}

void main() {
  late DateTime now;
  late HubDatabase src;
  late _Capture cloud;

  setUp(() {
    now = DateTime.utc(2027, 1, 10, 6, 30);
    src = HubDatabase.memory(clock: () => now);
    cloud = _Capture();
  });
  tearDown(() => src.close());

  Future<String> buildRestaurant() async {
    final catalog = CatalogRepo(src);
    final settings = SettingsRepo(src);
    final orders = OrderRepo(src, catalog, settings);
    await settings.save(
      const AppSettings(
        restaurantName: 'Meelad Restaurant',
        invoicePrefix: 'MEE',
      ),
    );
    await AccessRepo(src)
        .addStaff(name: 'Riyaz', role: Role.owner, pin: '4321');
    await AccessRepo(src)
        .addStaff(name: 'Anas', role: Role.waiter, pin: '3333');
    final floor = await catalog.addFloor('Hall');
    final table = await catalog.addTable(floor.id, 'A1');
    final cat = await catalog.addCategory('Mains');
    final item = await catalog.addItem(
      categoryId: cat.id,
      name: 'Biryani',
      pricePaise: 18000,
    );
    await catalog.addPrinter(name: 'Bill', host: '10.0.0.6', purpose: 'bill');
    await CustomerRepo(src)
        .add(name: 'Anu', phone: '9847012345', place: 'Kasaragod');
    final o = await orders.openOrder(tableId: table.id);
    await orders.addItem(o.id, item.id, quantity: 2);
    await orders.sendKot(o.id);
    await orders.pay(o.id, [PaymentInput(PaymentMethod.cash, Money(36000))]);
    final w = SyncWorker(db: src, sink: cloud);
    await w.runOnce();
    return table.id;
  }

  test('a business comes back whole and numbering carries on', () async {
    final tableId = await buildRestaurant();

    final fresh = HubDatabase.memory(clock: () => now);
    addTearDown(fresh.close);
    final result = await restoreFromRecords(fresh, cloud.records);
    expect(result.records, greaterThan(10));
    expect(result.staffNeedingPin, isEmpty);

    final settings = SettingsRepo(fresh);
    expect((await settings.load()).restaurantName, 'Meelad Restaurant');
    final access = AccessRepo(fresh);
    expect((await access.findByPin('4321'))!.name, 'Riyaz'); // PINs survive
    expect((await access.findByPin('3333'))!.role, 'waiter');
    expect((await CustomerRepo(fresh).search('kasar')).single.name, 'Anu');

    // Order and invoice numbers continue, with no repeat.
    final catalog = CatalogRepo(fresh);
    final orders = OrderRepo(fresh, catalog, settings);
    final item = (await catalog.items()).first;
    final next = await orders.openOrder(tableId: tableId);
    await orders.addItem(next.id, item.id);
    await orders.sendKot(next.id);
    expect((await orders.getOrder(next.id))!.orderNo, 2);
    final billed = await orders.bill(next.id);
    expect(billed.invoiceNo, 'MEE/26-27/000002');
  });

  test('a staff record from an older cloud copy needs a new PIN', () async {
    await buildRestaurant();
    final old = [
      for (final r in cloud.records)
        if (r.entity == 'staff')
          CloudRecord(
            r.entity,
            r.id,
            Map.of(r.data)
              ..remove('pinHash')
              ..remove('pinSalt'),
          )
        else
          r,
    ];
    final fresh = HubDatabase.memory(clock: () => now);
    addTearDown(fresh.close);
    final result = await restoreFromRecords(fresh, old);
    expect(result.staffNeedingPin, hasLength(2));
    expect(await AccessRepo(fresh).findByPin('4321'), isNull);
    // They are switched off until someone gives them a new PIN.
    expect(await AccessRepo(fresh).listStaff(), isEmpty);
  });

  test('a failed restore leaves nothing behind', () async {
    await buildRestaurant();
    final broken = [
      ...cloud.records,
      const CloudRecord('orders', 'bad', {'id': 'bad'}),
    ];
    final fresh = HubDatabase.memory(clock: () => now);
    addTearDown(fresh.close);
    await expectLater(restoreFromRecords(fresh, broken), throwsA(anything));
    expect(await CatalogRepo(fresh).tables(), isEmpty);
    expect(await AccessRepo(fresh).listStaff(includeInactive: true), isEmpty);
  });

  group('cloud calls', () {
    CloudAccounts accounts(http.Response Function(http.Request) h) =>
        CloudAccounts(
          url: 'https://x.supabase.co',
          anonKey: 'k',
          client: MockClient((r) async => h(r)),
        );

    test('lists the restaurants of an account, oldest first', () async {
      final a = accounts(
        (r) => http.Response(
          jsonEncode([
            {
              'role': 'owner',
              'restaurants': {
                'id': 'b',
                'name': 'Second',
                'created_at': '2027-02-01T00:00:00Z',
              },
            },
            {
              'role': 'owner',
              'restaurants': {
                'id': 'a',
                'name': 'First',
                'created_at': '2027-01-01T00:00:00Z',
              },
            },
          ]),
          200,
        ),
      );
      final list = await a.restaurants('tok');
      expect(list.map((r) => r.name), ['First', 'Second']);
    });

    test('fetches records page by page', () async {
      final calls = <Uri>[];
      final a = accounts((r) {
        calls.add(r.url);
        final off = int.parse(r.url.queryParameters['offset']!);
        final rows = off == 0
            ? [
                {
                  'entity': 'floors',
                  'id': '1',
                  'data': {'id': '1'},
                  'deleted': false,
                },
                {
                  'entity': 'floors',
                  'id': '2',
                  'data': {'id': '2'},
                  'deleted': false,
                },
              ]
            : [
                {
                  'entity': 'floors',
                  'id': '3',
                  'data': {'id': '3'},
                  'deleted': true,
                },
              ];
        return http.Response(jsonEncode(rows), 200);
      });
      final got = await a.fetchRecords('tok', 'rid', pageSize: 2);
      expect(got.map((r) => r.id), ['1', '2', '3']);
      expect(got.last.deleted, isTrue);
      expect(calls, hasLength(2));
      expect(calls.first.queryParameters['restaurant_id'], 'eq.rid');
    });
  });
}
