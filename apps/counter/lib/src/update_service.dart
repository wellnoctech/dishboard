import 'dart:io';

import 'package:dishboard_updater/dishboard_updater.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import 'runtime.dart';
import 'update_defaults.dart';

/// The version this app was built as.
final appVersionProvider = FutureProvider<AppVersion>((ref) async {
  final info = await PackageInfo.fromPlatform();
  return AppVersion.parse(info.version);
});

/// Checking for, downloading and installing counter updates.
class UpdateService {
  UpdateService(this.rt, {required this.current, List<Uri>? urls, this.client})
    : _urls = urls ?? defaultUpdateManifestUrls;

  final CounterRuntime rt;
  final AppVersion current;
  final List<Uri> _urls;
  final http.Client? client;

  Future<({AvailableUpdate? update, String? error})> check() async {
    final c = UpdateChecker(urls: _urls, current: current, client: client);
    final u = await c.check();
    return (update: u, error: c.lastError);
  }

  /// Reasons the counter must not restart right now. Empty means it is safe.
  Future<List<String>> installBlockers() async {
    final out = <String>[];
    final open = await rt.hub.orders.activeOrders();
    if (open.isNotEmpty) {
      out.add(
        '${open.length} order${open.length == 1 ? ' is' : 's are'} still '
        'open. Finish or pay them first.',
      );
    }
    final jobs = await (rt.hub.db.select(
      rt.hub.db.printJobs,
    )..where((t) => t.status.equals('pending'))).get();
    if (jobs.isNotEmpty) {
      out.add('${jobs.length} slip(s) are still waiting to print.');
    }
    return out;
  }

  /// Downloads and verifies the installer. Throws [UpdateException].
  Future<File> download(
    AvailableUpdate u, {
    void Function(double?)? onProgress,
  }) => UpdateDownloader(client: client).download(
    u.manifest,
    Directory('${rt.dataDir.path}/updates'),
    onProgress: onProgress,
  );

  /// Backs up the database, starts the installer silently and quits so it
  /// can replace the files. The installer restarts DishBoard afterwards.
  Future<void> install(File installer) async {
    if (!Platform.isWindows) {
      throw UpdateException('Automatic install is only for Windows.');
    }
    await rt.backupNow();
    await Process.start(installer.path, const [
      '/VERYSILENT',
      '/SUPPRESSMSGBOXES',
      '/NORESTART',
      '/CLOSEAPPLICATIONS',
    ], mode: ProcessStartMode.detached);
    await rt.stop();
    exit(0);
  }
}

final updateServiceProvider = FutureProvider<UpdateService>((ref) async {
  final rt = await ref.watch(runtimeProvider.future);
  final v = await ref.watch(appVersionProvider.future);
  return UpdateService(rt, current: v);
});

/// The newest release found by the last check, or null. Checked once when
/// the app opens and again from the updates screen.
final availableUpdateProvider = FutureProvider<AvailableUpdate?>((ref) async {
  try {
    final s = await ref.watch(updateServiceProvider.future);
    return (await s.check()).update;
  } on Object {
    return null;
  }
});
