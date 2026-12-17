import 'dart:io';

import 'package:dishboard_counter/src/reports_screen.dart';
import 'package:dishboard_counter/src/runtime.dart';
import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('csv quotes commas, quotes and line breaks', () {
    expect(
      toCsv([
        ['Item', 'Sold'],
        ['Biryani, chicken', 3],
        ['Say "hi"', 1],
      ]),
      'Item,Sold\n"Biryani, chicken",3\n"Say ""hi""",1\n',
    );
  });

  testWidgets('item report shows what sold and can be searched', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('dishboard-rep');
    late CounterRuntime rt;
    await tester.runAsync(() async {
      rt = await CounterRuntime.start(dir: dir, port: 0);
      final hub = rt.hub;
      final cat = await hub.catalog.addCategory('Mains');
      final biryani = await hub.catalog.addItem(
        categoryId: cat.id,
        name: 'Chicken Biryani',
        pricePaise: 20000,
      );
      final tea = await hub.catalog.addItem(
        categoryId: cat.id,
        name: 'Tea',
        pricePaise: 1500,
      );
      final floor = await hub.catalog.addFloor('Hall');
      final table = await hub.catalog.addTable(floor.id, 'T1');
      for (final n in [3, 2]) {
        final o = await hub.orders.openOrder(tableId: table.id);
        await hub.orders.addItem(o.id, biryani.id, quantity: n);
        await hub.orders.addItem(o.id, tea.id);
        await hub.orders.sendKot(o.id);
        final total = (await hub.orders.totals(o.id)).grandTotal;
        await hub.orders.pay(o.id, [PaymentInput(PaymentMethod.cash, total)]);
      }
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await rt.stop();
        dir.deleteSync(recursive: true);
      });
    });
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [hubProvider.overrideWithValue(rt.hub)],
        child: const MaterialApp(home: ReportsScreen()),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    expect(find.byKey(const Key('stat-sales')), findsOneWidget);

    await tester.tap(find.text('Items'));
    await tester.pumpAndSettle();
    // five portions of biryani went today, across two bills
    expect(find.text('Chicken Biryani'), findsOneWidget);
    expect(find.text('5'), findsWidgets);
    await tester.enterText(find.byKey(const Key('item-report-search')), 'tea');
    await tester.pumpAndSettle();
    expect(find.text('Chicken Biryani'), findsNothing);
    expect(find.text('Tea'), findsOneWidget);

    await tester.tap(find.text('Days'));
    await tester.pumpAndSettle();
    expect(find.text('Total'), findsOneWidget);
  });
}
