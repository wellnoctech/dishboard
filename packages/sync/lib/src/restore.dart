import 'package:dishboard_data/dishboard_data.dart';
import 'package:drift/drift.dart';

import 'supabase_sink.dart';

/// What a restore brought back.
class RestoreResult {
  const RestoreResult({required this.records, required this.staffNeedingPin});

  final int records;

  /// Staff whose PIN was not in the cloud copy (it was made by an older
  /// version). They are restored switched off and need a new PIN.
  final List<StaffData> staffNeedingPin;
}

/// Rebuilds a business on a new computer from its cloud copy.
///
/// Everything happens in one transaction: either all of it is restored or
/// nothing is, so a dropped connection never leaves a half-made restaurant.
/// [db] should be empty. Order, invoice and KOT counters are rebuilt from the
/// restored orders so numbering continues without a gap or a repeat.
Future<RestoreResult> restoreFromRecords(
  HubDatabase db,
  Iterable<CloudRecord> records,
) {
  // Parents before children, so foreign keys are satisfied.
  const order = [
    'settings',
    'staff',
    'price_categories',
    'floors',
    'dining_tables',
    'categories',
    'printers',
    'menu_items',
    'item_prices',
    'customers',
    'orders',
    'kots',
    'order_items',
    'payments',
  ];
  final byEntity = <String, List<CloudRecord>>{};
  for (final r in records) {
    if (r.deleted) continue; // a deleted row has nothing to bring back
    (byEntity[r.entity] ??= []).add(r);
  }

  return db.transaction(() async {
    var count = 0;
    final needPin = <StaffData>[];
    for (final entity in order) {
      for (final r in byEntity[entity] ?? const <CloudRecord>[]) {
        switch (entity) {
          case 'settings':
            for (final e in r.data.entries) {
              await db
                  .into(db.settings)
                  .insertOnConflictUpdate(
                    SettingsCompanion.insert(key: e.key, value: '${e.value}'),
                  );
            }
          case 'staff':
            final json = Map<String, Object?>.from(r.data);
            final missing = json['pinHash'] == null || json['pinSalt'] == null;
            if (missing) {
              json['pinHash'] = '!';
              json['pinSalt'] = '';
              json['active'] = false;
            }
            final s = StaffData.fromJson(json);
            await db.into(db.staff).insertOnConflictUpdate(s);
            if (missing) needPin.add(s);
          case 'price_categories':
            await db
                .into(db.priceCategories)
                .insertOnConflictUpdate(PriceCategory.fromJson(r.data));
          case 'floors':
            await db
                .into(db.floors)
                .insertOnConflictUpdate(Floor.fromJson(r.data));
          case 'dining_tables':
            await db
                .into(db.diningTables)
                .insertOnConflictUpdate(DiningTable.fromJson(r.data));
          case 'categories':
            await db
                .into(db.categories)
                .insertOnConflictUpdate(Category.fromJson(r.data));
          case 'printers':
            await db
                .into(db.printers)
                .insertOnConflictUpdate(Printer.fromJson(r.data));
          case 'menu_items':
            await db
                .into(db.menuItems)
                .insertOnConflictUpdate(MenuItem.fromJson(r.data));
          case 'item_prices':
            await db
                .into(db.itemPrices)
                .insertOnConflictUpdate(ItemPrice.fromJson(r.data));
          case 'customers':
            await db
                .into(db.customers)
                .insertOnConflictUpdate(Customer.fromJson(r.data));
          case 'orders':
            await db
                .into(db.orders)
                .insertOnConflictUpdate(Order.fromJson(r.data));
          case 'kots':
            await db.into(db.kots).insertOnConflictUpdate(Kot.fromJson(r.data));
          case 'order_items':
            await db
                .into(db.orderItems)
                .insertOnConflictUpdate(OrderItem.fromJson(r.data));
          case 'payments':
            await db
                .into(db.payments)
                .insertOnConflictUpdate(Payment.fromJson(r.data));
        }
        count++;
      }
    }
    await _rebuildCounters(db);
    return RestoreResult(records: count, staffNeedingPin: needPin);
  });
}

/// Puts the gap-free counters back to the highest numbers already used.
Future<void> _rebuildCounters(HubDatabase db) async {
  final last = <String, int>{};
  void bump(String scope, int n) {
    if ((last[scope] ?? 0) < n) last[scope] = n;
  }

  for (final o in await db.select(db.orders).get()) {
    bump('order:${o.businessDate}', o.orderNo);
    final inv = o.invoiceNo; // e.g. MLD/26-27/000042
    if (inv != null) {
      final parts = inv.split('/');
      final n = int.tryParse(parts.last);
      if (parts.length >= 3 && n != null) {
        bump('invoice:${parts[parts.length - 2]}', n);
      }
    }
  }
  for (final k in await db.select(db.kots).get()) {
    bump('kot:${k.businessDate}', k.kotNo);
  }
  for (final e in last.entries) {
    await db
        .into(db.counters)
        .insertOnConflictUpdate(
          CountersCompanion.insert(scope: e.key, last: Value(e.value)),
        );
  }
}
