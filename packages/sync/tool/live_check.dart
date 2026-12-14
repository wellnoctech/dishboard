// Checks the real cloud connection end to end: sign in, create the
// restaurant, upload one test record and read it back.
//
//   DISHBOARD_EMAIL=you@example.com DISHBOARD_PASSWORD=... \
//     dart run tool/live_check.dart
//
// Credentials come from the environment only and are never stored.
import 'dart:convert';
import 'dart:io';

import 'package:dishboard_sync/dishboard_sync.dart';
import 'package:http/http.dart' as http;

const _url = 'https://xhiahqajthqwobeckrwj.supabase.co';
const _key = 'sb_publishable_wQDBWpNIngOHDtxp6k1Mvw_TfqEVzns';

Future<void> main() async {
  final email = Platform.environment['DISHBOARD_EMAIL'];
  final password = Platform.environment['DISHBOARD_PASSWORD'];
  if (email == null || password == null) {
    stderr.writeln('Set DISHBOARD_EMAIL and DISHBOARD_PASSWORD first.');
    exit(2);
  }
  final auth = SupabaseAuth(
    url: _url,
    anonKey: _key,
    email: email,
    password: password,
  );
  final rid = await registerRestaurant(
    url: _url,
    anonKey: _key,
    auth: auth,
    name: 'DishBoard live check',
  );
  stdout.writeln('1. signed in and restaurant ready: $rid');

  final sink = SupabaseSink(
    url: _url,
    anonKey: _key,
    restaurantId: rid,
    auth: auth,
  );
  await sink.upload([
    OutboxRecord(
      seq: 1,
      entity: 'live_check',
      rowId: 'check-1',
      data: {'hello': 'cloud', 'at': DateTime.now().toIso8601String()},
      op: 'upsert',
      changedAt: DateTime.now(),
    ),
  ]);
  stdout.writeln('2. uploaded a test record');

  final token = await auth.accessToken();
  final r = await http.get(
    Uri.parse('$_url/rest/v1/records?entity=eq.live_check&select=id,data'),
    headers: {'apikey': _key, 'authorization': 'Bearer $token'},
  );
  final rows = jsonDecode(r.body) as List;
  stdout.writeln('3. read back ${rows.length} record(s): ${r.body}');
  exit(rows.isEmpty ? 1 : 0);
}
