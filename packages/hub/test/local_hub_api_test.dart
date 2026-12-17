import 'package:dishboard_domain/dishboard_domain.dart';

import 'dart:async';

import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:test/test.dart';

import 'support/fixture.dart';

void main() {
  late Fixture f;
  setUp(() async => f = await Fixture.create());
  tearDown(() => f.close());

  group('login', () {
    test('right PIN signs in and carries the role permissions', () async {
      final api = await f.hub.loginWithPin('3333');
      expect(api.session.staff.name, 'Anas');
      expect(api.session.staff.can('takeOrders'), isTrue);
      expect(api.session.staff.can('settleBill'), isFalse);
      expect(await f.hub.apiForSession(api.session.token), isNotNull);
    });

    test('wrong PIN is refused', () async {
      expect(
        () => f.hub.loginWithPin('0000'),
        throwsA(
          isA<HubException>().having((e) => e.code, 'code', 'unauthorized'),
        ),
      );
    });

    test('five wrong PINs lock logins until the lockout passes', () async {
      for (var i = 0; i < 5; i++) {
        await f.hub.loginWithPin('0000').then((_) {}, onError: (_) {});
      }
      await expectLater(
        f.hub.loginWithPin('1111'),
        throwsA(isA<HubException>().having((e) => e.code, 'code', 'locked')),
      );
      f.now = f.now.add(const Duration(minutes: 2));
      expect((await f.hub.loginWithPin('1111')).session.staff.name, 'Owner');
    });

    test('a shared PIN asks who you are, then signs that person in', () async {
      final a = await f.hub.access.addStaff(
        name: 'Anu',
        role: Role.waiter,
        pin: '5555',
      );
      final b = await f.hub.access.addStaff(
        name: 'Binu',
        role: Role.waiter,
        pin: '5555',
      );
      await expectLater(
        f.hub.loginWithPin('5555'),
        throwsA(
          isA<HubChoiceException>().having(
            (e) => e.choices.map((c) => c.name).toSet(),
            'names',
            {'Anu', 'Binu'},
          ),
        ),
      );
      expect(
        (await f.hub.loginWithPin('5555', staffId: b.id)).session.staff.name,
        'Binu',
      );
      // a wrong person-id with the right PIN does not get in
      await expectLater(
        f.hub.loginWithPin('5555', staffId: 'nobody'),
        throwsA(isA<HubException>()),
      );
      expect(a.id, isNot(b.id));
    });

    test('sessions expire', () async {
      final api = await f.hub.loginWithPin('3333');
      f.now = f.now.add(const Duration(hours: 13));
      expect(await f.hub.apiForSession(api.session.token), isNull);
    });

    test('switched-off staff lose their session', () async {
      final api = await f.hub.loginWithPin('3333');
      await f.hub.access.updateStaff(api.staffId, active: false);
      expect(await f.hub.apiForSession(api.session.token), isNull);
    });

    test('logout ends the session', () async {
      final api = await f.hub.loginWithPin('3333');
      f.hub.logout(api.session.token);
      expect(await f.hub.apiForSession(api.session.token), isNull);
    });
  });

  group('pairing', () {
    test('a code works once and only until it expires', () async {
      final code = f.hub.createPairingCode();
      final r = await f.hub.pairDevice(code, 'Anas phone');
      expect(await f.hub.access.authenticateDevice(r.token), isNotNull);
      expect(
        () => f.hub.pairDevice(code, 'again'),
        throwsA(isA<HubException>()),
      );
      final late = f.hub.createPairingCode();
      f.now = f.now.add(const Duration(minutes: 11));
      expect(
        () => f.hub.pairDevice(late, 'late'),
        throwsA(isA<HubException>()),
      );
      expect(
        () => f.hub.pairDevice('000000', 'x'),
        throwsA(isA<HubException>()),
      );
    });

    test(
      'a phone belongs to one person and only their PIN works on it',
      () async {
        final anas = (await f.hub.access.listStaff()).firstWhere(
          (s) => s.name == 'Anas',
        );
        final r = await f.hub.pairDevice(
          f.hub.createPairingCode(staffId: anas.id),
          'ignored name',
        );
        expect(r.staffName, 'Anas');
        // The owner's PIN does not work on Anas's phone...
        await expectLater(
          f.hub.loginWithPin('1111', deviceId: r.deviceId),
          throwsA(isA<HubException>()),
        );
        // ...his own does, and it signs in as him.
        final api = await f.hub.loginWithPin('3333', deviceId: r.deviceId);
        expect(api.session.staff.name, 'Anas');
      },
    );

    test('pairing again replaces the person\'s old phone', () async {
      final anas = (await f.hub.access.listStaff()).firstWhere(
        (s) => s.name == 'Anas',
      );
      final first = await f.hub.pairDevice(
        f.hub.createPairingCode(staffId: anas.id),
        'x',
      );
      final second = await f.hub.pairDevice(
        f.hub.createPairingCode(staffId: anas.id),
        'x',
      );
      expect(await f.hub.access.authenticateDevice(first.token), isNull);
      expect(await f.hub.access.authenticateDevice(second.token), isNotNull);
    });

    test('a switched-off person cannot be paired', () async {
      final anas = (await f.hub.access.listStaff()).firstWhere(
        (s) => s.name == 'Anas',
      );
      final code = f.hub.createPairingCode(staffId: anas.id);
      await f.hub.access.updateStaff(anas.id, active: false);
      expect(() => f.hub.pairDevice(code, 'x'), throwsA(isA<HubException>()));
    });
  });

  group('permissions', () {
    test(
      'waiter can take orders and send KOTs but not bill or discount',
      () async {
        final w = await f.hub.loginWithPin('3333');
        var o = await w.openOrder(tableId: f.tableId);
        o = await w.addItem(o.id, f.biryaniId, quantity: 2);
        o = await w.sendKot(o.id);
        expect(o.items.single.status, 'sent');
        expect(
          () => w.bill(o.id),
          throwsA(
            isA<HubException>().having((e) => e.code, 'code', 'forbidden'),
          ),
        );
        expect(
          () => w.setDiscount(o.id, percentBp: 500),
          throwsA(isA<HubException>()),
        );
        expect(() => w.voidOrder(o.id, 'x'), throwsA(isA<HubException>()));
      },
    );

    test('waiter cannot cancel an item after it went to the kitchen', () async {
      final w = await f.hub.loginWithPin('3333');
      var o = await w.openOrder(tableId: f.tableId);
      o = await w.addItem(o.id, f.teaId);
      final itemId = o.items.single.id;
      o = await w.sendKot(o.id);
      expect(
        () => w.cancelItem(o.id, itemId, 'oops'),
        throwsA(isA<HubException>().having((e) => e.code, 'code', 'forbidden')),
      );
      final owner = await f.hub.loginWithPin('1111');
      expect((await owner.cancelItem(o.id, itemId, 'oops')).liveItems, isEmpty);
    });

    test('waiter may remove an unsent item', () async {
      final w = await f.hub.loginWithPin('3333');
      var o = await w.openOrder(tableId: f.tableId);
      o = await w.addItem(o.id, f.teaId);
      o = await w.cancelItem(o.id, o.items.single.id, 'mistake');
      expect(o.liveItems, isEmpty);
    });

    test('cashier bills and takes payment', () async {
      final w = await f.hub.loginWithPin('3333');
      var o = await w.openOrder(tableId: f.tableId);
      o = await w.addItem(o.id, f.biryaniId);
      await w.sendKot(o.id);
      final c = await f.hub.loginWithPin('2222');
      o = await c.bill(o.id);
      expect(o.invoiceNo, isNotNull);
      o = await c.pay(o.id, [PaymentDto('cash', o.totals.grandTotalPaise)]);
      expect(o.status, 'paid');
    });

    test('rule violations surface as HubException with a message', () async {
      final w = await f.hub.loginWithPin('3333');
      final o = await w.openOrder(tableId: f.tableId);
      expect(
        () => w.sendKot(o.id),
        throwsA(
          isA<HubException>().having(
            (e) => e.message,
            'message',
            'Nothing new to send',
          ),
        ),
      );
    });
  });

  group('live events', () {
    test('changes are announced to listeners', () async {
      final w = await f.hub.loginWithPin('3333');
      final seen = <HubEvent>[];
      final sub = w.events().listen(seen.add);
      final o = await w.openOrder(tableId: f.tableId);
      await w.addItem(o.id, f.teaId);
      await Future<void>.delayed(Duration.zero);
      expect(
        seen.where((e) => e.type == 'order' && e.orderId == o.id),
        isNotEmpty,
      );
      expect(seen.where((e) => e.type == 'tables'), isNotEmpty);
      await sub.cancel();
    });
  });

  group('reading', () {
    test('menu carries items, floors, tables and price overrides', () async {
      final ac = await f.hub.catalog.addPriceCategory('AC');
      await f.hub.catalog.setItemPrice(f.biryaniId, ac.id, 20000);
      final api = await f.hub.loginWithPin('3333');
      final m = await api.menu();
      expect(m.restaurantName, 'Meelad Restaurant');
      expect(m.items, hasLength(2));
      expect(m.tables, hasLength(2));
      final b = m.items.firstWhere((i) => i.name == 'Biryani');
      expect(b.priceFor(ac.id), 20000);
      expect(b.priceFor(null), 18000);
    });

    test('table states follow orders', () async {
      final w = await f.hub.loginWithPin('3333');
      var states = await w.tables();
      expect(states.every((s) => s.status == 'free'), isTrue);
      final o = await w.openOrder(tableId: f.tableId);
      await w.addItem(o.id, f.teaId);
      // still free until the kitchen is told
      expect(
        (await w.tables()).firstWhere((s) => s.tableId == f.tableId).status,
        'free',
      );
      await w.sendKot(o.id);
      states = await w.tables();
      final t = states.firstWhere((s) => s.tableId == f.tableId);
      expect(t.status, 'occupied');
      expect(t.runningTotalPaise, 1500);
    });

    test('order dto carries totals and waiter name', () async {
      final w = await f.hub.loginWithPin('3333');
      var o = await w.openOrder(tableId: f.tableId, guestCount: 3);
      o = await w.addItem(o.id, f.biryaniId, quantity: 2);
      expect(o.waiterName, 'Anas');
      expect(o.guestCount, 3);
      expect(o.totals.grandTotalPaise, 36000);
    });
  });

  group('customers', () {
    test('waiter can search but only staff with the right can add', () async {
      final c = await f.hub.loginWithPin('2222');
      await c.addCustomer('Rahim', phone: '9847012345');
      expect(
        () => c.addCustomer('Dup', phone: '9847012345'),
        throwsA(isA<HubException>()),
      );
      final w = await f.hub.loginWithPin('3333');
      expect(await w.searchCustomers('rah'), hasLength(1));
      expect(() => w.addCustomer('Nope'), throwsA(isA<HubException>()));
    });
  });

  test('stream subscription helper compiles', () {
    expect(StreamController<int>().stream, isA<Stream<int>>());
  });
}
