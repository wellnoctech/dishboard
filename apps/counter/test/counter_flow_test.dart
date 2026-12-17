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

    late Directory dir;
    await tester.runAsync(() async {
      dir = Directory.systemTemp.createTempSync('dishboard_counter_test');
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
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
          runtimeProvider.overrideWith((ref) async {
            final rt = await CounterRuntime.start(dir: dir, port: 0);
            ref.onDispose(rt.stop);
            return rt;
          }),
        ],
        child: const CounterApp(),
      ),
    );
    await settle();

    expect(find.text('Welcome to DishBoard'), findsOneWidget);

    // Creating an account needs a valid email and password first.
    await tester.tap(find.byKey(const Key('setup-create')));
    await settle();
    expect(find.text('Enter a valid email address'), findsOneWidget);

    await tester.tap(find.text('No cloud'));
    await settle();
    expect(find.byKey(const Key('setup-email')), findsNothing);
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

    // Every item is listed at once, and the list can be narrowed down.
    expect(find.text('Tea'), findsOneWidget);
    await tester.tap(find.byKey(const Key('diet-veg')));
    await settle();
    expect(find.text('Chicken Biryani'), findsNothing);
    await tester.tap(find.byKey(const Key('diet-any')));
    await settle();
    await tester.tap(find.byKey(const Key('show-outOfStock')));
    await settle();
    expect(find.text('No items match these filters'), findsOneWidget);
    await tester.tap(find.byKey(const Key('show-all')));
    await settle();
    await tester.enterText(find.byKey(const Key('menu-search')), 'tea');
    await settle();
    expect(find.text('Tea'), findsOneWidget);
    expect(find.text('Chicken Biryani'), findsNothing);

    // A USB / installed printer can be added next to the LAN ones.
    await tester.pageBack(); // leave the menu screen
    await settle();
    await tester.tap(find.byKey(const Key('bo-Printers')));
    await settle();
    await tester.tap(find.byKey(const Key('add-printer')));
    await settle();
    await tester.enterText(
      find.byKey(const Key('printer-name')),
      'Kitchen USB',
    );
    await tester.tap(find.text('USB / installed'));
    await settle();
    await tester.enterText(find.byKey(const Key('printer-queue')), 'POS-80');
    await tester.tap(find.byKey(const Key('printer-save')));
    await settle();
    expect(find.textContaining('USB / installed: POS-80'), findsOneWidget);

    // Switch business: confirm, and the welcome screen returns with the old
    // database archived rather than deleted.
    await tester.pageBack(); // leave the menu screen
    await settle();
    await tester.tap(find.byKey(const Key('bo-Cloud and backups')));
    await settle();
    await tester.ensureVisible(find.byKey(const Key('switch-business-button')));
    await tester.tap(find.byKey(const Key('switch-business-button')));
    await settle();
    await tester.tap(find.text('Switch business').last);
    await settle();
    await settle();
    expect(find.text('Welcome to DishBoard'), findsOneWidget);
    final archived = Directory('${dir.path}/archive');
    expect(archived.existsSync(), isTrue);
    expect(archived.listSync().length, 1);
  });
}
