import 'dart:io';

import 'package:dishboard_data/dishboard_data.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

void main() {
  test('a version 1 database gains the customer place column', () async {
    final dir = Directory.systemTemp.createTempSync('dishboard_migrate');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/old.sqlite');

    // Build today's schema, then turn it back into a version 1 database.
    final fresh = HubDatabase.file(file);
    await CustomerRepo(fresh).add(name: 'Old customer', phone: '9876543210');
    await fresh.close();
    final raw = sqlite3.open(file.path);
    raw.execute('ALTER TABLE customers DROP COLUMN place');
    raw.execute('ALTER TABLE devices DROP COLUMN staff_id');
    raw.execute('PRAGMA user_version = 1');
    raw.close();

    final upgraded = HubDatabase.file(file);
    final repo = CustomerRepo(upgraded);
    final old = (await repo.search('Old')).single;
    expect(old.place, isNull);
    await repo.update(old.id, place: 'Kasaragod');
    expect((await repo.get(old.id))!.place, 'Kasaragod');
    expect((await repo.search('kasar')).single.name, 'Old customer');
    await upgraded.close();
  });
}
