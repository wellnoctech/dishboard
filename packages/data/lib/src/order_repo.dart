import 'dart:convert';

import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:drift/drift.dart';

import 'catalog_repo.dart';
import 'database.dart';
import 'errors.dart';
import 'ids.dart';
import 'settings_repo.dart';

/// An order with its live items and totals.
final class OrderDetail {
  const OrderDetail(this.order, this.items, this.totals);
  final Order order;
  final List<OrderItem> items;
  final Totals totals;

  List<OrderItem> get activeItems =>
      items.where((i) => i.status != ItemStatus.cancelled.name).toList();
}

/// One payment line when settling a bill.
final class PaymentInput {
  const PaymentInput(this.method, this.amount, {this.reference});
  final PaymentMethod method;
  final Money amount;
  final String? reference;
}

/// A table with what is happening on it right now.
final class TableState {
  const TableState({
    required this.table,
    required this.orderIds,
    required this.billed,
    required this.runningTotal,
  });
  final DiningTable table;
  final List<String> orderIds;

  /// True when every open order on the table has been billed.
  final bool billed;
  final Money runningTotal;

  bool get isFree => orderIds.isEmpty;
  String get status => isFree ? 'free' : (billed ? 'billed' : 'occupied');
}

/// Everything about taking, sending, billing and paying orders.
class OrderRepo {
  OrderRepo(this._db, this._catalog, this._settings);
  final HubDatabase _db;
  final CatalogRepo _catalog;
  final SettingsRepo _settings;

  DateTime get _now => _db.clock();

  // ---- reading -------------------------------------------------------

