import 'dart:io';

import 'package:dishboard_data/dishboard_data.dart';
import 'package:drift/native.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('dishboard_backup'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('a backup opens as a database with the same data', () async {
    final db = HubDatabase.memory();
    await CatalogRepo(db).addCategory('Biryani');
    final file = await BackupService(db).backupTo(File('${dir.path}/b.sqlite'));
    await db.close();

    final copy = HubDatabase(NativeDatabase(file));
    final cats = await CatalogRepo(copy).categories();
    expect(cats.single.name, 'Biryani');
    await copy.close();
  });

  test('backing up twice to the same file replaces it', () async {
    final db = HubDatabase.memory();
    final svc = BackupService(db);
    await svc.backupTo(File('${dir.path}/b.sqlite'));
    await CatalogRepo(db).addCategory('New');
    await svc.backupTo(File('${dir.path}/b.sqlite'));
    await db.close();
    final copy = HubDatabase(NativeDatabase(File('${dir.path}/b.sqlite')));
    expect(await CatalogRepo(copy).categories(), hasLength(1));
    await copy.close();
  });

  test('daily backups keep only the newest ones', () async {
    var day = DateTime.utc(2027, 1, 1);
    final db = HubDatabase.memory(clock: () => day);
    final svc = BackupService(db);
    for (var i = 0; i < 5; i++) {
      await svc.dailyBackup(dir, keep: 3);
      day = day.add(const Duration(days: 1));
    }
    final names = dir.listSync().map((f) => f.path.split('/').last).toList()
      ..sort();
    expect(names, [
      'dishboard-2027-01-03.sqlite',
      'dishboard-2027-01-04.sqlite',
      'dishboard-2027-01-05.sqlite',
    ]);
    await db.close();
  });

  test('a file based database survives reopening with its data', () async {
    final file = File('${dir.path}/live.sqlite');
    var db = HubDatabase.file(file);
    await CatalogRepo(db).addCategory('Persisted');
    await db.close();
    db = HubDatabase.file(file);
    expect((await CatalogRepo(db).categories()).single.name, 'Persisted');
    await db.close();
  });
}
