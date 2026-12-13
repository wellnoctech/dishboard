import 'dart:async';

import 'package:dishboard_hub/dishboard_hub.dart';
import 'package:dishboard_hub_client/dishboard_hub_client.dart';
import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

import 'support/fixture.dart';

void main() {
  late Fixture f;
  late HubServer server;
  late HubConnection conn;

  setUp(() async {
    f = await Fixture.create();
    server = await HubServer.start(f.hub, port: 0, address: '127.0.0.1');
    conn = HubConnection(HubAddress('127.0.0.1', server.port));
  });
  tearDown(() async {
    conn.close();
    await server.stop();
    await f.close();
  });

  Future<void> pair() async =>
      conn.pair(f.hub.createPairingCode(), 'Test phone');

  test('ping needs no pairing and reports the hub name', () async {
    final p = await conn.ping();
    expect(p.hubName, 'DishBoard counter');
    expect(p.isCompatible, isTrue);
  });

  test('an unpaired phone is refused everywhere else', () async {
    await expectLater(
      conn.login('3333'),
      throwsA(
        isA<HubException>().having((e) => e.code, 'code', 'unauthorized'),
      ),
    );
  });

  test('wrong pairing code is refused, right code pairs once', () async {
    await expectLater(conn.pair('000000', 'x'), throwsA(isA<HubException>()));
    final code = f.hub.createPairingCode();
    await conn.pair(code, 'Phone');
    await expectLater(conn.pair(code, 'Phone 2'), throwsA(isA<HubException>()));
  });

  test('pairing then PIN login gives a session with permissions', () async {
    await pair();
    final api = await conn.login('3333');
    expect(api.session.staff.name, 'Anas');
    expect(api.session.staff.can('takeOrders'), isTrue);
    await expectLater(
      conn.login('9999'),
      throwsA(
        isA<HubException>().having((e) => e.message, 'message', 'Wrong PIN'),
      ),
    );
  });

  test('a waiter runs a whole order over the network', () async {
    await pair();
    final api = await conn.login('3333');
    final menu = await api.menu();
    expect(menu.items.map((i) => i.name), containsAll(['Biryani', 'Tea']));

    var o = await api.openOrder(tableId: menu.tables.first.id, guestCount: 2);
    o = await api.addItem(o.id, f.biryaniId, quantity: 2, note: 'spicy');
    o = await api.addItem(o.id, f.teaId);
    expect(o.items, hasLength(2));
    o = await api.sendKot(o.id);
    expect(o.items.every((i) => i.status == 'sent'), isTrue);
    expect(
      (await api.tables()).firstWhere((t) => t.tableId == o.tableId).status,
      'occupied',
    );
    expect(o.totals.grandTotalPaise, 37500);

    // KOT was queued for the kitchen printer by the hub
    expect(await f.hub.printWorker.pendingCount(), 1);

    // the waiter cannot take payment
    await expectLater(
      api.bill(o.id),
      throwsA(isA<HubException>().having((e) => e.code, 'code', 'forbidden')),
    );

    // the cashier on another phone does
    final cashier = await conn.login('2222');
    o = await cashier.bill(o.id);
    o = await cashier.pay(o.id, [PaymentDto('upi', o.totals.grandTotalPaise)]);
    expect(o.status, 'paid');
    expect((await api.tables()).every((t) => t.status == 'free'), isTrue);
  });

  test('rule violations come back as readable errors', () async {
    await pair();
    final api = await conn.login('3333');
    final tableId = (await api.menu()).tables.first.id;
    final o = await api.openOrder(tableId: tableId);
    await expectLater(
      api.sendKot(o.id),
      throwsA(
        isA<HubException>().having(
          (e) => e.message,
          'message',
          'Nothing new to send',
        ),
      ),
    );
  });

  test('a retried command is not applied twice', () async {
    await pair();
    final api = await conn.login('3333');
    final o = await api.openOrder(tableId: (await api.menu()).tables.first.id);
    // send the same command id twice by hand
    final h = {
      'content-type': 'application/json',
      'authorization': 'Bearer ${conn.deviceToken}',
      'x-session': api.session.token,
      'x-command-id': 'fixed-command-1',
    };
    final uri = Uri.parse(
      'http://127.0.0.1:${server.port}/api/orders/${o.id}/items',
    );
    final body = '{"menuItemId":"${f.teaId}","quantity":1}';
    final c = HttpClientShim();
    final r1 = await c.post(uri, h, body);
    final r2 = await c.post(uri, h, body);
    expect(r1, r2);
    final after = await api.order(o.id);
    expect(after.items.single.quantity, 1);
  });

  test('live events reach another phone', () async {
    await pair();
    final waiter = await conn.login('3333');
    final cashier = await conn.login('2222');
    final events = <HubEvent>[];
    final sub = cashier.events().listen(events.add);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final o = await waiter.openOrder(
      tableId: (await waiter.menu()).tables.first.id,
    );
    await waiter.addItem(o.id, f.teaId);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(
      events.where((e) => e.type == 'order' && e.orderId == o.id),
      isNotEmpty,
    );
    await sub.cancel();
  });

  test('a revoked phone is cut off', () async {
    await pair();
    final api = await conn.login('3333');
    final d = (await f.hub.access.listDevices()).single;
    await f.hub.access.revokeDevice(d.id);
    await expectLater(api.menu(), throwsA(isA<HubException>()));
  });

  test('an unreachable hub gives a network error', () async {
    final lost = HubConnection(HubAddress('127.0.0.1', 1));
    await expectLater(
      lost.ping(),
      throwsA(isA<HubException>().having((e) => e.code, 'code', 'network')),
    );
    lost.close();
  });

  test('sessions can be ended', () async {
    await pair();
    final api = await conn.login('3333');
    f.hub.logout(api.session.token);
    await expectLater(
      api.menu(),
      throwsA(
        isA<HubException>().having((e) => e.code, 'code', 'unauthorized'),
      ),
    );
  });
}

/// Minimal POST helper returning the response body, for the replay test.
class HttpClientShim {
  Future<String> post(Uri uri, Map<String, String> headers, String body) async {
    final client = HttpClientImpl();
    return client.post(uri, headers, body);
  }
}

class HttpClientImpl {
  Future<String> post(Uri uri, Map<String, String> headers, String body) async {
    final c = http.Client();
    try {
      final r = await c.post(uri, headers: headers, body: body);
      return '${r.statusCode}:${r.body}';
    } finally {
      c.close();
    }
  }
}
