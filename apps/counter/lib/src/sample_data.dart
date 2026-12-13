import 'package:dishboard_hub/dishboard_hub.dart';

/// A small Kerala restaurant menu with two floors, so a new owner can try
/// everything straight away.
Future<void> loadSampleRestaurant(Hub hub) async {
  final c = hub.catalog;
  final ac = await c.addPriceCategory('AC');
  final acFloor = await c.addFloor(
    'AC Hall',
    priceCategoryId: ac.id,
    sortOrder: 0,
  );
  final family = await c.addFloor('Family Hall', sortOrder: 1);
  for (var i = 1; i <= 6; i++) {
    await c.addTable(acFloor.id, 'A$i', seats: 4, sortOrder: i);
  }
  for (var i = 1; i <= 8; i++) {
    await c.addTable(family.id, 'F$i', seats: i <= 4 ? 4 : 6, sortOrder: i);
  }

  final kitchen = await c.addPrinter(
    name: 'Kitchen printer',
    host: '192.168.1.51',
    purpose: 'kitchen',
  );
  await c.addPrinter(
    name: 'Bill printer',
    host: '192.168.1.50',
    purpose: 'bill',
  );

  Future<void> add(
    String category,
    int sort,
    List<(String, String?, int, bool)> items,
  ) async {
    final cat = await c.addCategory(category, sortOrder: sort);
    var n = 0;
    for (final i in items) {
      final item = await c.addItem(
        categoryId: cat.id,
        name: i.$1,
        localName: i.$2,
        pricePaise: i.$3 * 100,
        isVeg: i.$4,
        kitchenPrinterId: kitchen.id,
        sortOrder: n++,
      );
      if (category == 'Biryani' || category == 'Meals') {
        await c.setItemPrice(item.id, ac.id, (i.$3 + 20) * 100);
      }
    }
  }

  await add('Biryani', 0, [
    ('Chicken Biryani', 'ചിക്കൻ ബിരിയാണി', 180, false),
    ('Mutton Biryani', 'മട്ടൻ ബിരിയാണി', 260, false),
    ('Veg Biryani', 'വെജ് ബിരിയാണി', 140, true),
    ('Egg Biryani', 'മുട്ട ബിരിയാണി', 150, false),
  ]);
  await add('Meals', 1, [
    ('Kerala Meals', 'ഊണ്', 120, true),
    ('Fish Curry Meals', 'മീൻ ഊണ്', 160, false),
  ]);
  await add('Starters', 2, [
    ('Chicken 65', null, 160, false),
    ('Gobi Manchurian', null, 130, true),
    ('Fish Fry', 'മീൻ വറുത്തത്', 180, false),
  ]);
  await add('Breads', 3, [
    ('Porotta', 'പൊറോട്ട', 15, true),
    ('Chapati', 'ചപ്പാത്തി', 12, true),
    ('Beef Fry', 'ബീഫ് ഫ്രൈ', 150, false),
  ]);
  await add('Drinks', 4, [
    ('Tea', 'ചായ', 15, true),
    ('Coffee', 'കാപ്പി', 20, true),
    ('Sulaimani', 'സുലൈമാനി', 15, true),
    ('Fresh Lime Juice', 'നാരങ്ങാവെള്ളം', 30, true),
    ('Watermelon Juice', null, 50, true),
  ]);
}
