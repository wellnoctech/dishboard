import 'dart:async';
import 'dart:io';

import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_hub/dishboard_hub.dart';
import 'package:dishboard_hub_protocol/discovery.dart';
import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:dishboard_sync/dishboard_sync.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'cloud_defaults.dart';

/// A signed-in cloud account and the businesses it owns.
class CloudLogin {
  const CloudLogin({
    required this.email,
    required this.password,
    required this.token,
    required this.restaurants,
  });
  final String email;
  final String password;
  final String token;
  final List<CloudRestaurant> restaurants;
}

/// Everything that runs behind the counter screens: the database, the hub
/// server phones connect to, discovery, the print queue, cloud sync and the
/// daily backup.
class CounterRuntime {
  CounterRuntime._(this.hub, this.server, this.discovery, this.dataDir);

  final Hub hub;
  final HubServer server;
  final DiscoveryResponder? discovery;
  final Directory dataDir;
  SyncWorker? sync;
  Timer? _backupTimer;

  int get port => server.port;

  /// Starts everything. [dir] and [port] can be overridden for tests.
  static Future<CounterRuntime> start({Directory? dir, int? port}) async {
    final dataDir = dir ?? await _defaultDir();
    dataDir.createSync(recursive: true);
    final db = HubDatabase.file(File('${dataDir.path}/dishboard.sqlite'));
    final settings = await SettingsRepo(db).load();
    final hub = Hub(db: db, hubName: settings.restaurantName);

    HubServer server;
    try {
      server = await HubServer.start(hub, port: port ?? defaultHubPort);
    } on SocketException {
      server = await HubServer.start(hub, port: 0);
    }
    DiscoveryResponder? discovery;
    try {
      discovery = await DiscoveryResponder.start(
        hubName: settings.restaurantName,
        hubPort: server.port,
      );
    } on Object {
      discovery = null; // phones can still pair by QR code
    }

    final rt = CounterRuntime._(hub, server, discovery, dataDir);
    // Empty orders left over from before (a crash, a phone that vanished).
    await hub.orders.discardEmptyOrders();
    // Older versions kept PIN hashes out of the cloud copy; send them once so
    // a restore on another computer brings every PIN back.
    if (await hub.settings.getRaw('sync.pinHashV1') != '1') {
      await hub.access.resyncAllStaff();
      await hub.settings.setRaw('sync.pinHashV1', '1');
    }
    hub.printWorker.start();
    await rt.configureSync();
    rt._backupTimer = Timer.periodic(
      const Duration(hours: 6),
      (_) => rt.backupNow(),
    );
    unawaited(rt.backupNow());
    return rt;
  }

