// Writes menu data through the real repositories, lets the sync worker
// upload it, then counts what arrived. Credentials come from the environment.
import 'dart:convert';
import 'dart:io';

import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_sync/dishboard_sync.dart';
import 'package:http/http.dart' as http;

const _url = 'https://xhiahqajthqwobeckrwj.supabase.co';
const _key = 'sb_publishable_wQDBWpNIngOHDtxp6k1Mvw_TfqEVzns';

Future<void> main() async {
  final auth = SupabaseAuth(
    url: _url,
    anonKey: _key,
    email: Platform.environment['DISHBOARD_EMAIL']!,
    password: Platform.environment['DISHBOARD_PASSWORD']!,
  );
  final rid = await registerRestaurant(
    url: _url,
    anonKey: _key,
    auth: auth,
    name: 'DishBoard live check',
  );
  final db = HubDatabase.memory();
  final catalog = CatalogRepo(db);
  final cat = await catalog.addCategory('Live check food');
  await catalog.addItem(
    categoryId: cat.id,
    name: 'Live check biryani',
    pricePaise: 18000,
  );

  final worker = SyncWorker(
    db: db,
    sink: SupabaseSink(url: _url, anonKey: _key, restaurantId: rid, auth: auth),
  );
  final before = await worker.status();
  await worker.runOnce();
  final after = await worker.status();
  stdout.writeln(
    'pending before: ${before.pending}, after: ${after.pending}, '
    'error: ${after.lastError}',
  );

  final token = await auth.accessToken();
  final r = await http.get(
    Uri.parse('$_url/rest/v1/records?restaurant_id=eq.$rid&select=entity,id'),
    headers: {'apikey': _key, 'authorization': 'Bearer $token'},
  );
  final rows = (jsonDecode(r.body) as List).cast<Map<String, dynamic>>();
  final byEntity = <String, int>{};
  for (final x in rows) {
    byEntity.update(x['entity'] as String, (n) => n + 1, ifAbsent: () => 1);
  }
  stdout.writeln('in the cloud: $byEntity');
  exit(0);
}
