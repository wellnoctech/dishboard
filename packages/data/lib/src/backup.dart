import 'dart:io';

import 'database.dart';

/// Safe copies of the hub database, taken while the app is running.
class BackupService {
  BackupService(this._db);
  final HubDatabase _db;

  /// Writes a consistent snapshot to [target]. SQLite's `VACUUM INTO` is safe
  /// to run while orders are being taken and produces a compact file.
  Future<File> backupTo(File target) async {
    if (target.existsSync()) target.deleteSync();
    target.parent.createSync(recursive: true);
    final escaped = target.path.replaceAll("'", "''");
    await _db.customStatement("VACUUM INTO '$escaped'");
    return target;
  }

  /// A dated backup in [dir], keeping only the newest [keep] files.
  Future<File> dailyBackup(Directory dir, {int keep = 14}) async {
    final stamp = _db.clock().toIso8601String().substring(0, 10);
    final file = await backupTo(File('${dir.path}/dishboard-$stamp.sqlite'));
    final old =
        dir
            .listSync()
            .whereType<File>()
            .where(
              (f) =>
                  f.path.contains('dishboard-') && f.path.endsWith('.sqlite'),
            )
            .toList()
          ..sort((a, b) => b.path.compareTo(a.path));
    for (final f in old.skip(keep)) {
      f.deleteSync();
    }
    return file;
  }
}
