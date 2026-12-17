import 'dart:convert';

import 'package:drift/drift.dart';

import 'database.dart';

/// Headline numbers for a range of business dates. Amounts are in paise.
final class SalesSummary {
  const SalesSummary({
    required this.orders,
    required this.sales,
    required this.subtotal,
    required this.discount,
    required this.charges,
    required this.tax,
    required this.voidedOrders,
    required this.cancelledItems,
    required this.guests,
  });
  final int orders;
  final int sales;
  final int subtotal;
  final int discount;
  final int charges;
  final int tax;
  final int voidedOrders;
  final int cancelledItems;
  final int guests;

  int get averageOrder => orders == 0 ? 0 : (sales / orders).round();
}

final class ItemSales {
  const ItemSales(this.name, this.quantity, this.revenue);
  final String name;
  final int quantity;
  final int revenue;
}

final class KeyedTotal {
  const KeyedTotal(this.key, this.count, this.amount);
  final String key;
  final int count;
  final int amount;
}

/// Narrows a report to one kind of order or one waiter.
final class ReportFilter {
  const ReportFilter({this.orderType, this.waiterId});
  static const none = ReportFilter();
  final String? orderType;
  final String? waiterId;

  /// SQL to append to a WHERE on the orders table aliased `o`.
  String get sql =>
      '${orderType == null ? '' : 'AND o.type = ? '}'
      '${waiterId == null ? '' : 'AND o.waiter_id = ? '}';
  List<Variable> get vars => [
    if (orderType != null) Variable.withString(orderType!),
    if (waiterId != null) Variable.withString(waiterId!),
  ];
}

/// One menu item's sales over a period.
final class ItemReportRow {
  const ItemReportRow({
    required this.name,
    required this.category,
    required this.quantity,
    required this.orders,
    required this.revenue,
    required this.cancelled,
  });
  final String name;
  final String category;
  final int quantity;

  /// In how many bills it appeared.
  final int orders;

  /// Item sales before discount, charges and tax, in paise.
  final int revenue;

  /// Portions that were ordered and then cancelled.
  final int cancelled;
  int get averagePrice => quantity == 0 ? 0 : (revenue / quantity).round();
}

/// Reports computed from paid orders of a range of business dates.
class ReportRepo {
  ReportRepo(this._db);
  final HubDatabase _db;

  static const _paid = "o.status = 'paid' AND o.deleted_at IS NULL";

  Future<SalesSummary> summary(
    String fromDate,
    String toDate, {
    ReportFilter f = ReportFilter.none,
  }) async {
    final paid = await _db
        .customSelect(
          '''
      SELECT o.bill_snapshot AS snap, o.guest_count AS guests
      FROM orders o
      WHERE $_paid AND o.business_date BETWEEN ? AND ? ${f.sql}
      ''',
          variables: [
            Variable.withString(fromDate),
            Variable.withString(toDate),
            ...f.vars,
          ],
        )
        .get();
    var sales = 0, subtotal = 0, discount = 0, charges = 0, tax = 0, guests = 0;
    for (final r in paid) {
      final s = jsonDecode(r.read<String>('snap')) as Map<String, Object?>;
      sales += s['grandTotal'] as int;
      subtotal += s['subtotal'] as int;
      discount += s['discount'] as int;
      tax += s['taxTotal'] as int;
      for (final c in (s['charges'] as List)) {
        charges += (c as Map)['amount'] as int;
      }
      guests += r.read<int?>('guests') ?? 0;
    }
    final voided = await _db
        .customSelect(
          '''
      SELECT COUNT(*) AS n FROM orders o
      WHERE o.status = 'voided' AND o.deleted_at IS NULL
        AND o.business_date BETWEEN ? AND ? ${f.sql}
        AND (o.void_reason IS NULL OR o.void_reason NOT LIKE 'Merged into%')
      ''',
          variables: [
            Variable.withString(fromDate),
            Variable.withString(toDate),
            ...f.vars,
          ],
        )
        .getSingle();
    final cancelled = await _db
        .customSelect(
          '''
      SELECT COUNT(*) AS n FROM order_items i
      JOIN orders o ON o.id = i.order_id
      WHERE i.status = 'cancelled' AND o.business_date BETWEEN ? AND ? ${f.sql}
      ''',
          variables: [
            Variable.withString(fromDate),
            Variable.withString(toDate),
            ...f.vars,
          ],
        )
        .getSingle();
    return SalesSummary(
      orders: paid.length,
      sales: sales,
      subtotal: subtotal,
      discount: discount,
      charges: charges,
      tax: tax,
      voidedOrders: voided.read<int>('n'),
      cancelledItems: cancelled.read<int>('n'),
      guests: guests,
    );
  }