  Future<Order?> getOrder(String id) => (_db.select(
    _db.orders,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();

  Future<Order> _require(String id) async {
    final o = await getOrder(id);
    if (o == null) throw RuleViolation('Order not found');
    return o;
  }

  Future<List<OrderItem>> itemsOf(String orderId) =>
      (_db.select(_db.orderItems)
            ..where((t) => t.orderId.equals(orderId) & t.deletedAt.isNull())
            ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
          .get();

  Future<OrderDetail> detail(String orderId) async {
    final order = await _require(orderId);
    final items = await itemsOf(orderId);
    return OrderDetail(order, items, await _totals(order, items));
  }

  Future<Totals> totals(String orderId) async => (await detail(orderId)).totals;

  Future<Totals> _totals(Order order, List<OrderItem> items) async {
    final s = await _settings.load();
    final live = items.where((i) => i.status != ItemStatus.cancelled.name);
    OrderDiscount discount = OrderDiscount.none;
    if (order.discountPercentBp != null) {
      discount = OrderDiscount.percent(order.discountPercentBp!);
    } else if (order.discountFlatPaise != null) {
      discount = OrderDiscount.flat(Money(order.discountFlatPaise!));
    }
    return computeTotals(
      lines: [
        for (final i in live)
          PricedLine(
            unitPrice: Money(i.unitPricePaise),
            quantity: i.quantity,
            taxRateBp: i.taxRateBp,
          ),
      ],
      discount: discount,
      charges: order.type == OrderType.dineIn.name ? s.charges : const [],
      taxMode: s.taxMode,
      roundToRupee: s.roundToRupee,
    );
  }

  /// Orders that are still being served or waiting for payment.
  Future<List<Order>> activeOrders({String? tableId}) {
    final q = _db.select(_db.orders)
      ..where(
        (t) =>
            t.deletedAt.isNull() &
            t.orderNo.isBiggerThanValue(0) & // 0 = still a draft, no KOT yet
            t.status.isIn(['open', 'billed']),
      )
      ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]);
    if (tableId != null) q.where((t) => t.tableId.equals(tableId));
    return q.get();
  }

  Future<List<Order>> orders({
    String? businessDate,
    String? status,
    String? customerId,
    int limit = 200,
  }) {
    final q = _db.select(_db.orders)
      ..where((t) => t.deletedAt.isNull() & t.orderNo.isBiggerThanValue(0))
      ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
      ..limit(limit);
    if (businessDate != null) {
      q.where((t) => t.businessDate.equals(businessDate));
    }
    if (status != null) {
      q.where((t) => t.status.equals(status));
    }
    if (customerId != null) {
      q.where((t) => t.customerId.equals(customerId));
    }
    return q.get();
  }

  /// Live state of every table, derived from its orders.
  /// Open orders nobody has acted on: no items left, no KOT ever sent, no
  /// payment. They are leftovers from someone opening a table and leaving.
  Future<Set<String>> emptyOrderIds({String? tableId}) async {
    final rows = await _db
        .customSelect(
          'SELECT o.id FROM orders o '
          "WHERE o.status = 'open' AND o.deleted_at IS NULL "
          '${tableId == null ? '' : 'AND o.table_id = ? '}'
          'AND NOT EXISTS (SELECT 1 FROM order_items i WHERE i.order_id = o.id '
          "AND i.status != 'cancelled' AND i.deleted_at IS NULL) "
          'AND NOT EXISTS (SELECT 1 FROM kots k WHERE k.order_id = o.id) '
          'AND NOT EXISTS (SELECT 1 FROM payments p WHERE p.order_id = o.id)',
          variables: [if (tableId != null) Variable<String>(tableId)],
        )
        .get();
    return {for (final r in rows) r.read<String>('id')};
  }

  /// Cancels empty leftover orders (one, one table's, or all) so the table
  /// is free again. Returns how many were discarded.
  Future<int> discardEmptyOrders({
    String? orderId,
    String? tableId,
    String? actor,
  }) async {
    var ids = await emptyOrderIds(tableId: tableId);
    if (orderId != null) ids = ids.intersection({orderId});
    for (final id in ids) {
      final o = await getOrder(id);
      if (o != null && o.orderNo == 0) {
        await _deleteDraft(id, actor: actor);
      } else {
        await voidOrder(id, 'Empty order discarded', actor: actor);
      }
    }
    return ids.length;
  }

  /// Removes an order that never reached the kitchen (no number, no KOT, no
  /// payment) as if it had never been started: no number is used up and no
  /// void is recorded.
  Future<void> _deleteDraft(String id, {String? actor}) async {
    for (final i in await itemsOf(id)) {
      await _db.delete(_db.orderItems).delete(i);
      await _db.track('order_items', i.id, 'delete', {'id': i.id});
    }
    final now = _now;
    await (_db.update(_db.orders)..where((t) => t.id.equals(id))).write(
      OrdersCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
    await _db.track('orders', id, 'delete', {
      'id': id,
      'deletedAt': now.toIso8601String(),
    });
  }

  /// Drafts left behind by a crash or a phone that lost power. They are
  /// invisible, so they are simply cleared out after a day.
  Future<void> _purgeStaleDrafts() async {
    final cutoff = _now.subtract(const Duration(days: 1));
    final stale =
        await (_db.select(_db.orders)..where(
              (t) =>
                  t.deletedAt.isNull() &
                  t.orderNo.equals(0) &
                  t.status.equals('open') &
                  t.updatedAt.isSmallerThanValue(cutoff),
            ))
            .get();
    for (final o in stale) {
      final hasKot = await (_db.select(
        _db.kots,
      )..where((k) => k.orderId.equals(o.id))).get();
      if (hasKot.isEmpty) await _deleteDraft(o.id);
    }
  }

  /// A new order only gets its number when it is first sent to the kitchen.
  Future<Order> _ensureNumber(Order order) async {
    if (order.orderNo != 0) return order;
    final no = await _db.nextCounter('order:${order.businessDate}');
    await (_db.update(_db.orders)..where((t) => t.id.equals(order.id))).write(
      OrdersCompanion(orderNo: Value(no), updatedAt: Value(_now)),
    );
    await _syncOrder(order.id);
    return (await getOrder(order.id))!;
  }

  Future<List<TableState>> tableStates() async {
    final tables = await _catalog.tables();
    final empty = await emptyOrderIds();
    final active = [
      for (final o in await activeOrders())
        if (!empty.contains(o.id)) o,
    ];
    final result = <TableState>[];
    for (final t in tables) {
      final here = active.where((o) => o.tableId == t.id).toList();
      var total = Money.zero;
      for (final o in here) {
        total += (await totals(o.id)).grandTotal;
      }
      result.add(
        TableState(
          table: t,
          orderIds: [for (final o in here) o.id],
          billed: here.isNotEmpty && here.every((o) => o.status == 'billed'),
          runningTotal: total,
        ),
      );
    }
    return result;
  }

  // ---- taking the order ---------------------------------------------

  Future<Order> openOrder({
    OrderType type = OrderType.dineIn,
    String? tableId,
    String? waiterId,
    String? customerId,
    int? guestCount,
    String? note,
  }) {
    if (type == OrderType.dineIn && tableId == null) {
      throw RuleViolation('Choose a table for a dine-in order');
    }
    return _db.transaction(() async {
      if (tableId != null && await _catalog.getTable(tableId) == null) {
        throw RuleViolation('Table not found');
      }
      final s = await _settings.load();
      final date = businessDateFor(
        _now,
        utcOffsetMinutes: s.utcOffsetMinutes,
        cutoverHour: s.cutoverHour,
      );
      await _purgeStaleDrafts();
      // The order number is given when the first KOT is sent, so an order
      // that is started and abandoned uses up no number.
      const no = 0;
      final id = newId();
      await _db
          .into(_db.orders)
          .insert(
            OrdersCompanion.insert(
              id: id,
              orderNo: no,
              businessDate: date,
              type: Value(type.name),
              tableId: Value(tableId),
              waiterId: Value(waiterId),
              customerId: Value(customerId),
              guestCount: Value(guestCount),
              note: Value(note),
              createdAt: _now,
              updatedAt: _now,
            ),
          );
      await _syncOrder(id);
      await _db.audit(
        'order.open',
        actor: waiterId,
        entity: 'orders',
        entityId: id,
      );
      return (await getOrder(id))!;
    });
  }

  Future<OrderItem> addItem(
    String orderId,
    String menuItemId, {
    int quantity = 1,
    String? note,
  }) {
    if (quantity < 1) throw RuleViolation('Quantity must be at least 1');
    return _db.transaction(() async {
      final order = await _requireEditable(orderId);
      final item = await _catalog.getItem(menuItemId);
      if (item == null || !item.active) throw RuleViolation('Item not found');
      if (!item.available) {
        throw RuleViolation('${item.name} is not available right now');
      }
      final priceCategory = order.tableId == null
          ? null
          : await _catalog.priceCategoryOfTable(order.tableId!);
      final price = await _catalog.effectivePrice(item, priceCategory);
      final cleanNote = (note?.trim().isEmpty ?? true) ? null : note!.trim();

      final sameDraft =
          await (_db.select(_db.orderItems)..where(
                (t) =>
                    t.orderId.equals(orderId) &
                    t.menuItemId.equals(menuItemId) &
                    t.status.equals('draft') &
                    t.unitPricePaise.equals(price) &
                    t.deletedAt.isNull(),
              ))
              .get();
      final match = sameDraft.where((r) => r.note == cleanNote).firstOrNull;
      if (match != null) {
        await (_db.update(
          _db.orderItems,
        )..where((t) => t.id.equals(match.id))).write(
          OrderItemsCompanion(
            quantity: Value(match.quantity + quantity),
            updatedAt: Value(_now),
          ),
        );
        await _syncItem(match.id);
        await _touch(orderId);
        return (await _item(match.id))!;
      }

      final id = newId();
      await _db
          .into(_db.orderItems)
          .insert(
            OrderItemsCompanion.insert(
              id: id,
              orderId: orderId,
              menuItemId: Value(menuItemId),
              name: item.name,
              unitPricePaise: price,
              quantity: quantity,
              taxRateBp: Value(_taxRateFor(item.taxRateBp)),
              note: Value(cleanNote),
              kitchenPrinterId: Value(item.kitchenPrinterId),
              createdAt: _now,
              updatedAt: _now,
            ),
          );
      await _syncItem(id);
      await _touch(orderId);
      return (await _item(id))!;
    });
  }

  int _taxRateFor(int itemRate) => itemRate;

  Future<OrderItem?> _item(String id) => (_db.select(
    _db.orderItems,
  )..where((t) => t.id.equals(id))).getSingleOrNull();

  /// Changes the quantity of an item that has not been sent yet. Zero
  /// removes it.
  Future<void> setQuantity(String itemId, int quantity) {
    if (quantity < 0) throw RuleViolation('Quantity cannot be negative');
    return _db.transaction(() async {
      final item = await _item(itemId);
      if (item == null) throw RuleViolation('Item not found');
      await _requireEditable(item.orderId);
      if (item.status != ItemStatus.draft.name) {
        throw RuleViolation(
          'This item was already sent to the kitchen. Cancel it instead.',
        );
      }
      if (quantity == 0) {
        await _db.delete(_db.orderItems).delete(item);
        await _db.track('order_items', itemId, 'delete', {'id': itemId});
      } else {
        await (_db.update(
          _db.orderItems,
        )..where((t) => t.id.equals(itemId))).write(
          OrderItemsCompanion(
            quantity: Value(quantity),
            updatedAt: Value(_now),
          ),
        );
        await _syncItem(itemId);
      }
      await _touch(item.orderId);
    });
  }

  Future<void> setItemNote(String itemId, String? note) {
    return _db.transaction(() async {
      final item = await _item(itemId);
      if (item == null) throw RuleViolation('Item not found');
      await _requireEditable(item.orderId);
      if (item.status != ItemStatus.draft.name) {
        throw RuleViolation('This item was already sent to the kitchen');
      }
      final n = (note?.trim().isEmpty ?? true) ? null : note!.trim();
      await (_db.update(_db.orderItems)..where((t) => t.id.equals(itemId)))
          .write(OrderItemsCompanion(note: Value(n), updatedAt: Value(_now)));
      await _syncItem(itemId);
      await _touch(item.orderId);
    });
  }

  /// Cancels an item after it went to the kitchen. A cancellation slip is
  /// queued for the kitchen printer so the cook stops.
  Future<void> cancelItem(String itemId, String reason, {String? actor}) {
    if (reason.trim().isEmpty) throw RuleViolation('Give a reason');
    return _db.transaction(() async {
      final item = await _item(itemId);
      if (item == null) throw RuleViolation('Item not found');
      final order = await _requireEditable(item.orderId);
      final from = ItemStatus.values.byName(item.status);
      if (!from.canMoveTo(ItemStatus.cancelled)) {
        throw RuleViolation('This item cannot be cancelled');
      }
      await (_db.update(
        _db.orderItems,
      )..where((t) => t.id.equals(itemId))).write(
        OrderItemsCompanion(
          status: Value(ItemStatus.cancelled.name),
          cancelReason: Value(reason.trim()),
          updatedAt: Value(_now),
        ),
      );
      await _syncItem(itemId);
      if (from != ItemStatus.draft) {
        final printerId = await _kitchenPrinterFor(item.kitchenPrinterId);
        if (printerId != null) {
          await _queuePrint(
            kind: 'kot',
            printerId: printerId,
            refId: item.kotId,
            payload: await _kotPayload(
              order: order,
              kotNo: null,
              items: [item],
              cancelled: true,
            ),
          );
        }
      }
      await _db.audit(
        'item.cancel',
        actor: actor,
        entity: 'order_items',
        entityId: itemId,
        detail: reason.trim(),
      );
      await _touch(item.orderId);
    });
  }

  Future<void> setDiscount(
    String orderId, {
    int? percentBp,
    Money? flat,
    String? actor,
  }) {
    if (percentBp != null && flat != null) {
      throw RuleViolation('Use either a percentage or an amount');
    }
    if ((percentBp ?? 0) < 0 || percentBp != null && percentBp > 10000) {
      throw RuleViolation('Discount must be between 0 and 100 percent');
    }
    if (flat != null && flat.isNegative) {
      throw RuleViolation('Discount cannot be negative');
    }
    return _db.transaction(() async {
      final order = await _requireNotFinal(orderId);
      if (order.status != OrderStatus.open.name &&
          order.status != OrderStatus.billed.name) {
        throw RuleViolation('This order is closed');
      }
      await (_db.update(_db.orders)..where((t) => t.id.equals(orderId))).write(
        OrdersCompanion(
          discountPercentBp: Value(percentBp == 0 ? null : percentBp),
          discountFlatPaise: Value(
            flat == null || flat.isZero ? null : flat.paise,
          ),
          updatedAt: Value(_now),
        ),
      );
      if (order.status == OrderStatus.billed.name) {
        // The bill keeps its invoice number but shows the new amount.
        final fresh = (await _require(orderId));
        final items = await itemsOf(orderId);
        final live = items
            .where((i) => i.status != ItemStatus.cancelled.name)
            .toList();
        await (_db.update(
          _db.orders,
        )..where((t) => t.id.equals(orderId))).write(
          OrdersCompanion(
            billSnapshot: Value(
              await _snapshot(
                fresh,
                await _totals(fresh, items),
                live,
                fresh.invoiceNo!,
                fresh.billedAt ?? _now,
              ),
            ),
          ),
        );
      }
      await _db.audit(
        'order.discount',
        actor: actor,
        entity: 'orders',
        entityId: orderId,
        detail: percentBp != null ? '$percentBp bp' : '${flat?.paise} paise',
      );
      await _syncOrder(orderId);
    });
  }

  Future<void> setCustomer(String orderId, String? customerId) {
    return _db.transaction(() async {
      await _requireNotFinal(orderId);
      await (_db.update(_db.orders)..where((t) => t.id.equals(orderId))).write(
        OrdersCompanion(customerId: Value(customerId), updatedAt: Value(_now)),
      );
      await _syncOrder(orderId);
    });
  }

  // ---- kitchen -------------------------------------------------------

  /// Sends every unsent item to the kitchen. Items are grouped by kitchen
  /// printer, one KOT per printer, and a print job is queued for each.
  Future<List<Kot>> sendKot(String orderId, {String? actor}) {
    return _db.transaction(() async {
      var order = await _requireEditable(orderId);
      final drafts = (await itemsOf(orderId))
          .where((i) => i.status == ItemStatus.draft.name)
          .toList();
      if (drafts.isEmpty) throw RuleViolation('Nothing new to send');
      order = await _ensureNumber(order);

      final groups = <String?, List<OrderItem>>{};
      for (final i in drafts) {
        final printer = await _kitchenPrinterFor(i.kitchenPrinterId);
        groups.putIfAbsent(printer, () => []).add(i);
      }

      final kots = <Kot>[];
      for (final entry in groups.entries) {
        final kotNo = await _db.nextCounter('kot:${order.businessDate}');
        final kotId = newId();
        await _db
            .into(_db.kots)
            .insert(
              KotsCompanion.insert(
                id: kotId,
                orderId: orderId,
                kotNo: kotNo,
                businessDate: order.businessDate,
                printerId: Value(entry.key),
                createdAt: _now,
                updatedAt: _now,
              ),
            );
        for (final i in entry.value) {
          await (_db.update(
            _db.orderItems,
          )..where((t) => t.id.equals(i.id))).write(
            OrderItemsCompanion(
              status: Value(ItemStatus.sent.name),
              kotId: Value(kotId),
              updatedAt: Value(_now),
            ),
          );
          await _syncItem(i.id);
        }
        final kot = await (_db.select(
          _db.kots,
        )..where((t) => t.id.equals(kotId))).getSingle();
        await _db.track('kots', kotId, 'upsert', kot.toJson());
        if (entry.key != null) {
          await _queuePrint(
            kind: 'kot',
            printerId: entry.key!,
            refId: kotId,
            payload: await _kotPayload(
              order: order,
              kotNo: kotNo,
              items: entry.value,
            ),
          );
        }
        kots.add(kot);
      }
      await _db.audit(
        'kot.send',
        actor: actor,
        entity: 'orders',
        entityId: orderId,
      );
      await _touch(orderId);
      return kots;
    });
  }

  /// Marks sent items as served (or any later kitchen state).
  Future<void> setItemStatus(String itemId, ItemStatus to) {
    return _db.transaction(() async {
      final item = await _item(itemId);
      if (item == null) throw RuleViolation('Item not found');
      final from = ItemStatus.values.byName(item.status);
      if (!from.canMoveTo(to)) {
        throw RuleViolation(
          'Cannot change item from ${from.name} to ${to.name}',
        );
      }
      await (_db.update(
        _db.orderItems,
      )..where((t) => t.id.equals(itemId))).write(
        OrderItemsCompanion(status: Value(to.name), updatedAt: Value(_now)),
      );
      await _syncItem(itemId);
    });
  }

  /// The kitchen printer for an item: its own, or the first active kitchen
  /// printer when it has none, or null when there is none at all.
  Future<String?> _kitchenPrinterFor(String? itemPrinterId) async {
    if (itemPrinterId != null) {
      final p = await _catalog.getPrinter(itemPrinterId);
      if (p != null && p.active) return p.id;
    }
    final all = (await _catalog.printers(purpose: 'kitchen'))
        .where((p) => p.active)
        .toList();
    return all.isEmpty ? null : all.first.id;
  }

  Future<String> _kotPayload({
    required Order order,
    required int? kotNo,
    required List<OrderItem> items,
    bool cancelled = false,
  }) async {
    final table = order.tableId == null
        ? null
        : await _catalog.getTable(order.tableId!);
    final waiter = order.waiterId == null
        ? null
        : await (_db.select(
            _db.staff,
          )..where((t) => t.id.equals(order.waiterId!))).getSingleOrNull();
    return jsonEncode({
      'kind': cancelled ? 'kotCancel' : 'kot',
      'kotNo': kotNo,
      'orderNo': order.orderNo,
      'orderType': order.type,
      'table': table?.name,
      'waiter': waiter?.name,
      'time': _now.toIso8601String(),
      'items': [
        for (final i in items)
          {'name': i.name, 'qty': i.quantity, 'note': i.note},
      ],
    });
  }

  Future<void> _queuePrint({
    required String kind,
    required String printerId,
    required String? refId,
    required String payload,
  }) async {
    final id = newId();
    await _db
        .into(_db.printJobs)
        .insert(
          PrintJobsCompanion.insert(
            id: id,
            kind: kind,
            printerId: printerId,
            refId: Value(refId),
            payload: payload,
            createdAt: _now,
            updatedAt: _now,
          ),
        );
  }

  // ---- table operations ---------------------------------------------

  Future<void> moveToTable(String orderId, String tableId) {
    return _db.transaction(() async {
      final order = await _requireNotFinal(orderId);
      if (order.type != OrderType.dineIn.name) {
        throw RuleViolation('Only dine-in orders have a table');
      }
      if (await _catalog.getTable(tableId) == null) {
        throw RuleViolation('Table not found');
      }
      await (_db.update(_db.orders)..where((t) => t.id.equals(orderId))).write(
        OrdersCompanion(tableId: Value(tableId), updatedAt: Value(_now)),
      );
      await _db.audit(
        'order.move',
        entity: 'orders',
        entityId: orderId,
        detail: tableId,
      );
      await _syncOrder(orderId);
    });
  }

  /// Moves every item of [sourceId] into [targetId] and closes the source.
  Future<void> merge(String sourceId, String targetId, {String? actor}) {
    if (sourceId == targetId) throw RuleViolation('Pick two different orders');
    return _db.transaction(() async {
      final source = await _requireEditable(sourceId);
      final target = await _requireEditable(targetId);
      await (_db.update(
        _db.orderItems,
      )..where((t) => t.orderId.equals(sourceId))).write(
        OrderItemsCompanion(orderId: Value(targetId), updatedAt: Value(_now)),
      );
      for (final i in await itemsOf(targetId)) {
        await _syncItem(i.id);
      }
      await (_db.update(_db.orders)..where((t) => t.id.equals(sourceId))).write(
        OrdersCompanion(
          status: Value(OrderStatus.voided.name),
          voidReason: Value('Merged into order ${target.orderNo}'),
          updatedAt: Value(_now),
        ),
      );
      if (target.customerId == null && source.customerId != null) {
        await (_db.update(_db.orders)..where((t) => t.id.equals(targetId)))
            .write(OrdersCompanion(customerId: Value(source.customerId)));
      }
      await _db.audit(
        'order.merge',
        actor: actor,
        entity: 'orders',
        entityId: targetId,
        detail: 'from $sourceId',
      );
      await _syncOrder(sourceId);
      await _touch(targetId);
    });
  }

  /// Moves some items (or part of their quantity) to a new order on the same
  /// table, for splitting a bill. [parts] maps item id to the quantity to
  /// move.
  Future<Order> split(String orderId, Map<String, int> parts, {String? actor}) {
    if (parts.isEmpty) throw RuleViolation('Choose items to split off');
    return _db.transaction(() async {
      final order = await _requireEditable(orderId);
      final items = {for (final i in await itemsOf(orderId)) i.id: i};
      var movedAll = true;
      for (final e in parts.entries) {
        final i = items[e.key];
        if (i == null || i.status == ItemStatus.cancelled.name) {
          throw RuleViolation('Item not found on this order');
        }
        if (e.value < 1 || e.value > i.quantity) {
          throw RuleViolation('Invalid quantity for ${i.name}');
        }
      }
      for (final i in items.values) {
        if (i.status == ItemStatus.cancelled.name) continue;
        if ((parts[i.id] ?? 0) != i.quantity) movedAll = false;
      }
      if (movedAll) throw RuleViolation('Leave at least one item behind');

      final fresh = await openOrder(
        type: OrderType.values.byName(order.type),
        tableId: order.tableId,
        waiterId: order.waiterId,
        customerId: order.customerId,
        guestCount: null,
      );
      for (final e in parts.entries) {
        final i = items[e.key]!;
        if (e.value == i.quantity) {
          await (_db.update(
            _db.orderItems,
          )..where((t) => t.id.equals(i.id))).write(
            OrderItemsCompanion(
              orderId: Value(fresh.id),
              updatedAt: Value(_now),
            ),
          );
          await _syncItem(i.id);
        } else {
          await (_db.update(
            _db.orderItems,
          )..where((t) => t.id.equals(i.id))).write(
            OrderItemsCompanion(
              quantity: Value(i.quantity - e.value),
              updatedAt: Value(_now),
            ),
          );
          await _syncItem(i.id);
          final copy = newId();
          await _db
              .into(_db.orderItems)
              .insert(
                OrderItemsCompanion.insert(
                  id: copy,
                  orderId: fresh.id,
                  menuItemId: Value(i.menuItemId),
                  name: i.name,
                  unitPricePaise: i.unitPricePaise,
                  quantity: e.value,
                  taxRateBp: Value(i.taxRateBp),
                  status: Value(i.status),
                  note: Value(i.note),
                  kotId: Value(i.kotId),
                  kitchenPrinterId: Value(i.kitchenPrinterId),
                  createdAt: _now,
                  updatedAt: _now,
                ),
              );
          await _syncItem(copy);
        }
      }
      await _db.audit(
        'order.split',
        actor: actor,
        entity: 'orders',
        entityId: orderId,
        detail: 'into ${fresh.id}',
      );
      await _touch(orderId);
      await _touch(fresh.id);
      return (await getOrder(fresh.id))!;
    });
  }

  // ---- billing and payment ------------------------------------------

  /// Freezes the totals, assigns the invoice number (once) and queues the
  /// bill print. Calling it again on a billed order returns it unchanged.
  Future<Order> bill(String orderId, {String? actor, bool print = true}) {
    return _db.transaction(() async {
      final order = await _requireNotFinal(orderId);
      if (order.status == OrderStatus.billed.name) return order;
      final items = await itemsOf(orderId);
      final live = items
          .where((i) => i.status != ItemStatus.cancelled.name)
          .toList();
      if (live.isEmpty) throw RuleViolation('Add items before billing');
      if (live.any((i) => i.status == ItemStatus.draft.name)) {
        throw RuleViolation('Send the new items to the kitchen before billing');
      }
      final s = await _settings.load();
      final totals = await _totals(order, items);

      var invoiceNo = order.invoiceNo;
      if (invoiceNo == null) {
        final local = _now.add(Duration(minutes: s.utcOffsetMinutes));
        final fy = financialYearLabel(local);
        final seq = await _db.nextCounter('invoice:$fy');
        invoiceNo = formatInvoiceNumber(
          prefix: s.invoicePrefix,
          date: local,
          sequence: seq,
        );
      }
      await (_db.update(_db.orders)..where((t) => t.id.equals(orderId))).write(
        OrdersCompanion(
          status: Value(OrderStatus.billed.name),
          invoiceNo: Value(invoiceNo),
          billedAt: Value(_now),
          billSnapshot: Value(
            await _snapshot(order, totals, live, invoiceNo, _now),
          ),
          updatedAt: Value(_now),
        ),
      );
      if (print) await _queueBillPrint(orderId);
      await _db.audit(
        'order.bill',
        actor: actor,
        entity: 'orders',
        entityId: orderId,
        detail: invoiceNo,
      );
      await _syncOrder(orderId);
      return (await getOrder(orderId))!;
    });
  }

  Future<String> _snapshot(
    Order order,
    Totals totals,
    List<OrderItem> live,
    String? invoiceNo,
    DateTime billedAt, {
    bool waiterBill = false,
    String? printedBy,
  }) async => jsonEncode(
    _totalsJson(totals, live)
      ..['invoiceNo'] = invoiceNo
      ..['waiterBill'] = waiterBill
      ..['printedBy'] = printedBy
      ..['orderNo'] = order.orderNo
      ..['table'] = await _tableName(order.tableId)
      ..['billedAt'] = billedAt.toIso8601String(),
  );

  /// Whether a waiter bill was printed for this order.
  Future<bool> hasWaiterBill(String orderId) async {
    final rows = await _db
        .customSelect(
          "SELECT 1 FROM audit_log WHERE action = 'order.waiterBill' "
          'AND entity_id = ? LIMIT 1',
          variables: [Variable<String>(orderId)],
        )
        .get();
    return rows.isNotEmpty;
  }

  /// Prints a provisional "waiter bill" for the guest, without billing: the
  /// order stays open (more can be ordered), no invoice number is used. The
  /// counter prints the final bill when it takes the payment.
  Future<void> printWaiterBill(
    String orderId, {
    String? actor,
    String? printedBy,
  }) {
    return _db.transaction(() async {
      final order = await _requireNotFinal(orderId);
      final items = await itemsOf(orderId);
      final live = items
          .where((i) => i.status != ItemStatus.cancelled.name)
          .toList();
      if (live.isEmpty) throw RuleViolation('Add items before printing a bill');
      if (live.any((i) => i.status == ItemStatus.draft.name)) {
        throw RuleViolation('Send the new items to the kitchen first');
      }
      final printers = (await _catalog.printers(purpose: 'bill'))
          .where((p) => p.active)
          .toList();
      if (printers.isEmpty) {
        throw RuleViolation('No bill printer is set up');
      }
      await _queuePrint(
        kind: 'bill',
        printerId: printers.first.id,
        refId: orderId,
        payload: await _snapshot(
          order,
          await _totals(order, items),
          live,
          order.invoiceNo,
          _now,
          waiterBill: true,
          printedBy: printedBy,
        ),
      );
      await _db.audit(
        'order.waiterBill',
        actor: actor,
        entity: 'orders',
        entityId: orderId,
      );
    });
  }

  /// Queues another print of the bill.
  Future<void> reprintBill(String orderId, {String? actor}) {
    return _db.transaction(() async {
      final order = await _require(orderId);
      if (order.invoiceNo == null) {
        throw RuleViolation('This order is not billed');
      }
      await _queueBillPrint(orderId);
      await _db.audit(
        'order.reprint',
        actor: actor,
        entity: 'orders',
        entityId: orderId,
      );
    });
  }

  Future<void> _queueBillPrint(String orderId) async {
    final printers = (await _catalog.printers(purpose: 'bill'))
        .where((p) => p.active)
        .toList();
    if (printers.isEmpty) return;
    final order = await _require(orderId);
    await _queuePrint(
      kind: 'bill',
      printerId: printers.first.id,
      refId: orderId,
      payload: order.billSnapshot ?? '{}',
    );
  }

  /// Opens a billed order again, for example to add an item after the guest
  /// asked for the bill. The invoice number is kept and reused.
  Future<void> reopen(String orderId, {String? actor}) {
    return _db.transaction(() async {
      final order = await _require(orderId);
      OrderStatus.values.byName(order.status).moveTo(OrderStatus.open);
      await (_db.update(_db.orders)..where((t) => t.id.equals(orderId))).write(
        OrdersCompanion(
          status: Value(OrderStatus.open.name),
          billSnapshot: const Value(null),
          updatedAt: Value(_now),
        ),
      );
      await _db.audit(
        'order.reopen',
        actor: actor,
        entity: 'orders',
        entityId: orderId,
      );
      await _syncOrder(orderId);
    });
  }

  /// Settles the bill. Payments must add up to the grand total exactly; the
  /// till screen works out change for cash.
  Future<Order> pay(
    String orderId,
    List<PaymentInput> payments, {
    String? actor,
    bool printBill = true,
  }) {
    return _db.transaction(() async {
      var order = await _requireNotFinal(orderId);
      if (order.status == OrderStatus.open.name) {
        // An already billed order is not printed again here.
        order = await bill(orderId, actor: actor, print: printBill);
      }
      final totals = await this.totals(orderId);
      final paid = payments.fold(Money.zero, (s, p) => s + p.amount);
      if (payments.any((p) => p.amount.paise <= 0)) {
        throw RuleViolation('Payment amounts must be above zero');
      }
      if (paid != totals.grandTotal) {
        throw RuleViolation(
          'Payments (${paid.format()}) must equal the bill (${totals.grandTotal.format()})',
        );
      }
      for (final p in payments) {
        final id = newId();
        await _db
            .into(_db.payments)
            .insert(
              PaymentsCompanion.insert(
                id: id,
                orderId: orderId,
                method: p.method.name,
                amountPaise: p.amount.paise,
                reference: Value(p.reference),
                receivedBy: Value(actor),
                createdAt: _now,
                updatedAt: _now,
              ),
            );
        final row = await (_db.select(
          _db.payments,
        )..where((t) => t.id.equals(id))).getSingle();
        await _db.track('payments', id, 'upsert', row.toJson());
      }
      await (_db.update(_db.orders)..where((t) => t.id.equals(orderId))).write(
        OrdersCompanion(
          status: Value(OrderStatus.paid.name),
          paidAt: Value(_now),
          updatedAt: Value(_now),
        ),
      );
      await _db.audit(
        'order.pay',
        actor: actor,
        entity: 'orders',
        entityId: orderId,
        detail: '${paid.paise}',
      );
      await _syncOrder(orderId);
      return (await getOrder(orderId))!;
    });
  }

  /// Cancels an unpaid order. A billed order keeps its invoice number so the
  /// sequence has no gap.
  Future<void> voidOrder(String orderId, String reason, {String? actor}) {
    if (reason.trim().isEmpty) throw RuleViolation('Give a reason');
    return _db.transaction(() async {
      final order = await _requireNotFinal(orderId);
      OrderStatus.values.byName(order.status).moveTo(OrderStatus.voided);
      await (_db.update(_db.orders)..where((t) => t.id.equals(orderId))).write(
        OrdersCompanion(
          status: Value(OrderStatus.voided.name),
          voidReason: Value(reason.trim()),
          updatedAt: Value(_now),
        ),
      );
      await _db.audit(
        'order.void',
        actor: actor,
        entity: 'orders',
        entityId: orderId,
        detail: reason.trim(),
      );
      await _syncOrder(orderId);
    });
  }

  Future<List<Payment>> paymentsOf(String orderId) =>
      (_db.select(_db.payments)..where((t) => t.orderId.equals(orderId))).get();

  // ---- helpers -------------------------------------------------------

  Future<Order> _requireEditable(String id) async {
    final o = await _require(id);
    if (o.status != OrderStatus.open.name) {
      throw RuleViolation(
        o.status == OrderStatus.billed.name
            ? 'This order is billed. Reopen it to change items.'
            : 'This order is closed',
      );
    }
    return o;
  }

  Future<Order> _requireNotFinal(String id) async {
    final o = await _require(id);
    if (OrderStatus.values.byName(o.status).isFinal) {
      throw RuleViolation('This order is closed');
    }
    return o;
  }

  Future<String?> _tableName(String? id) async =>
      id == null ? null : (await _catalog.getTable(id))?.name;

  Future<void> _touch(String orderId) async {
    await (_db.update(_db.orders)..where((t) => t.id.equals(orderId))).write(
      OrdersCompanion(updatedAt: Value(_now)),
    );
    await _syncOrder(orderId);
  }

  Future<void> _syncOrder(String id) async {
    final row = await (_db.select(
      _db.orders,
    )..where((t) => t.id.equals(id))).getSingle();
    await _db.track('orders', id, 'upsert', row.toJson());
  }

  Future<void> _syncItem(String id) async {
    final row = await (_db.select(
      _db.orderItems,
    )..where((t) => t.id.equals(id))).getSingle();
    await _db.track('order_items', id, 'upsert', row.toJson());
  }

  Map<String, Object?> _totalsJson(Totals t, List<OrderItem> items) => {
    'kind': 'bill',
    'subtotal': t.subtotal.paise,
    'discount': t.discount.paise,
    'charges': [
      for (final c in t.charges) {'name': c.name, 'amount': c.amount.paise},
    ],
    'taxMode': t.taxMode.name,
    'taxLines': [
      for (final l in t.taxLines)
        {
          'rateBp': l.rateBp,
          'taxable': l.taxable.paise,
          'tax': l.tax.paise,
          'cgst': l.cgst.paise,
          'sgst': l.sgst.paise,
        },
    ],
    'taxTotal': t.taxTotal.paise,
    'roundOff': t.roundOff.paise,
    'grandTotal': t.grandTotal.paise,
    'items': [
      for (final i in items)
        {
          'name': i.name,
          'qty': i.quantity,
          'unit': i.unitPricePaise,
          'total': i.unitPricePaise * i.quantity,
          'taxRateBp': i.taxRateBp,
        },
    ],
  };
}
