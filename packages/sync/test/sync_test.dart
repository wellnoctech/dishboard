import 'dart:convert';

import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:dishboard_sync/dishboard_sync.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

class FakeSink implements RemoteSink {
  final batches = <List<OutboxRecord>>[];
  bool down = false;
  @override
  Future<void> upload(List<OutboxRecord> records) async {
    if (down) throw Exception('no internet');
    batches.add(records);
  }
}

void main() {
  late HubDatabase db;
  late DateTime now;
  late FakeSink sink;
  late SyncWorker worker;
  late CatalogRepo catalog;

  setUp(() {
    now = DateTime.utc(2027, 1, 10, 6, 30);
    db = HubDatabase.memory(clock: () => now);
    sink = FakeSink();
    worker = SyncWorker(db: db, sink: sink, batchSize: 3);
    catalog = CatalogRepo(db);
  });
  tearDown(() => db.close());

  test('uploads everything pending in batches and marks it done', () async {
    for (var i = 0; i < 7; i++) {
      await catalog.addCategory('C$i');
    }
    expect((await worker.status()).pending, 7);
    expect(await worker.runOnce(), 7);
    expect(sink.batches.map((b) => b.length), [3, 3, 1]);
    expect((await worker.status()).pending, 0);
    expect(await worker.runOnce(), 0);
  });

  test('only the newest change of a row is sent within a batch', () async {
    final c = await catalog.addCategory('A');
    await catalog.updateCategory(c.id, name: 'B');
    await catalog.updateCategory(c.id, name: 'C');
    await worker.runOnce();
    expect(sink.batches.single, hasLength(1));
    expect(sink.batches.single.single.data['name'], 'C');
  });

  test('deletes are sent as deletes', () async {
    final c = await catalog.addCategory('A');
    await worker.runOnce();
    await catalog.deleteCategory(c.id);
    await worker.runOnce();
    expect(sink.batches.last.single.isDelete, isTrue);
  });

  test('when the internet is down nothing is lost and it backs off', () async {
    await catalog.addCategory('A');
    sink.down = true;
    expect(await worker.runOnce(), 0);
    var s = await worker.status();
    expect(s.pending, 1);
    expect(s.healthy, isFalse);
    expect(s.lastError, contains('no internet'));

    // too soon to retry
    sink.down = false;
    expect(await worker.runOnce(), 0);
    expect(sink.batches, isEmpty);

    now = now.add(const Duration(seconds: 10));
    expect(await worker.runOnce(), 1);
    s = await worker.status();
    expect(s.healthy, isTrue);
    expect(s.pending, 0);
    expect(s.lastSuccess, isNotNull);
  });

  test('backoff grows with repeated failures and can be bypassed', () async {
    await catalog.addCategory('A');
    sink.down = true;
    await worker.runOnce();
    now = now.add(const Duration(seconds: 6));
    await worker.runOnce();
    expect((await worker.status()).consecutiveFailures, 2);
    sink.down = false;
    expect(await worker.runOnce(ignoreBackoff: true), 1);
  });

  test('purge removes old uploaded rows only', () async {
    await catalog.addCategory('A');
    await worker.runOnce();
    await catalog.addCategory('B');
    now = now.add(const Duration(days: 8));
    expect(await worker.purgeUploaded(), 1);
    expect((await worker.status()).pending, 1);
  });

  test('a staff upload carries the PIN hash but never the PIN', () async {
    final access = AccessRepo(db);
    await access.addStaff(name: 'A', role: Role.waiter, pin: '1234');
    await worker.runOnce();
    final all = sink.batches.expand((b) => b).toList();
    expect(all.any((r) => jsonEncode(r.data).contains('pinHash')), isTrue);
    expect(all.any((r) => jsonEncode(r.data).contains('1234')), isFalse);
  });

  group('SupabaseSink', () {
    test('posts upserts with the right headers and body', () async {
      final calls = <http.Request>[];
      final client = MockClient((req) async {
        calls.add(req);
        if (req.url.path.endsWith('/token')) {
          return http.Response(
            jsonEncode({
              'access_token': 'tok1',
              'refresh_token': 'ref1',
              'expires_in': 3600,
            }),
            200,
          );
        }
        return http.Response('', 201);
      });
      final auth = SupabaseAuth(
        url: 'https://x.supabase.co',
        anonKey: 'anon',
        email: 'o@x.com',
        password: 'pw',
        client: client,
        clock: () => now,
      );
      final s = SupabaseSink(
        url: 'https://x.supabase.co',
        anonKey: 'anon',
        restaurantId: 'rest-1',
        auth: auth,
        client: client,
      );
      await catalog.addCategory('Biryani');
      final w = SyncWorker(db: db, sink: s);
      expect(await w.runOnce(), 1);

      final post = calls.last;
      expect(post.url.path, '/rest/v1/records');
      expect(post.url.query, contains('on_conflict=restaurant_id,entity,id'));
      expect(post.headers['authorization'], 'Bearer tok1');
      expect(post.headers['apikey'], 'anon');
      expect(post.headers['prefer'], contains('merge-duplicates'));
      final body = jsonDecode(post.body) as List;
      expect(body.single['restaurant_id'], 'rest-1');
      expect(body.single['entity'], 'categories');
      expect(body.single['data']['name'], 'Biryani');
      expect(body.single['deleted'], false);
    });

    test('an error answer keeps the change queued', () async {
      final client = MockClient((req) async {
        if (req.url.path.endsWith('/token')) {
          return http.Response(
            jsonEncode({'access_token': 't', 'expires_in': 3600}),
            200,
          );
        }
        return http.Response('{"message":"nope"}', 403);
      });
      final auth = SupabaseAuth(
        url: 'https://x.supabase.co',
        anonKey: 'a',
        email: 'e',
        password: 'p',
        client: client,
      );
      final s = SupabaseSink(
        url: 'https://x.supabase.co',
        anonKey: 'a',
        restaurantId: 'r',
        auth: auth,
        client: client,
      );
      await catalog.addCategory('X');
      final w = SyncWorker(db: db, sink: s);
      expect(await w.runOnce(), 0);
      expect((await w.status()).pending, 1);
      expect((await w.status()).lastError, contains('403'));
    });

    test('the token is reused until it expires, then refreshed', () async {
      var grants = 0;
      final client = MockClient((req) async {
        grants++;
        return http.Response(
          jsonEncode({
            'access_token': 'tok$grants',
            'refresh_token': 'r',
            'expires_in': 120,
          }),
          200,
        );
      });
      final auth = SupabaseAuth(
        url: 'u',
        anonKey: 'a',
        email: 'e',
        password: 'p',
        client: client,
        clock: () => now,
      );
      expect(await auth.accessToken(), 'tok1');
      expect(await auth.accessToken(), 'tok1');
      expect(grants, 1);
      now = now.add(const Duration(seconds: 90));
      expect(await auth.accessToken(), 'tok2');
    });
  });
}
