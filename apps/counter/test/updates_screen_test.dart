import 'dart:convert';
import 'dart:io';

import 'package:dishboard_counter/src/backoffice/updates_screen.dart';
import 'package:dishboard_counter/src/runtime.dart';
import 'package:dishboard_counter/src/update_service.dart';
import 'package:dishboard_updater/dishboard_updater.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('shows the version, finds an update, refuses while busy', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('dishboard-upd');
    late CounterRuntime rt;
    await tester.runAsync(() async {
      rt = await CounterRuntime.start(dir: dir, port: 0);
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await rt.stop();
        dir.deleteSync(recursive: true);
      });
    });

    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'version': '9.9.9',
          'url': 'https://dl.example.com/DishBoard-Setup-9.9.9.exe',
          'sha256': 'a' * 64,
          'notes': 'Faster billing',
        }),
        200,
      ),
    );
    final service = UpdateService(
      rt,
      current: AppVersion.parse('0.1.0'),
      urls: [Uri.parse('https://m.test/latest.json')],
      client: client,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appVersionProvider.overrideWith(
            (_) async => AppVersion.parse('0.1.0'),
          ),
          updateServiceProvider.overrideWith((_) async => service),
        ],
        child: const MaterialApp(home: UpdatesScreen()),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Version 0.1.0'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('update-check')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    expect(find.byKey(const Key('update-available')), findsOneWidget);
    expect(find.text('Faster billing'), findsOneWidget);

    // An open order blocks the install and says why.
    await tester.runAsync(() async {
      final cat = await rt.hub.catalog.addFloor('Hall');
      final table = await rt.hub.catalog.addTable(cat.id, 'A1');
      final o = await rt.hub.orders.openOrder(tableId: table.id);
      final item = await rt.hub.catalog.addItem(
        categoryId: (await rt.hub.catalog.addCategory('Mains')).id,
        name: 'Tea',
        pricePaise: 1500,
      );
      await rt.hub.orders.addItem(o.id, item.id);
      await rt.hub.orders.sendKot(o.id);
      expect(await service.installBlockers(), isNotEmpty);
    });
  });
}
