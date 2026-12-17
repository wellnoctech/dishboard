import 'dart:async';
import 'dart:math';

import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:dishboard_printing/dishboard_printing.dart';

import 'local_hub_api.dart';

/// A logged-in person on the hub.
final class StaffSession {
  StaffSession(this.token, this.staffId, this.expiresAt, {this.deviceId});
  final String token;
  final String staffId;
  final String? deviceId;
  final DateTime expiresAt;
}

/// The counter's brain: owns the database, repositories, print queue,
/// sessions and live events. The counter UI and the HTTP server both go
/// through here.
class Hub {
  Hub({
    required this.db,
    PrinterTransport? transport,
    this.hubName = 'DishBoard counter',
    this.sessionLength = const Duration(hours: 12),
    this.maxPinFailures = 5,
    this.lockout = const Duration(minutes: 1),
  }) : catalog = CatalogRepo(db),
       access = AccessRepo(db),
       customers = CustomerRepo(db),
       settings = SettingsRepo(db),
       reports = ReportRepo(db) {
    orders = OrderRepo(db, catalog, settings);
    printWorker = PrintWorker(
      db: db,
      transport: transport ?? const RoutingPrinterTransport(),
    );
  }

  final HubDatabase db;
  final String hubName;
  final Duration sessionLength;
  final int maxPinFailures;
  final Duration lockout;

  final CatalogRepo catalog;
  final AccessRepo access;
  final CustomerRepo customers;
  final SettingsRepo settings;
  final ReportRepo reports;
  late final OrderRepo orders;
  late final PrintWorker printWorker;

  final _events = StreamController<HubEvent>.broadcast();
  final _sessions = <String, StaffSession>{};
  final _failures = <DateTime>[];
  final _pairingCodes = <String, ({DateTime expiry, String? staffId})>{};
  static final _rng = Random.secure();

  DateTime get now => db.clock();

  Stream<HubEvent> get events => _events.stream;
  void emit(HubEvent e) {
    if (!_events.isClosed) _events.add(e);
  }

  // ---- login ---------------------------------------------------------

  /// Signs a staff member in by PIN. Five wrong PINs in a minute lock
  /// logins for a minute, so a PIN cannot be guessed at the counter or from
  /// a phone.
  Future<LocalHubApi> loginWithPin(
    String pin, {
    String? deviceId,
    String? staffId,
  }) async {
    _failures.removeWhere((t) => now.difference(t) > lockout);
    if (_failures.length >= maxPinFailures) {
      throw HubException(
        'Too many wrong PINs. Wait a minute and try again.',
        code: 'locked',
      );
    }
    // A phone paired to a person only lets that person in.
    final device = deviceId == null ? null : await access.getDevice(deviceId);
    StaffData? staff;
    if (device?.staffId != null) {
      final owner = await access.getStaff(device!.staffId!);
      if (owner != null && owner.active && access.pinMatches(owner, pin)) {
        staff = owner;
      }
    } else {
      var matches = await access.findAllByPin(pin);
      if (staffId != null) {
        matches = matches.where((s) => s.id == staffId).toList();
      }
      if (matches.length > 1) {
        // Right PIN, shared by several people: ask who they are.
        throw HubChoiceException([
          for (final m in matches) (id: m.id, name: m.name, role: m.role),
        ]);
      }
      staff = matches.isEmpty ? null : matches.first;
    }
    if (staff == null) {
      _failures.add(now);
      throw HubException('Wrong PIN', code: 'unauthorized');
    }
    _failures.clear();
    final token = _randomToken();
    _sessions[token] = StaffSession(
      token,
      staff.id,
      now.add(sessionLength),
      deviceId: deviceId,
    );
    await db.audit('login', actor: staff.id);
    return LocalHubApi(this, staff, token);
  }

  /// The API for an existing session token, or null if it is unknown,
  /// expired, or its owner was switched off.
  Future<LocalHubApi?> apiForSession(String token) async {
    final s = _sessions[token];
    if (s == null) return null;
    if (now.isAfter(s.expiresAt)) {
      _sessions.remove(token);
      return null;
    }
    final staff = await access.getStaff(s.staffId);
    if (staff == null || !staff.active) {
      _sessions.remove(token);
      return null;
    }
    return LocalHubApi(this, staff, token);
  }

  void logout(String token) => _sessions.remove(token);

  // ---- pairing -------------------------------------------------------

  /// A short-lived one-time code shown as a QR code on the counter.
  /// With [staffId], the phone that uses it belongs to that person.
  String createPairingCode({String? staffId}) {
    final code = (100000 + _rng.nextInt(900000)).toString();
    _pairingCodes[code] = (
      expiry: now.add(const Duration(minutes: 10)),
      staffId: staffId,
    );
    return code;
  }

  /// Exchanges a pairing code for a device token. The code works once.
  Future<({String deviceId, String token, String? staffName})> pairDevice(
    String code,
    String deviceName,
  ) async {
    final entry = _pairingCodes.remove(code);
    if (entry == null || now.isAfter(entry.expiry)) {
      throw HubException(
        'That pairing code is wrong or expired',
        code: 'unauthorized',
      );
    }
    final staff = entry.staffId == null
        ? null
        : await access.getStaff(entry.staffId!);
    if (entry.staffId != null && (staff == null || !staff.active)) {
      throw HubException('That staff member is switched off or removed');
    }
    final r = await access.pairDevice(
      staff != null
          ? "${staff.name}'s phone"
          : (deviceName.trim().isEmpty ? 'Phone' : deviceName),
      staffId: staff?.id,
    );
    return (deviceId: r.device.id, token: r.token, staffName: staff?.name);
  }

  static String _randomToken() => List.generate(
    24,
    (_) => _rng.nextInt(256),
  ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  // ---- lifecycle -----------------------------------------------------

  Future<void> close() async {
    printWorker.stop();
    await _events.close();
    await db.close();
  }

  /// The permissions of a role as strings, for clients.
  static List<String> permissionNames(Role r) => [
    for (final p in r.permissions) p.name,
  ];
}