  static Future<Directory> _defaultDir() async {
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}/DishBoard');
  }

  /// Daily backup next to the database, keeping two weeks.
  Future<File> backupNow() =>
      BackupService(hub.db).dailyBackup(Directory('${dataDir.path}/backups'));

  static const cloudKeys = [
    'cloud.email',
    'cloud.password',
    'cloud.restaurantId',
  ];

  /// Why cloud copy is not running or failing, for the Cloud screen.
  String? cloudError;

  /// Starts or stops cloud sync from the saved cloud settings. Only the
  /// owner's email and password are needed; the rest has defaults and the
  /// restaurant is created in the cloud on first use.
  Future<void> configureSync() async {
    sync?.stop();
    sync = null;
    cloudError = null;
    final s = hub.settings;
    final email = await s.getRaw('cloud.email') ?? '';
    final password = await s.getRaw('cloud.password') ?? '';
    if (email.isEmpty || password.isEmpty) return;
    final url = _orDefault(await s.getRaw('cloud.url'), defaultCloudUrl);
    final key = _orDefault(await s.getRaw('cloud.anonKey'), defaultCloudKey);
    final auth = SupabaseAuth(
      url: url,
      anonKey: key,
      email: email,
      password: password,
    );
    var restaurantId = await s.getRaw('cloud.restaurantId') ?? '';
    if (restaurantId.isEmpty) {
      try {
        restaurantId = await registerRestaurant(
          url: url,
          anonKey: key,
          auth: auth,
          name: (await s.load()).restaurantName,
        );
        await s.setRaw('cloud.restaurantId', restaurantId);
      } on Object catch (e) {
        cloudError = '$e';
        return;
      }
    }
    final worker = SyncWorker(
      db: hub.db,
      sink: SupabaseSink(
        url: url,
        anonKey: key,
        restaurantId: restaurantId,
        auth: auth,
      ),
    );
    worker.start();
    sync = worker;
  }

  static String _orDefault(String? v, String d) =>
      (v == null || v.trim().isEmpty) ? d : v.trim();

  /// Takes this computer off the current business: stops everything and moves
  /// the database aside into `archive/`. Nothing is deleted, so the data can
  /// be put back by hand if this was a mistake.
  Future<File?> archiveAndReset() async {
    await stop();
    final db = File('${dataDir.path}/dishboard.sqlite');
    if (!db.existsSync()) return null;
    final archive = Directory('${dataDir.path}/archive')
      ..createSync(recursive: true);
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    final moved = await db.rename('${archive.path}/dishboard-$stamp.sqlite');
    for (final ext in const ['-wal', '-shm']) {
      final f = File('${db.path}$ext');
      if (f.existsSync()) await f.delete();
    }
    return moved;
  }

  /// Checks (or creates) a cloud account without saving anything.
  /// Returns a message to show the owner, or null when it worked.
  static Future<String?> verifyCloudAccount(
    String email,
    String password, {
    required bool create,
    http.Client? client,
  }) async {
    final accounts = CloudAccounts(
      url: defaultCloudUrl,
      anonKey: defaultCloudKey,
      client: client,
    );
    try {
      if (create) {
        await accounts.signUp(email, password);
      } else {
        await accounts.signIn(email, password);
      }
      return null;
    } on CloudException catch (e) {
      return e.message;
    }
  }

  /// Signs in (or creates the account) and lists the businesses on it.
  /// Throws [CloudException] with a message fit for the owner.
  static Future<CloudLogin> cloudSignIn(
    String email,
    String password, {
    required bool create,
    http.Client? client,
  }) async {
    final accounts = CloudAccounts(
      url: defaultCloudUrl,
      anonKey: defaultCloudKey,
      client: client,
    );
    email = email.trim();
    if (create) await accounts.signUp(email, password);
    final token = await accounts.signInForToken(email, password);
    return CloudLogin(
      email: email,
      password: password,
      token: token,
      restaurants: create ? const [] : await accounts.restaurants(token),
    );
  }

  /// Whether this computer already holds a business.
  Future<bool> hasBusiness() async =>
      (await hub.access.listStaff(includeInactive: true)).isNotEmpty;

  /// Brings [restaurant] from the cloud onto this (empty) computer: menu,
  /// tables, staff and PINs, customers, every past order and invoice. Never
  /// overwrites a business already here. Phones must be paired again.
  Future<RestoreResult> restoreFromCloud(
    CloudLogin login,
    CloudRestaurant restaurant, {
    http.Client? client,
  }) async {
    if (await hasBusiness()) {
      throw StateError('This computer already has a business set up');
    }
    final accounts = CloudAccounts(
      url: defaultCloudUrl,
      anonKey: defaultCloudKey,
      client: client,
    );
    final records = await accounts.fetchRecords(login.token, restaurant.id);
    if (records.isEmpty) {
      throw CloudException(
        '${restaurant.name} has no saved data in the cloud yet. '
        'Set it up from scratch instead.',
      );
    }
    final result = await restoreFromRecords(hub.db, records);
    await saveCloudLogin(
      login.email,
      login.password,
      restaurantId: restaurant.id,
    );
    return result;
  }

  /// Saves the cloud login and starts uploading. Returns a message when the
  /// restaurant could not be registered in the cloud. With [restaurantId] the
  /// business is already known and nothing is registered by name.
  Future<String?> saveCloudLogin(
    String email,
    String password, {
    String restaurantId = '',
  }) async {
    await hub.settings.setRaw('cloud.email', email.trim());
    await hub.settings.setRaw('cloud.password', password);
    await hub.settings.setRaw('cloud.restaurantId', restaurantId);
    await configureSync();
    return cloudError;
  }

  /// Forgets the cloud login and stops uploading. Local data is untouched.
  Future<void> signOutOfCloud() async {
    sync?.stop();
    sync = null;
    cloudError = null;
    for (final k in cloudKeys) {
      await hub.settings.setRaw(k, '');
    }
  }

  /// A LAN address phones can reach, preferring ordinary home/office ranges.
  Future<String?> lanAddress() async {
    final all = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
    final addrs = [for (final i in all) ...i.addresses.map((a) => a.address)];
    for (final prefix in ['192.168.', '10.', '172.']) {
      final hit = addrs.where((a) => a.startsWith(prefix)).firstOrNull;
      if (hit != null) return hit;
    }
    return addrs.firstOrNull;
  }

  bool _stopped = false;

  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    _backupTimer?.cancel();
    sync?.stop();
    discovery?.stop();
    await server.stop();
    await hub.close();
  }
}

final runtimeProvider = FutureProvider<CounterRuntime>((ref) async {
  final rt = await CounterRuntime.start();
  ref.onDispose(rt.stop);
  return rt;
});

/// The person signed in at the counter.
class SessionNotifier extends Notifier<LocalHubApi?> {
  @override
  LocalHubApi? build() => null;
  void signIn(LocalHubApi api) => state = api;
  void clear() => state = null;

  void signOut() {
    final s = state;
    if (s != null) {
      ref.read(runtimeProvider).value?.hub.logout(s.session.token);
    }
    state = null;
  }
}

final sessionProvider = NotifierProvider<SessionNotifier, LocalHubApi?>(
  SessionNotifier.new,
);

/// Convenience for screens that need the whole hub, not just the order API.
final hubProvider = Provider<Hub>(
  (ref) => ref.watch(runtimeProvider).requireValue.hub,
);

/// Pairing details for the QR code.
final class PairingInfo {
  const PairingInfo(this.payload);
  final PairingPayload payload;
}