  Future<List<ItemSales>> topItems(
    String fromDate,
    String toDate, {
    ReportFilter f = ReportFilter.none,
    int limit = 20,
  }) async {
    final rows = await _db
        .customSelect(
          '''
      SELECT i.name AS name, SUM(i.quantity) AS qty,
             SUM(i.quantity * i.unit_price_paise) AS revenue
      FROM order_items i JOIN orders o ON o.id = i.order_id
      WHERE $_paid AND i.status != 'cancelled' AND i.deleted_at IS NULL
        AND o.business_date BETWEEN ? AND ? ${f.sql}
      GROUP BY i.name ORDER BY qty DESC, revenue DESC LIMIT ?
      ''',
          variables: [
            Variable.withString(fromDate),
            Variable.withString(toDate),
            ...f.vars,
            Variable.withInt(limit),
          ],
        )
        .get();
    return [
      for (final r in rows)
        ItemSales(
          r.read<String>('name'),
          r.read<int>('qty'),
          r.read<int>('revenue'),
        ),
    ];
  }

  /// Every item sold in the period, with how many portions went and what
  /// they brought in. Sorting and searching is left to the screen.
  Future<List<ItemReportRow>> itemReport(
    String fromDate,
    String toDate, {
    ReportFilter f = ReportFilter.none,
  }) async {
    final rows = await _db
        .customSelect(
          '''
      SELECT i.name AS name, COALESCE(c.name, 'Other') AS category,
             SUM(i.quantity) AS qty, COUNT(DISTINCT o.id) AS bills,
             SUM(i.quantity * i.unit_price_paise) AS revenue
      FROM order_items i
      JOIN orders o ON o.id = i.order_id
      LEFT JOIN menu_items m ON m.id = i.menu_item_id
      LEFT JOIN categories c ON c.id = m.category_id
      WHERE $_paid AND i.status != 'cancelled' AND i.deleted_at IS NULL
        AND o.business_date BETWEEN ? AND ? ${f.sql}
      GROUP BY i.name, category
      ''',
          variables: [
            Variable.withString(fromDate),
            Variable.withString(toDate),
            ...f.vars,
          ],
        )
        .get();
    final cancelledRows = await _db
        .customSelect(
          '''
      SELECT i.name AS name, SUM(i.quantity) AS qty
      FROM order_items i JOIN orders o ON o.id = i.order_id
      WHERE i.status = 'cancelled' AND o.deleted_at IS NULL
        AND o.business_date BETWEEN ? AND ? ${f.sql}
      GROUP BY i.name
      ''',
          variables: [
            Variable.withString(fromDate),
            Variable.withString(toDate),
            ...f.vars,
          ],
        )
        .get();
    final cancelled = {
      for (final r in cancelledRows) r.read<String>('name'): r.read<int>('qty'),
    };
    return [
      for (final r in rows)
        ItemReportRow(
          name: r.read<String>('name'),
          category: r.read<String>('category'),
          quantity: r.read<int>('qty'),
          orders: r.read<int>('bills'),
          revenue: r.read<int>('revenue'),
          cancelled: cancelled[r.read<String>('name')] ?? 0,
        ),
    ];
  }

  Future<List<KeyedTotal>> byCategory(
    String fromDate,
    String toDate, {
    ReportFilter f = ReportFilter.none,
  }) async {
    final rows = await _db
        .customSelect(
          '''
      SELECT COALESCE(c.name, 'Other') AS k, SUM(i.quantity) AS n,
             SUM(i.quantity * i.unit_price_paise) AS amount
      FROM order_items i
      JOIN orders o ON o.id = i.order_id
      LEFT JOIN menu_items m ON m.id = i.menu_item_id
      LEFT JOIN categories c ON c.id = m.category_id
      WHERE $_paid AND i.status != 'cancelled' AND i.deleted_at IS NULL
        AND o.business_date BETWEEN ? AND ? ${f.sql}
      GROUP BY k ORDER BY amount DESC
      ''',
          variables: [
            Variable.withString(fromDate),
            Variable.withString(toDate),
            ...f.vars,
          ],
        )
        .get();
    return _keyed(rows);
  }

