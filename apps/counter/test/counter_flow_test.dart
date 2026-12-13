import 'dart:io';

import 'package:dishboard_counter/src/app.dart';
import 'package:dishboard_counter/src/runtime.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('first run: set up, sample menu, Back Office opens', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    late CounterRuntime rt;
    late Directory dir;
    await tester.runAsync(() async {
      dir = Directory.systemTemp.createTempSync('dishboard_counter_test');
      rt = await CounterRuntime.start(dir: dir, port: 0);
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        await rt.stop();
        dir.deleteSync(recursive: true);
      });
    });

    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...sessionOverrides(),
          runtimeProvider.overrideWith((ref) => rt),
        ],
        child: const CounterApp(),
      ),
    );
    await settle();

    expect(find.text('Welcome to DishBoard'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('setup-restaurant')),
      'Meelad Restaurant',
    );
    await tester.enterText(find.byKey(const Key('setup-owner')), 'Owner');
    await tester.enterText(find.byKey(const Key('setup-pin')), '1234');
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(find.byKey(const Key('setup-create')));
    await settle();

    // Signed in as the owner, tables from the sample data are visible.
    expect(find.text('Tables'), findsWidgets);
    expect(find.text('A1'), findsOneWidget);

    await tester.tap(find.text('Back Office'));
    await settle();
    await tester.tap(find.byKey(const Key('bo-Menu')));
    await settle();
    expect(find.text('Biryani'), findsWidgets);
    expect(find.text('Chicken Biryani'), findsOneWidget);
  });
}
