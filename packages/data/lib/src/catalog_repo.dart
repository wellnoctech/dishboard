import 'package:drift/drift.dart';

import 'database.dart';
import 'ids.dart';

/// Menu, price categories, floors, tables and printers: everything the owner
/// sets up in the Back Office.
class CatalogRepo {
  CatalogRepo(this._db);
  final HubDatabase _db;

  DateTime get _now => _db.clock();

  // ---- categories ----------------------------------------------------

  Future<Category> addCategory(String name, {int sortOrder = 0}) {
    return _db.transaction(() async {
      final id = newId();
      await _db
          .into(_db.categories)
          .insert(
            CategoriesCompanion.insert(
              id: id,
              name: name.trim(),
              sortOrder: Value(sortOrder),
              createdAt: _now,
              updatedAt: _now,
            ),
          );
      final row = await getCategory(id);
      await _db.track('categories', id, 'upsert', row!.toJson());
      return row;
    });
  }

  Future<Category?> getCategory(String id) => (_db.select(
    _db.categories,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();

  Future<void> updateCategory(
    String id, {
    String? name,
    int? sortOrder,
    bool? active,
  }) {
    return _db.transaction(() async {
      await (_db.update(_db.categories)..where((t) => t.id.equals(id))).write(
        CategoriesCompanion(
          name: Value.absentIfNull(name?.trim()),
          sortOrder: Value.absentIfNull(sortOrder),
          active: Value.absentIfNull(active),
          updatedAt: Value(_now),
        ),
      );
      final row = await (_db.select(
        _db.categories,
      )..where((t) => t.id.equals(id))).getSingle();
      await _db.track('categories', id, 'upsert', row.toJson());
    });
  }

  Future<void> deleteCategory(String id) => _softDelete('categories', id);

  Future<List<Category>> categories({bool includeInactive = false}) {
    final q = _db.select(_db.categories)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy([
        (t) => OrderingTerm.asc(t.sortOrder),
        (t) => OrderingTerm.asc(t.name),
      ]);
    if (!includeInactive) q.where((t) => t.active.equals(true));
    return q.get();
  }

  // ---- menu items ----------------------------------------------------

  Future<MenuItem> addItem({
    required String categoryId,
    required String name,
    required int pricePaise,
    String? localName,
    String? code,
    int taxRateBp = 0,
    bool isVeg = false,
    String? kitchenPrinterId,
    int sortOrder = 0,
  }) {
    if (pricePaise < 0) throw ArgumentError('price cannot be negative');
    return _db.transaction(() async {
      final id = newId();
      await _db
          .into(_db.menuItems)
          .insert(
            MenuItemsCompanion.insert(
              id: id,
              categoryId: categoryId,
              name: name.trim(),
              pricePaise: pricePaise,
              localName: Value(localName),
              code: Value(code),
              taxRateBp: Value(taxRateBp),
              isVeg: Value(isVeg),
              kitchenPrinterId: Value(kitchenPrinterId),
              sortOrder: Value(sortOrder),
              createdAt: _now,
              updatedAt: _now,
            ),
          );
      final row = await getItem(id);
      await _db.track('menu_items', id, 'upsert', row!.toJson());
      return row;
    });
  }

  Future<MenuItem?> getItem(String id) => (_db.select(
    _db.menuItems,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();

  Future<void> updateItem(
    String id, {
    String? name,
    String? localName,
    String? categoryId,
    int? pricePaise,
    int? taxRateBp,
    bool? isVeg,
    bool? available,
    bool? active,
    String? kitchenPrinterId,
    String? code,
    int? sortOrder,
  }) {
    if (pricePaise != null && pricePaise < 0) {
      throw ArgumentError('price cannot be negative');
    }
    return _db.transaction(() async {
      await (_db.update(_db.menuItems)..where((t) => t.id.equals(id))).write(
        MenuItemsCompanion(
          name: Value.absentIfNull(name?.trim()),
          localName: Value.absentIfNull(localName),
          categoryId: Value.absentIfNull(categoryId),
          pricePaise: Value.absentIfNull(pricePaise),
          taxRateBp: Value.absentIfNull(taxRateBp),
          isVeg: Value.absentIfNull(isVeg),
          available: Value.absentIfNull(available),
          active: Value.absentIfNull(active),
          kitchenPrinterId: Value.absentIfNull(kitchenPrinterId),
          code: Value.absentIfNull(code),
          sortOrder: Value.absentIfNull(sortOrder),
          updatedAt: Value(_now),
        ),
      );
      final row = await (_db.select(
        _db.menuItems,
      )..where((t) => t.id.equals(id))).getSingle();
      await _db.track('menu_items', id, 'upsert', row.toJson());
    });
  }

  Future<void> deleteItem(String id) => _softDelete('menu_items', id);

  /// Items for the sell screen; hides inactive items unless asked.
  Future<List<MenuItem>> items({
    String? categoryId,
    String? search,
    bool includeInactive = false,
  }) {
    final q = _db.select(_db.menuItems)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy([
        (t) => OrderingTerm.asc(t.sortOrder),
        (t) => OrderingTerm.asc(t.name),
      ]);
    if (!includeInactive) q.where((t) => t.active.equals(true));
    if (categoryId != null) q.where((t) => t.categoryId.equals(categoryId));
    final s = search?.trim();
    if (s != null && s.isNotEmpty) {
      q.where(
        (t) =>
            t.name.like('%$s%') | t.localName.like('%$s%') | t.code.like('$s%'),
      );
    }
    return q.get();
  }

  // ---- price categories ---------------------------------------------

  Future<PriceCategory> addPriceCategory(String name) {
    return _db.transaction(() async {
      final id = newId();
      await _db
          .into(_db.priceCategories)
          .insert(
            PriceCategoriesCompanion.insert(
              id: id,
              name: name.trim(),
              createdAt: _now,
              updatedAt: _now,
            ),
          );
      final row = await (_db.select(
        _db.priceCategories,
      )..where((t) => t.id.equals(id))).getSingle();
      await _db.track('price_categories', id, 'upsert', row.toJson());
      return row;
    });
  }

  Future<List<PriceCategory>> priceCategories() => (_db.select(
    _db.priceCategories,
  )..where((t) => t.deletedAt.isNull())).get();

  /// Sets the price of an item under a price category (for example AC).
  Future<void> setItemPrice(
    String itemId,
    String priceCategoryId,
    int pricePaise,
  ) {
    return _db.transaction(() async {
      final existing =
          await (_db.select(_db.itemPrices)..where(
                (t) =>
                    t.menuItemId.equals(itemId) &
                    t.priceCategoryId.equals(priceCategoryId) &
                    t.deletedAt.isNull(),
              ))
              .getSingleOrNull();
      final id = existing?.id ?? newId();
      if (existing == null) {
        await _db
            .into(_db.itemPrices)
            .insert(
              ItemPricesCompanion.insert(
                id: id,
                menuItemId: itemId,
                priceCategoryId: priceCategoryId,
                pricePaise: pricePaise,
                createdAt: _now,
                updatedAt: _now,
              ),
            );
      } else {
        await (_db.update(_db.itemPrices)..where((t) => t.id.equals(id))).write(
          ItemPricesCompanion(
            pricePaise: Value(pricePaise),
            updatedAt: Value(_now),
          ),
        );
      }
      final row = await (_db.select(
        _db.itemPrices,
      )..where((t) => t.id.equals(id))).getSingle();
      await _db.track('item_prices', id, 'upsert', row.toJson());
    });
  }

  /// The price to charge: the category override if there is one, otherwise
  /// the item's base price.
  Future<int> effectivePrice(MenuItem item, String? priceCategoryId) async {
    if (priceCategoryId == null) return item.pricePaise;
    final row =
        await (_db.select(_db.itemPrices)..where(
              (t) =>
                  t.menuItemId.equals(item.id) &
                  t.priceCategoryId.equals(priceCategoryId) &
                  t.deletedAt.isNull(),
            ))
            .getSingleOrNull();
    return row?.pricePaise ?? item.pricePaise;
  }

  // ---- floors and tables --------------------------------------------

  Future<Floor> addFloor(
    String name, {
    String? priceCategoryId,
    int sortOrder = 0,
  }) {
    return _db.transaction(() async {
      final id = newId();
      await _db
          .into(_db.floors)
          .insert(
            FloorsCompanion.insert(
              id: id,
              name: name.trim(),
              priceCategoryId: Value(priceCategoryId),
              sortOrder: Value(sortOrder),
              createdAt: _now,
              updatedAt: _now,
            ),
          );
      final row = await (_db.select(
        _db.floors,
      )..where((t) => t.id.equals(id))).getSingle();
      await _db.track('floors', id, 'upsert', row.toJson());
      return row;
    });
  }

  Future<void> updateFloor(
    String id, {
    String? name,
    String? priceCategoryId,
    int? sortOrder,
  }) {
    return _db.transaction(() async {
      await (_db.update(_db.floors)..where((t) => t.id.equals(id))).write(
        FloorsCompanion(
          name: Value.absentIfNull(name?.trim()),
          priceCategoryId: Value.absentIfNull(priceCategoryId),
          sortOrder: Value.absentIfNull(sortOrder),
          updatedAt: Value(_now),
        ),
      );
      final row = await (_db.select(
        _db.floors,
      )..where((t) => t.id.equals(id))).getSingle();
      await _db.track('floors', id, 'upsert', row.toJson());
    });
  }

  Future<List<Floor>> floors() =>
      (_db.select(_db.floors)
            ..where((t) => t.deletedAt.isNull())
            ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
          .get();

  Future<DiningTable> addTable(
    String floorId,
    String name, {
    int seats = 4,
    int sortOrder = 0,
  }) {
    return _db.transaction(() async {
      final dup =
          await (_db.select(_db.diningTables)..where(
                (t) =>
                    t.floorId.equals(floorId) &
                    t.name.equals(name.trim()) &
                    t.deletedAt.isNull(),
              ))
              .getSingleOrNull();
      if (dup != null) throw StateError('Table "$name" already exists here');
      final id = newId();
      await _db
          .into(_db.diningTables)
          .insert(
            DiningTablesCompanion.insert(
              id: id,
              floorId: floorId,
              name: name.trim(),
              seats: Value(seats),
              sortOrder: Value(sortOrder),
              createdAt: _now,
              updatedAt: _now,
            ),
          );
      final row = await getTable(id);
      await _db.track('dining_tables', id, 'upsert', row!.toJson());
      return row;
    });
  }

  Future<DiningTable?> getTable(String id) => (_db.select(
    _db.diningTables,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();

  Future<void> updateTable(
    String id, {
    String? name,
    int? seats,
    bool? active,
    String? floorId,
  }) {
    return _db.transaction(() async {
      await (_db.update(_db.diningTables)..where((t) => t.id.equals(id))).write(
        DiningTablesCompanion(
          name: Value.absentIfNull(name?.trim()),
          seats: Value.absentIfNull(seats),
          active: Value.absentIfNull(active),
          floorId: Value.absentIfNull(floorId),
          updatedAt: Value(_now),
        ),
      );
      final row = await (_db.select(
        _db.diningTables,
      )..where((t) => t.id.equals(id))).getSingle();
      await _db.track('dining_tables', id, 'upsert', row.toJson());
    });
  }

  Future<void> deleteTable(String id) => _softDelete('dining_tables', id);

  Future<List<DiningTable>> tables({String? floorId}) {
    final q = _db.select(_db.diningTables)
      ..where((t) => t.deletedAt.isNull() & t.active.equals(true))
      ..orderBy([
        (t) => OrderingTerm.asc(t.sortOrder),
        (t) => OrderingTerm.asc(t.name),
      ]);
    if (floorId != null) q.where((t) => t.floorId.equals(floorId));
    return q.get();
  }

  /// The price category of the floor a table is on, if any.
  Future<String?> priceCategoryOfTable(String tableId) async {
    final t = await getTable(tableId);
    if (t == null) return null;
    final f = await (_db.select(
      _db.floors,
    )..where((x) => x.id.equals(t.floorId))).getSingleOrNull();
    return f?.priceCategoryId;
  }

  // ---- printers ------------------------------------------------------

  Future<Printer> addPrinter({
    required String name,
    required String host,
    required String purpose,
    int port = 9100,
    int paperWidthMm = 80,
  }) {
    if (purpose != 'kitchen' && purpose != 'bill') {
      throw ArgumentError('purpose must be kitchen or bill');
    }
    return _db.transaction(() async {
      final id = newId();
      await _db
          .into(_db.printers)
          .insert(
            PrintersCompanion.insert(
              id: id,
              name: name.trim(),
              host: host.trim(),
              purpose: purpose,
              port: Value(port),
              paperWidthMm: Value(paperWidthMm),
              createdAt: _now,
              updatedAt: _now,
            ),
          );
      final row = await getPrinter(id);
      await _db.track('printers', id, 'upsert', row!.toJson());
      return row;
    });
  }

  Future<Printer?> getPrinter(String id) => (_db.select(
    _db.printers,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();

  Future<void> updatePrinter(
    String id, {
    String? name,
    String? host,
    int? port,
    int? paperWidthMm,
    bool? active,
  }) {
    return _db.transaction(() async {
      await (_db.update(_db.printers)..where((t) => t.id.equals(id))).write(
        PrintersCompanion(
          name: Value.absentIfNull(name?.trim()),
          host: Value.absentIfNull(host?.trim()),
          port: Value.absentIfNull(port),
          paperWidthMm: Value.absentIfNull(paperWidthMm),
          active: Value.absentIfNull(active),
          updatedAt: Value(_now),
        ),
      );
      final row = await (_db.select(
        _db.printers,
      )..where((t) => t.id.equals(id))).getSingle();
      await _db.track('printers', id, 'upsert', row.toJson());
    });
  }

  Future<List<Printer>> printers({String? purpose}) {
    final q = _db.select(_db.printers)..where((t) => t.deletedAt.isNull());
    if (purpose != null) q.where((t) => t.purpose.equals(purpose));
    return q.get();
  }

  // ---- shared --------------------------------------------------------

  Future<void> _softDelete(String entity, String id) {
    return _db.transaction(() async {
      final now = _now;
      await _db.customStatement(
        'UPDATE $entity SET deleted_at = ?, updated_at = ? WHERE id = ?',
        [now.toIso8601String(), now.toIso8601String(), id],
      );
      await _db.track(entity, id, 'delete', {
        'id': id,
        'deletedAt': now.toIso8601String(),
      });
    });
  }
}
