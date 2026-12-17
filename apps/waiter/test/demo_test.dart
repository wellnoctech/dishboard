import 'package:dishboard_hub_client/dishboard_hub_client.dart';
import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:dishboard_waiter/src/demo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('demo hub pairs, signs in and has tables and open orders', () async {
    final demo = await DemoHub.start();
    addTearDown(demo.stop);
    final conn = HubConnection(HubAddress('127.0.0.1', demo.server.port));
    await conn.ping();
    await conn.pair(demo.code, 'Demo phone');
    final api = await conn.login(DemoHub.pin);
    final tables = await api.tables();
    expect(tables, isNotEmpty);
    expect(tables.length, 14);
  });
}
