import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

/// An item on the menu grid, not the same text in the bill.
Finder menuItem(String name) =>
    find.descendant(of: find.byType(GridView), matching: find.text(name));

void main() {
  testWidgets('tables screen lists tables as free', (tester) async {
    final h = await Harness.create(tester);
    await h.pump(tester, const TablesScreen());
    expect(find.text('T1'), findsOneWidget);
    expect(find.text('T2'), findsOneWidget);
    expect(find.text('Free'), findsNWidgets(3)); // legend + two tables
    await h.dispose(tester);
  });

  testWidgets('tapping a table opens an order; tapping items fills the bill', (
    tester,
  ) async {
    final h = await Harness.create(tester);
    await h.pump(tester, const TablesScreen());

    await tester.tap(find.text('T1'));
    await h.settle(tester);
    expect(find.textContaining('Table T1'), findsOneWidget);
    expect(find.text('Tap an item to add it'), findsOneWidget);

    await tester.tap(menuItem('Biryani'));
    await h.settle(tester);
    await tester.tap(menuItem('Biryani'));
    await h.settle(tester);
    await tester.tap(menuItem('Tea'));
    await h.settle(tester);

    expect(find.byKey(const Key('grand-total')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('grand-total'))).data,
      '₹375.00',
    );
    expect(find.text('× 2'), findsNothing); // drafts show a stepper instead
    expect(find.byKey(const Key('send-kot')), findsOneWidget);
    await h.dispose(tester);
  });

  testWidgets('looking at a table and leaving creates no order', (
    tester,
  ) async {
    final h = await Harness.create(tester);
    await h.pump(tester, const TablesScreen());

    await tester.tap(find.text('T1'));
    await h.settle(tester);
    expect(find.textContaining('New order'), findsOneWidget);
    await tester.pageBack();
    await h.settle(tester);

    // Still free, and no order number was used up.
    expect(find.text('Free'), findsNWidgets(3));
    expect(await h.api.activeOrders(), isEmpty);

    // The order only exists once the KOT is sent.
    await tester.tap(find.text('T1'));
    await h.settle(tester);
    await tester.tap(menuItem('Tea'));
    await h.settle(tester);
    expect(find.textContaining('New order'), findsOneWidget);
    expect(await h.api.activeOrders(), isEmpty);
    await tester.tap(find.byKey(const Key('send-kot')));
    await h.settle(tester);
    expect(find.textContaining('Order 1'), findsOneWidget);
    expect(await h.api.activeOrders(), hasLength(1));
    await h.dispose(tester);
  });

  testWidgets('adding then removing the only item leaves the table free', (
    tester,
  ) async {
    final h = await Harness.create(tester);
    await h.pump(tester, const TablesScreen());
    await tester.tap(find.text('T1'));
    await h.settle(tester);
    await tester.tap(menuItem('Tea'));
    await h.settle(tester);

    await tester.tap(find.byIcon(Icons.remove_circle_outline));
    await h.settle(tester);
    // nothing left unsent, so leaving does not ask anything
    await tester.pageBack();
    await h.settle(tester);
    expect(find.text('Discard changes?'), findsNothing);

    expect(find.text('Free'), findsNWidgets(3)); // legend + both tables
    final left = await h.api.activeOrders();
    expect(left.where((o) => o.liveItems.isEmpty), isEmpty);
    await h.dispose(tester);
  });

  testWidgets(
    'leaving with unsent items asks, and discarding leaves no order',
    (tester) async {
      final h = await Harness.create(tester);
      await h.pump(tester, const TablesScreen());
      await tester.tap(find.text('T1'));
      await h.settle(tester);
      await tester.tap(menuItem('Tea'));
      await h.settle(tester);

      await tester.pageBack();
      await h.settle(tester);
      expect(find.text('Discard changes?'), findsOneWidget);

      // Keep editing: stays on the order with the item still there.
      await tester.tap(find.text('Keep editing'));
      await h.settle(tester);
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.textContaining('New order'), findsOneWidget);

      // Discard: back on the tables, nothing was created.
      await tester.pageBack();
      await h.settle(tester);
      await tester.tap(find.text('Discard'));
      await h.settle(tester);
      expect(find.text('Tables'), findsWidgets);
      expect(find.text('Free'), findsNWidgets(3));
      expect(await h.api.activeOrders(), isEmpty);
      expect(await h.api.recentOrders(), isEmpty);
      await h.dispose(tester);
    },
  );

  testWidgets('an item switched off meanwhile greys out without reopening', (
    tester,
  ) async {
    final h = await Harness.create(tester, pin: '3333');
    await h.pump(tester, const TablesScreen());
    await tester.tap(find.text('T1'));
    await h.settle(tester);
    expect(find.text('Unavailable'), findsNothing);

    await tester.runAsync(() async {
      await h.fixture.hub.catalog.updateItem(h.fixture.teaId, available: false);
      h.fixture.hub.emit(const HubEvent('menu'));
    });
    await h.settle(tester);
    expect(find.text('Unavailable'), findsOneWidget);
    await h.dispose(tester);
  });

  testWidgets('quick customer: name, phone and place from the order', (
    tester,
  ) async {
    final h = await Harness.create(tester);
    await h.pump(tester, const TablesScreen());
    await tester.tap(find.text('T1'));
    await h.settle(tester);
    await tester.tap(menuItem('Tea'));
    await h.settle(tester);

    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await h.settle(tester);
    await tester.tap(find.text('Customer'));
    await h.settle(tester);
    await tester.tap(find.byKey(const Key('customer-add-new')));
    await h.settle(tester);
    await tester.enterText(find.byKey(const Key('new-customer-name')), 'Anu');
    await tester.enterText(
      find.byKey(const Key('new-customer-phone')),
      '98470 12345',
    );
    await tester.enterText(
      find.byKey(const Key('new-customer-place')),
      'Kasaragod',
    );
    await tester.tap(find.byKey(const Key('new-customer-save')));
    await h.settle(tester);

    expect(find.text('Anu'), findsWidgets); // shown on the order
    final found = await h.api.searchCustomers('kasar');
    expect(found.single.name, 'Anu');
    expect(found.single.phone, '9847012345');
    expect(found.single.place, 'Kasaragod');
    await h.dispose(tester);
  });

  testWidgets('send KOT, bill and pay frees the table', (tester) async {
    final h = await Harness.create(tester);
    await h.pump(tester, const TablesScreen());
    await tester.tap(find.text('T1'));
    await h.settle(tester);
    await tester.tap(menuItem('Biryani'));
    await h.settle(tester);

    await tester.tap(find.byKey(const Key('send-kot')));
    await h.settle(tester);
    expect(find.text('In kitchen'), findsOneWidget);
    expect(find.byKey(const Key('send-kot')), findsNothing);

    await tester.tap(find.byKey(const Key('bill')));
    await h.settle(tester);
    expect(find.textContaining('Bill INV/'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pay')));
    await h.settle(tester);
    expect(find.text('Take payment'), findsWidgets);
    await tester.enterText(find.byKey(const Key('cash-received')), '200');
    await tester.pump();
    expect(find.byKey(const Key('change')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('change'))).data,
      'Change to return: ₹20.00',
    );
    await tester.tap(find.text('Confirm payment'));
    await h.settle(tester);

    // back on the tables screen, table is free again
    expect(find.text('Tables'), findsOneWidget);
    expect(find.text('Free'), findsNWidgets(3)); // legend + two tables
    await h.dispose(tester);
  });

  testWidgets('discount button lowers the total; pay can skip the print', (
    tester,
  ) async {
    final h = await Harness.create(tester);
    await h.pump(tester, const TablesScreen());
    await tester.tap(find.text('T1'));
    await h.settle(tester);
    await tester.tap(menuItem('Biryani'));
    await h.settle(tester);
    await tester.tap(find.byKey(const Key('send-kot')));
    await h.settle(tester);

    final before = tester.widget<Text>(find.byKey(const Key('grand-total')));
    await tester.tap(find.byKey(const Key('discount')));
    await h.settle(tester);
    await tester.enterText(find.byKey(const Key('discount-value')), '10');
    await tester.tap(find.text('Apply'));
    await h.settle(tester);
    final after = tester.widget<Text>(find.byKey(const Key('grand-total')));
    expect(after.data, isNot(before.data));
    expect(find.text('Change discount'), findsOneWidget);

    // Open order: the pay dialog offers to print; untick it and pay.
    await tester.tap(find.byKey(const Key('pay')));
    await h.settle(tester);
    expect(find.byKey(const Key('print-bill')), findsOneWidget);
    await tester.tap(find.byKey(const Key('print-bill')));
    await tester.pump();
    await tester.tap(find.text('Confirm payment'));
    await h.settle(tester);
    expect(find.text('Tables'), findsOneWidget);
    await h.dispose(tester);
  });

  testWidgets('a second, separate order can be started on an occupied table', (
    tester,
  ) async {
    final h = await Harness.create(tester);
    await h.pump(tester, const TablesScreen());
    await tester.tap(find.text('T1'));
    await h.settle(tester);
    await tester.tap(menuItem('Tea'));
    await h.settle(tester);
    await tester.tap(find.byKey(const Key('send-kot')));
    await h.settle(tester);
    await tester.pageBack();
    await h.settle(tester);

    // Press and hold the busy table: choose the order or start another.
    await tester.longPress(find.text('T1'));
    await h.settle(tester);
    expect(find.text('More than one order is open here'), findsOneWidget);
    await tester.tap(find.text('New order on this table'));
    await h.settle(tester);
    expect(find.textContaining('New order'), findsOneWidget);
    await tester.tap(menuItem('Biryani'));
    await h.settle(tester);
    await tester.tap(find.byKey(const Key('send-kot')));
    await h.settle(tester);
    expect(await h.api.activeOrders(), hasLength(2));

    // The same is available from inside an order.
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await h.settle(tester);
    expect(find.text('New separate order on this table'), findsOneWidget);
    await h.dispose(tester);
  });

  testWidgets('a waiter sees no billing buttons', (tester) async {
    final h = await Harness.create(tester, pin: '3333');
    await h.pump(tester, const TablesScreen());
    await tester.tap(find.text('T1'));
    await h.settle(tester);
    await tester.tap(menuItem('Tea'));
    await h.settle(tester);
    await tester.tap(find.byKey(const Key('send-kot')));
    await h.settle(tester);
    expect(find.byKey(const Key('bill')), findsNothing);
    expect(find.byKey(const Key('pay')), findsNothing);

    // ...but can print a provisional waiter bill without billing the order.
    await tester.tap(find.byKey(const Key('waiter-bill')));
    await h.settle(tester);
    expect(find.textContaining('Waiter bill sent'), findsOneWidget);
    final orders = await h.api.activeOrders();
    expect(orders.single.status, 'open');
    expect(orders.single.invoiceNo, isNull);
    expect(orders.single.waiterBillPrinted, isTrue);
    await h.dispose(tester);
  });

  testWidgets('All shows every floor at once, one floor shows just its own', (
    tester,
  ) async {
    final h = await Harness.create(tester);
    await tester.runAsync(() async {
      final f2 = await h.fixture.hub.catalog.addFloor('Terrace');
      await h.fixture.hub.catalog.addTable(f2.id, 'R1');
    });
    await h.pump(tester, const TablesScreen());
    expect(find.text('T1'), findsOneWidget);
    expect(find.text('R1'), findsNothing); // first floor only

    await tester.tap(find.byKey(const Key('floor-all')));
    await tester.pump();
    expect(find.text('T1'), findsOneWidget);
    expect(find.text('R1'), findsOneWidget);
    expect(find.text('Hall'), findsWidgets); // floor headings
    expect(find.text('Terrace'), findsWidgets);

    await tester.tap(find.text('Terrace').first);
    await tester.pump();
    expect(find.text('R1'), findsOneWidget);
    expect(find.text('T1'), findsNothing);
    await h.dispose(tester);
  });

  testWidgets('theme button switches between light and dark', (tester) async {
    late WidgetRef captured;
    await tester.pumpWidget(
      ProviderScope(
        child: Consumer(
          builder: (context, ref, _) {
            captured = ref;
            return MaterialApp(
              themeMode: ref.watch(themeModeProvider),
              theme: buildTheme(),
              darkTheme: buildTheme(brightness: Brightness.dark),
              home: const Scaffold(body: Center(child: ThemeButton())),
            );
          },
        ),
      ),
    );
    expect(captured.read(themeModeProvider), ThemeMode.system);
    await tester.tap(find.byKey(const Key('theme-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(captured.read(themeModeProvider), ThemeMode.dark);
    expect(
      Theme.of(tester.element(find.byType(ThemeButton))).brightness,
      Brightness.dark,
    );
  });

  testWidgets('search narrows the menu', (tester) async {
    final h = await Harness.create(tester);
    await h.pump(tester, const TablesScreen());
    await tester.tap(find.text('T2'));
    await h.settle(tester);
    expect(menuItem('Biryani'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('menu-search')), 'tea');
    await tester.pump();
    expect(menuItem('Biryani'), findsNothing);
    expect(menuItem('Tea'), findsOneWidget);
    await h.dispose(tester);
  });

  testWidgets('phone layout shows a bottom bar that opens the bill', (
    tester,
  ) async {
    final h = await Harness.create(tester);
    await h.pump(tester, const TablesScreen(), size: const Size(400, 800));
    await tester.tap(find.text('T1'));
    await h.settle(tester);
    await tester.tap(menuItem('Tea'));
    await h.settle(tester);
    expect(find.text('View order · not sent'), findsOneWidget);
    await tester.tap(find.text('View order · not sent'));
    await h.settle(tester);
    expect(find.byKey(const Key('send-kot')), findsOneWidget);
    expect(find.text('₹15.00'), findsWidgets);
    await h.dispose(tester);
  });

  testWidgets('on a phone, a waiter sees Print bill after sending the KOT', (
    tester,
  ) async {
    final h = await Harness.create(tester, pin: '3333');
    await h.pump(tester, const TablesScreen(), size: const Size(400, 800));
    await tester.tap(find.text('T1'));
    await h.settle(tester);
    await tester.tap(menuItem('Tea'));
    await h.settle(tester);
    await tester.tap(find.text('View order · not sent'));
    await h.settle(tester);
    await tester.tap(find.byKey(const Key('send-kot')));
    await h.settle(tester);
    await tester.pump(const Duration(seconds: 1)); // page transition
    // Back on the phone's order screen, open the bill again.
    await tester.tap(find.textContaining('View order'));
    await h.settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('waiter-bill')), findsOneWidget);
    await h.dispose(tester);
  });

  testWidgets('PIN pad shows an error then clears', (tester) async {
    String? last;
    await tester.pumpWidget(
      MaterialApp(
        home: PinLoginScreen(
          title: 'Sign in',
          onSubmit: (pin) async {
            last = pin;
            return pin == '1234' ? null : 'Wrong PIN';
          },
        ),
      ),
    );
    for (final d in ['9', '9', '9', '9']) {
      await tester.tap(find.text(d));
    }
    await tester.pump();
    await tester.tap(find.text('OK'));
    await tester.pump();
    await tester.pump();
    expect(last, '9999');
    expect(find.text('Wrong PIN'), findsOneWidget);
  });

  test('money helpers', () {
    expect(rupees(123450), '₹1,234.50');
    expect(rupeesShort(18000), '₹180');
    expect(rupeesShort(18050), '₹180.50');
    expect(parseRupees('180.5'), 18050);
    expect(parseRupees('abc'), 0);
    expect(clockTime(DateTime.utc(2027, 1, 10, 6, 30)), '12:00 pm');
    expect(clockTime(DateTime.utc(2027, 1, 10, 18, 35)), '12:05 am');
  });
}
