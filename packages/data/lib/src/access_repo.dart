import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:drift/drift.dart';

import 'database.dart';
import 'ids.dart';

/// Staff accounts (PIN login) and paired waiter devices.
class AccessRepo {
  AccessRepo(this._db);
  final HubDatabase _db;

  DateTime get _now => _db.clock();
  static final _rng = Random.secure();

  static String _hashPin(String pin, String salt) {
    List<int> digest = utf8.encode('$salt:$pin');
    for (var i = 0; i < 4000; i++) {
      digest = sha256.convert(digest).bytes;
    }
    return base64Url.encode(digest);
  }

  static String _randomHex(int bytes) => List.generate(
    bytes,
    (_) => _rng.nextInt(256),
  ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  // ---- staff ---------------------------------------------------------

  Future<StaffData> addStaff({
    required String name,
    required Role role,
    required String pin,
    String? actor,
  }) {
    _checkPin(pin);
    return _db.transaction(() async {
      if (await findByPin(pin) != null) {
        throw StateError('That PIN is already used by someone else');
      }
      final id = newId();
      final salt = _randomHex(8);
      await _db
          .into(_db.staff)
          .insert(
            StaffCompanion.insert(
              id: id,
              name: name.trim(),
              role: role.name,
              pinHash: _hashPin(pin, salt),
              pinSalt: salt,
              createdAt: _now,
              updatedAt: _now,
            ),
          );
      final row = await getStaff(id);
      await _db.track('staff', id, 'upsert', _safe(row!));
      await _db.audit('staff.add', actor: actor, entity: 'staff', entityId: id);
      return row;
    });
  }

  Future<void> changePin(String id, String pin, {String? actor}) {
    _checkPin(pin);
    return _db.transaction(() async {
      final clash = await findByPin(pin);
      if (clash != null && clash.id != id) {
        throw StateError('That PIN is already used by someone else');
      }
      final salt = _randomHex(8);
      await (_db.update(_db.staff)..where((t) => t.id.equals(id))).write(
        StaffCompanion(
          pinHash: Value(_hashPin(pin, salt)),
          pinSalt: Value(salt),
          updatedAt: Value(_now),
        ),
      );
      final row = await getStaff(id);
      await _db.track('staff', id, 'upsert', _safe(row!));
      await _db.audit('staff.pin', actor: actor, entity: 'staff', entityId: id);
    });
  }

  Future<void> updateStaff(
    String id, {
    String? name,
    Role? role,
    bool? active,
    String? actor,
  }) {
    return _db.transaction(() async {
      await (_db.update(_db.staff)..where((t) => t.id.equals(id))).write(
        StaffCompanion(
          name: Value.absentIfNull(name?.trim()),
          role: Value.absentIfNull(role?.name),
          active: Value.absentIfNull(active),
          updatedAt: Value(_now),
        ),
      );
      final row = await getStaff(id);
      await _db.track('staff', id, 'upsert', _safe(row!));
      await _db.audit(
        'staff.update',
        actor: actor,
        entity: 'staff',
        entityId: id,
      );
    });
  }

  /// Removes a staff member for good from the lists (their past orders and
  /// the audit trail keep their id). Their phones are disconnected, they are
  /// signed out at once, and their PIN can be used again. You cannot remove
  /// yourself or the last owner.
  Future<void> deleteStaff(String id, {String? actor}) {
    return _db.transaction(() async {
      final s = await getStaff(id);
      if (s == null) return;
      if (id == actor) {
        throw StateError('You cannot delete your own account');
      }
      if (s.role == Role.owner.name) {
        final owners = (await listStaff(includeInactive: true))
            .where((o) => o.role == Role.owner.name && o.id != id);
        if (owners.isEmpty) {
          throw StateError('You cannot delete the last owner');
        }
      }
      for (final d in await listDevices()) {
        if (d.staffId == id && d.revokedAt == null) {
          await revokeDevice(d.id, actor: actor);
        }
      }
      final now = _now.toIso8601String();
      await (_db.update(_db.staff)..where((t) => t.id.equals(id))).write(
        StaffCompanion(
          active: const Value(false),
          deletedAt: Value(_now),
          updatedAt: Value(_now),
        ),
      );
      await _db.track('staff', id, 'delete', {'id': id, 'deletedAt': now});
      await _db.audit(
        'staff.delete',
        actor: actor,
        entity: 'staff',
        entityId: id,
      );
    });
  }

  Future<StaffData?> getStaff(String id) => (_db.select(
    _db.staff,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();

  Future<List<StaffData>> listStaff({bool includeInactive = false}) {
    final q = _db.select(_db.staff)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy([(t) => OrderingTerm.asc(t.name)]);
    if (!includeInactive) q.where((t) => t.active.equals(true));
    return q.get();
  }

  /// Whether [pin] is the PIN of [s].
  bool pinMatches(StaffData s, String pin) =>
      _hashPin(pin, s.pinSalt) == s.pinHash;

  /// Finds the active staff member whose PIN this is, or null.
  Future<StaffData?> findByPin(String pin) async {
    final all = await listStaff();
    for (final s in all) {
      if (_hashPin(pin, s.pinSalt) == s.pinHash) return s;
    }
    return null;
  }

  /// Staff as uploaded to the owner's cloud copy. The salted PIN hash goes
  /// too (never the PIN itself) so restoring on a new computer keeps every
  /// PIN. It sits behind the owner's cloud login.
  static Map<String, Object?> _safe(StaffData s) => s.toJson();

  /// Queues every staff member for upload again, so older cloud copies that
  /// were made without PIN hashes catch up.
  Future<void> resyncAllStaff() {
    return _db.transaction(() async {
      for (final s in await listStaff(includeInactive: true)) {
        await _db.track('staff', s.id, 'upsert', _safe(s));
      }
    });
  }

  static void _checkPin(String pin) {
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) {
      throw ArgumentError('PIN must be 4 to 6 digits');
    }
  }

  // ---- devices -------------------------------------------------------

  /// Pairs a new phone. Returns the secret token, which is shown once (in
  /// the QR code) and stored only as a hash.
  Future<({Device device, String token})> pairDevice(
    String name, {
    String? staffId,
    String? actor,
  }) {
    return _db.transaction(() async {
      // One phone per person: pairing again replaces their old phone.
      if (staffId != null) {
        final old =
            await (_db.select(_db.devices)..where(
                  (t) =>
                      t.staffId.equals(staffId) &
                      t.revokedAt.isNull() &
                      t.deletedAt.isNull(),
                ))
                .get();
        for (final d in old) {
          await revokeDevice(d.id, actor: actor);
        }
      }
      final id = newId();
      final token = _randomHex(24);
      await _db
          .into(_db.devices)
          .insert(
            DevicesCompanion.insert(
              id: id,
              name: name.trim(),
              tokenHash: _tokenHash(token),
              staffId: Value(staffId),
              createdAt: _now,
              updatedAt: _now,
            ),
          );
      final row = await getDevice(id);
      await _db.track('devices', id, 'upsert', {
        'id': id,
        'name': row!.name,
        'staffId': staffId,
        'createdAt': row.createdAt.toIso8601String(),
      });
      await _db.audit(
        'device.pair',
        actor: actor,
        entity: 'devices',
        entityId: id,
      );
      return (device: row, token: token);
    });
  }

  static String _tokenHash(String token) =>
      sha256.convert(utf8.encode(token)).toString();

  Future<Device?> getDevice(String id) => (_db.select(
    _db.devices,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();

  /// The device that owns [token], if it is paired and not revoked.
  Future<Device?> authenticateDevice(String token) async {
    final d =
        await (_db.select(_db.devices)..where(
              (t) =>
                  t.tokenHash.equals(_tokenHash(token)) &
                  t.deletedAt.isNull() &
                  t.revokedAt.isNull(),
            ))
            .getSingleOrNull();
    if (d == null) return null;
    await (_db.update(_db.devices)..where((t) => t.id.equals(d.id))).write(
      DevicesCompanion(lastSeenAt: Value(_now)),
    );
    return d;
  }

  Future<void> revokeDevice(String id, {String? actor}) {
    return _db.transaction(() async {
      await (_db.update(_db.devices)..where((t) => t.id.equals(id))).write(
        DevicesCompanion(revokedAt: Value(_now), updatedAt: Value(_now)),
      );
      await _db.track('devices', id, 'upsert', {
        'id': id,
        'revokedAt': _now.toIso8601String(),
      });
      await _db.audit(
        'device.revoke',
        actor: actor,
        entity: 'devices',
        entityId: id,
      );
    });
  }

  Future<List<Device>> listDevices() =>
      (_db.select(_db.devices)..where((t) => t.deletedAt.isNull())).get();
}
