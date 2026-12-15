import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

import 'tables.dart';

part 'database.g.dart';

/// Source of the current time, replaceable in tests.
typedef Clock = DateTime Function();

DateTime systemClock() => DateTime.now().toUtc();

@DriftDatabase(
  tables: [
    Staff,
    Devices,
    PriceCategories,
    Floors,
    DiningTables,
    Categories,
    Printers,
    MenuItems,
    ItemPrices,
    Customers,
    Orders,
    OrderItems,
    Kots,
    Payments,
    PrintJobs,
    Settings,
    Counters,
    AuditLog,
    SyncOutbox,
    ProcessedCommands,
  ],
)
class HubDatabase extends _$HubDatabase {
  HubDatabase(super.executor, {Clock? clock}) : clock = clock ?? systemClock;

  /// In-memory database for tests.
  HubDatabase.memory({Clock? clock})
    : this(NativeDatabase.memory(), clock: clock);

  /// Database stored in a file, with write-ahead logging for crash safety.
  HubDatabase.file(File file, {Clock? clock})
    : this(
        NativeDatabase(
          file,
          setup: (db) {
            db.execute('PRAGMA journal_mode = WAL;');
            db.execute('PRAGMA synchronous = NORMAL;');
          },
        ),
        clock: clock,
      );

  final Clock clock;

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await customStatement(
        'CREATE INDEX idx_orders_status ON orders (status)',
      );
      await customStatement(
        'CREATE INDEX idx_orders_table ON orders (table_id)',
      );
      await customStatement(
        'CREATE INDEX idx_orders_date ON orders (business_date)',
      );
      await customStatement(
        'CREATE INDEX idx_order_items_order ON order_items (order_id)',
      );
      await customStatement(
        'CREATE INDEX idx_outbox_pending ON sync_outbox (uploaded_at)',
      );
    },
    onUpgrade: (m, from, to) async {
      // Version 2: customers get a "place".
      if (from < 2) await m.addColumn(customers, customers.place);
      // Version 3: phones belong to a staff member.
      if (from < 3) await m.addColumn(devices, devices.staffId);
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  /// Records a change for upload. Call inside the transaction that made it.
  Future<void> track(
    String table,
    String rowId,
    String op,
    Map<String, Object?> payload,
  ) {
    return into(syncOutbox).insert(
      SyncOutboxCompanion.insert(
        entity: table,
        rowId: rowId,
        op: op,
        payload: jsonEncode(payload),
        createdAt: clock(),
      ),
    );
  }

  /// Writes an audit entry. Call inside the transaction that made the change.
  Future<void> audit(
    String action, {
    String? actor,
    String? entity,
    String? entityId,
    String? detail,
  }) {
    return into(auditLog).insert(
      AuditLogCompanion.insert(
        at: clock(),
        action: action,
        actor: Value(actor),
        entity: Value(entity),
        entityId: Value(entityId),
        detail: Value(detail),
      ),
    );
  }

  /// Next value of a gap-free counter. Must run inside a transaction so a
  /// crash never leaves a hole.
  Future<int> nextCounter(String scope) async {
    final row = await (select(
      counters,
    )..where((c) => c.scope.equals(scope))).getSingleOrNull();
    final next = (row?.last ?? 0) + 1;
    await into(counters).insertOnConflictUpdate(
      CountersCompanion.insert(scope: scope, last: Value(next)),
    );
    return next;
  }
}
