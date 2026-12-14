import 'package:drift/drift.dart';

import 'database.dart';
import 'ids.dart';

/// Totals for one customer, for the CRM screen.
final class CustomerStats {
  const CustomerStats({
    required this.visits,
    required this.totalPaise,
    required this.lastVisit,
  });
  final int visits;
  final int totalPaise;
  final DateTime? lastVisit;
}

class CustomerRepo {
  CustomerRepo(this._db);
  final HubDatabase _db;

  DateTime get _now => _db.clock();

  static String? _clean(String? s) {
    final v = s?.trim();
    return (v == null || v.isEmpty) ? null : v;
  }

  static String? normalizePhone(String? raw) {
    if (raw == null) return null;
    var digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 12 && digits.startsWith('91')) {
      digits = digits.substring(2);
    }
    if (digits.length == 11 && digits.startsWith('0')) {
      digits = digits.substring(1);
    }
    return digits.isEmpty ? null : digits;
  }

  Future<Customer> add({
    required String name,
    String? phone,
    String? email,
    String? notes,
    String? place,
    DateTime? birthday,
  }) {
    final p = normalizePhone(phone);
    return _db.transaction(() async {
      if (p != null && await findByPhone(p) != null) {
        throw StateError('A customer with this phone number already exists');
      }
      final id = newId();
      await _db
          .into(_db.customers)
          .insert(
            CustomersCompanion.insert(
              id: id,
              name: name.trim(),
              phone: Value(p),
              email: Value(email),
              notes: Value(notes),
              place: Value(_clean(place)),
              birthday: Value(birthday),
              createdAt: _now,
              updatedAt: _now,
            ),
          );
      final row = (await get(id))!;
      await _db.track('customers', id, 'upsert', row.toJson());
      return row;
    });
  }

  Future<Customer?> get(String id) => (_db.select(
    _db.customers,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();

  Future<Customer?> findByPhone(String phone) {
    final p = normalizePhone(phone);
    if (p == null) return Future.value(null);
    return (_db.select(_db.customers)
          ..where((t) => t.phone.equals(p) & t.deletedAt.isNull()))
        .getSingleOrNull();
  }

  Future<void> update(
    String id, {
    String? name,
    String? phone,
    String? email,
    String? notes,
    String? place,
  }) {
    final p = normalizePhone(phone);
    return _db.transaction(() async {
      if (p != null) {
        final clash = await findByPhone(p);
        if (clash != null && clash.id != id) {
          throw StateError('A customer with this phone number already exists');
        }
      }
      await (_db.update(_db.customers)..where((t) => t.id.equals(id))).write(
        CustomersCompanion(
          name: Value.absentIfNull(name?.trim()),
          phone: Value.absentIfNull(p),
          email: Value.absentIfNull(email),
          notes: Value.absentIfNull(notes),
          place: Value.absentIfNull(_clean(place)),
          updatedAt: Value(_now),
        ),
      );
      final row = (await get(id))!;
      await _db.track('customers', id, 'upsert', row.toJson());
    });
  }

  /// Search by name or phone, for the customer picker.
  Future<List<Customer>> search(String query, {int limit = 30}) {
    final q = query.trim();
    final sel = _db.select(_db.customers)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy([(t) => OrderingTerm.asc(t.name)])
      ..limit(limit);
    if (q.isNotEmpty) {
      sel.where(
        (t) =>
            t.name.like('%$q%') | t.phone.like('%$q%') | t.place.like('%$q%'),
      );
    }
    return sel.get();
  }

  Future<CustomerStats> stats(String customerId) async {
    final rows = await _db
        .customSelect(
          '''
      SELECT COUNT(*) AS visits,
             COALESCE(SUM((SELECT SUM(amount_paise) FROM payments p
                           WHERE p.order_id = o.id AND p.deleted_at IS NULL)), 0) AS total,
             MAX(o.paid_at) AS last_visit
      FROM orders o
      WHERE o.customer_id = ? AND o.status = 'paid' AND o.deleted_at IS NULL
      ''',
          variables: [Variable.withString(customerId)],
        )
        .get();
    final r = rows.single;
    final last = r.read<String?>('last_visit');
    return CustomerStats(
      visits: r.read<int>('visits'),
      totalPaise: r.read<int>('total'),
      lastVisit: last == null ? null : DateTime.parse(last),
    );
  }
}