  Future<List<KeyedTotal>> byPaymentMethod(
    String fromDate,
    String toDate, {
    ReportFilter f = ReportFilter.none,
  }) async {
    final rows = await _db
        .customSelect(
          '''
      SELECT p.method AS k, COUNT(*) AS n, SUM(p.amount_paise) AS amount
      FROM payments p JOIN orders o ON o.id = p.order_id
      WHERE $_paid AND o.business_date BETWEEN ? AND ? ${f.sql}
      GROUP BY p.method ORDER BY amount DESC
      ''',
          variables: [
            Variable.withString(fromDate),
            Variable.withString(toDate),
            ...f.vars,
          ],
        )
        .get();
    return _keyed(rows);
  }

  Future<List<KeyedTotal>> byWaiter(
    String fromDate,
    String toDate, {
    ReportFilter f = ReportFilter.none,
  }) async {
    final rows = await _db
        .customSelect(
          '''
      SELECT COALESCE(s.name, 'Counter') AS k, COUNT(*) AS n,
             SUM(CAST(json_extract(o.bill_snapshot, '\$.grandTotal') AS INTEGER)) AS amount
      FROM orders o LEFT JOIN staff s ON s.id = o.waiter_id
      WHERE $_paid AND o.business_date BETWEEN ? AND ? ${f.sql}
      GROUP BY k ORDER BY amount DESC
      ''',
          variables: [
            Variable.withString(fromDate),
            Variable.withString(toDate),
            ...f.vars,
          ],
        )
        .get();
    return _keyed(rows);
  }

  Future<List<KeyedTotal>> byOrderType(
    String fromDate,
    String toDate, {
    ReportFilter f = ReportFilter.none,
  }) async {
    final rows = await _db
        .customSelect(
          '''
      SELECT o.type AS k, COUNT(*) AS n,
             SUM(CAST(json_extract(o.bill_snapshot, '\$.grandTotal') AS INTEGER)) AS amount
      FROM orders o
      WHERE $_paid AND o.business_date BETWEEN ? AND ? ${f.sql}
      GROUP BY o.type ORDER BY amount DESC
      ''',
          variables: [
            Variable.withString(fromDate),
            Variable.withString(toDate),
            ...f.vars,
          ],
        )
        .get();
    return _keyed(rows);
  }

  /// Sales per local hour of the day (0 to 23), for the busy-hours chart.
  Future<List<KeyedTotal>> byHour(
    String fromDate,
    String toDate, {
    ReportFilter f = ReportFilter.none,
    int utcOffsetMinutes = 330,
  }) async {
    final rows = await _db
        .customSelect(
          '''
      SELECT o.paid_at AS at,
             CAST(json_extract(o.bill_snapshot, '\$.grandTotal') AS INTEGER) AS amount
      FROM orders o
      WHERE $_paid AND o.business_date BETWEEN ? AND ? ${f.sql}
      ''',
          variables: [
            Variable.withString(fromDate),
            Variable.withString(toDate),
            ...f.vars,
          ],
        )
        .get();
    final counts = List.filled(24, 0);
    final sums = List.filled(24, 0);
    for (final r in rows) {
      final local = DateTime.parse(r.read<String>('at'))
          .toUtc()
          .add(Duration(minutes: utcOffsetMinutes));
      counts[local.hour]++;
      sums[local.hour] += r.read<int>('amount');
    }
    return [for (var h = 0; h < 24; h++) KeyedTotal('$h', counts[h], sums[h])];
  }

  /// One row per day, for the trend chart.
  Future<List<KeyedTotal>> byDay(
    String fromDate,
    String toDate, {
    ReportFilter f = ReportFilter.none,
  }) async {
    final rows = await _db
        .customSelect(
          '''
      SELECT o.business_date AS k, COUNT(*) AS n,
             SUM(CAST(json_extract(o.bill_snapshot, '\$.grandTotal') AS INTEGER)) AS amount
      FROM orders o
      WHERE $_paid AND o.business_date BETWEEN ? AND ? ${f.sql}
      GROUP BY o.business_date ORDER BY o.business_date
      ''',
          variables: [
            Variable.withString(fromDate),
            Variable.withString(toDate),
            ...f.vars,
          ],
        )
        .get();
    return _keyed(rows);
  }

  List<KeyedTotal> _keyed(List<QueryRow> rows) => [
    for (final r in rows)
      KeyedTotal(r.read<String>('k'), r.read<int>('n'), r.read<int>('amount')),
  ];
}
