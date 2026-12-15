import 'dart:convert';
import 'dart:io';

import 'package:dishboard_counter/src/runtime.dart';
import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:dishboard_sync/dishboard_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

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
  late Directory dir;
  late CounterRuntime rt;
  late List<CloudRecord> cloud;

  setUp(() async {
    // A business as the first computer left it in the cloud.
    final src = HubDatabase.memory();
    final catalog = CatalogRepo(src);
    final settings = SettingsRepo(src);
    await settings.save(
      const AppSettings(
        restaurantName: 'Meelad Restaurant',
        invoicePrefix: 'MEE',
      ),
    );
    await AccessRepo(src)
        .addStaff(name: 'Riyas', role: Role.owner, pin: '4321');
    final cat = await catalog.addCategory('Mains');
    await catalog.addItem(
      categoryId: cat.id,
      name: 'Biryani',
      pricePaise: 18000,
    );
    final sink = _Capture();
    await SyncWorker(db: src, sink: sink).runOnce();
    cloud = sink.records;
    await src.close();

    dir = Directory.systemTemp.createTempSync('dishboard-restore');
    rt = await CounterRuntime.start(dir: dir, port: 0);
  });
  tearDown(() async {
    await rt.stop();
    dir.deleteSync(recursive: true);
  });

  http.Client cloudFor({required bool ownsRestaurant}) => MockClient((r) async {
    final path = r.url.path;
    if (path.endsWith('/auth/v1/token')) {
      final body = jsonDecode(r.body) as Map;
      if (body['password'] != 'secret1') {
        return http.Response(
          jsonEncode({'error_code': 'invalid_credentials'}),
          400,
        );
      }
      return http.Response(jsonEncode({'access_token': 'tok'}), 200);
    }
    if (path.endsWith('/rest/v1/members')) {
      return http.Response(
        jsonEncode([
          if (ownsRestaurant)
            {
              'role': 'owner',
              'restaurants': {
                'id': 'rid-1',
                'name': 'Meelad Restaurant',
                'created_at': '2027-01-01T00:00:00Z',
              },
            },
        ]),
        200,
      );
    }
    if (path.endsWith('/rest/v1/records')) {
      final off = int.parse(r.url.queryParameters['offset']!);
      return http.Response.bytes(
        utf8.encode(
          jsonEncode([
            if (off == 0)
              for (final c in cloud)
                {
                  'entity': c.entity,
                  'id': c.id,
                  'data': c.data,
                  'deleted': c.deleted,
                },
          ]),
        ),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
    return http.Response('nope', 404);
  });

  test('signing in finds the business on the account', () async {
    final login = await CounterRuntime.cloudSignIn(
      ' riyas@example.com ',
      'secret1',
      create: false,
      client: cloudFor(ownsRestaurant: true),
    );
    expect(login.email, 'riyas@example.com');
    expect(login.restaurants.single.name, 'Meelad Restaurant');
  });

  test('a wrong password says so and finds nothing', () async {
    await expectLater(
      CounterRuntime.cloudSignIn(
        'riyas@example.com',
        'wrong-one',
        create: false,
        client: cloudFor(ownsRestaurant: true),
      ),
      throwsA(
        isA<CloudException>().having(
          (e) => e.message,
          'message',
          'Wrong email or password',
        ),
      ),
    );
  });

  test('an account without a restaurant lists none', () async {
    final login = await CounterRuntime.cloudSignIn(
      'new@example.com',
      'secret1',
      create: false,
      client: cloudFor(ownsRestaurant: false),
    );
    expect(login.restaurants, isEmpty);
  });

  test('opening the business restores it and remembers the login', () async {
    expect(await rt.hasBusiness(), isFalse);
    final client = cloudFor(ownsRestaurant: true);
    final login = await CounterRuntime.cloudSignIn(
      'riyas@example.com',
      'secret1',
      create: false,
      client: client,
    );
    final result = await rt.restoreFromCloud(
      login,
      login.restaurants.single,
      client: client,
    );
    expect(result.staffNeedingPin, isEmpty);
    expect(await rt.hasBusiness(), isTrue);
    expect((await rt.hub.settings.load()).restaurantName, 'Meelad Restaurant');
    expect(await rt.hub.settings.getRaw('cloud.restaurantId'), 'rid-1');
    expect(await rt.hub.settings.getRaw('cloud.email'), 'riyas@example.com');
    // The owner signs in with the PIN they always used.
    final api = await rt.hub.loginWithPin('4321');
    expect(api.session.staff.name, 'Riyas');
    // Restored rows are not uploaded again.
    expect((await rt.sync!.status()).pending, 0);
  });

  test('a computer that already has a business is never overwritten', () async {
    final client = cloudFor(ownsRestaurant: true);
    final login = await CounterRuntime.cloudSignIn(
      'riyas@example.com',
      'secret1',
      create: false,
      client: client,
    );
    await rt.restoreFromCloud(login, login.restaurants.single, client: client);
    await expectLater(
      rt.restoreFromCloud(login, login.restaurants.single, client: client),
      throwsA(isA<StateError>()),
    );
  });
}
