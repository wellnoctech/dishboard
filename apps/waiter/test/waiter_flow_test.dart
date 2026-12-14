import 'dart:io';

import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:dishboard_hub/dishboard_hub.dart';
import 'package:dishboard_waiter/src/app.dart';
import 'package:dishboard_waiter/src/connection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('pair by code, sign in with PIN, see tables, stay paired', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    HttpOverrides.global = null; // allow real localhost requests
    SharedPreferences.setMockInitialValues({});

    late Hub hub;
    late HubServer server;
    late String code;
    await tester.runAsync(() async {
      hub = Hub(db: HubDatabase.memory());
      final floor = await hub.catalog.addFloor('Hall');
      await hub.catalog.addTable(floor.id, 'T1');
      await hub.access.addStaff(name: 'Anas', role: Role.waiter, pin: '3333');
      server = await HubServer.start(hub, port: 0, address: '127.0.0.1');
      code = hub.createPairingCode();
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        await server.stop();
        await hub.close();
      });
    });

    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    await tester.pumpWidget(
      ProviderScope(overrides: waiterOverrides(), child: const WaiterApp()),
    );
    await settle();
    expect(find.text('Connect to the counter'), findsOneWidget);

    await tester.tap(find.text('Enter the code by hand'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('host')), '127.0.0.1');
    await tester.enterText(find.byKey(const Key('code')), 'WRONG');
    await tester.tap(find.byKey(const Key('pair')));
    await settle();
    expect(find.text('Connect to the counter'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('code')));
    await tester.enterText(find.byKey(const Key('code')), code);
    final port = server.port;
    await tester.ensureVisible(find.byKey(const Key('port')));
    await tester.enterText(find.byKey(const Key('port')), '$port');
    await tester.tap(find.byKey(const Key('pair')));
    await settle();

    // Paired: now asks for a PIN.
    expect(find.text('Enter your PIN'), findsOneWidget);
    for (final d in '3333'.split('')) {
      await tester.tap(find.text(d).first);
      await tester.pump();
    }
    await settle();
    await tester.tap(find.text('OK'));
    await settle();
    await settle();
    expect(find.text('T1'), findsOneWidget);

    // The pairing was remembered for next time.
    final saved = await tester.runAsync(HubStore().load);
    expect(saved?.port, port);

    // Let connection timeouts and reconnect timers run out.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });
}
