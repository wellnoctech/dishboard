import 'package:dishboard_data/dishboard_data.dart';
import 'package:test/test.dart';

void main() {
  late HubDatabase db;
  setUp(() => db = HubDatabase.memory());
  tearDown(() => db.close());

  test('counters are gap-free and independent per scope', () async {
    expect(await db.nextCounter('invoice:26-27'), 1);
    expect(await db.nextCounter('invoice:26-27'), 2);
    expect(await db.nextCounter('invoice:27-28'), 1);
    expect(await db.nextCounter('kot:2027-01-10'), 1);
  });

  test('a rolled back transaction leaves no hole in a counter', () async {
    await db.nextCounter('invoice:26-27');
    await expectLater(
      db.transaction(() async {
        await db.nextCounter('invoice:26-27');
        throw StateError('crash while billing');
      }),
      throwsStateError,
    );
    expect(await db.nextCounter('invoice:26-27'), 2);
  });

  test('track and audit write rows', () async {
    await db.track('orders', 'o1', 'upsert', {'a': 1});
    await db.audit('test', actor: 's1');
    expect(await db.select(db.syncOutbox).get(), hasLength(1));
    expect(await db.select(db.auditLog).get(), hasLength(1));
  });
}
