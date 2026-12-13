import 'package:dishboard_hub/dishboard_hub.dart';
import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fixture.dart';

class Harness {
  Harness(this.fixture, this.api);
  final Fixture fixture;
  final HubApi api;

  static Future<Harness> create(
    WidgetTester tester, {
    String pin = '2222',
  }) async {
    late Fixture f;
    late LocalHubApi api;
    await tester.runAsync(() async {
      f = await Fixture.create();
      api = await f.hub.loginWithPin(pin);
    });
    return Harness(f, api);
  }

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    Size size = const Size(1280, 800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [hubApiProvider.overrideWithValue(api)],
        child: MaterialApp(theme: buildTheme(), home: home),
      ),
    );
    await settle(tester);
  }

  /// Lets database and stream work finish.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> dispose(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(fixture.close);
  }
}
