import 'dart:async';
import 'dart:io';

import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_hub/dishboard_hub.dart';
import 'package:dishboard_hub_protocol/discovery.dart';
import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:dishboard_sync/dishboard_sync.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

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
    'cloud.url',
    'cloud.anonKey',
    'cloud.email',
    'cloud.password',
    'cloud.restaurantId',
  ];

  /// Starts or stops cloud sync from the saved cloud settings.
  Future<void> configureSync() async {
    sync?.stop();
    sync = null;
    final v = <String, String>{
      for (final k in cloudKeys) k: await hub.settings.getRaw(k) ?? '',
    };
    if (v.values.any((e) => e.isEmpty)) return;
    final auth = SupabaseAuth(
      url: v['cloud.url']!,
      anonKey: v['cloud.anonKey']!,
      email: v['cloud.email']!,
      password: v['cloud.password']!,
    );
    final worker = SyncWorker(
      db: hub.db,
      sink: SupabaseSink(
        url: v['cloud.url']!,
        anonKey: v['cloud.anonKey']!,
        restaurantId: v['cloud.restaurantId']!,
        auth: auth,
      ),
    );
    worker.start();
    sync = worker;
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

  Future<void> stop() async {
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
