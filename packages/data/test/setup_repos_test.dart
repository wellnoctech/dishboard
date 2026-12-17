import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:test/test.dart';

void main() {
  late HubDatabase db;
  late CatalogRepo catalog;
  late AccessRepo access;
  late CustomerRepo customers;
  late SettingsRepo settings;

  setUp(() {
    db = HubDatabase.memory();
    catalog = CatalogRepo(db);
    access = AccessRepo(db);
    customers = CustomerRepo(db);
    settings = SettingsRepo(db);
  });
  tearDown(() => db.close());

  group('menu', () {
    test('adds, lists and soft deletes categories and items', () async {
      final cat = await catalog.addCategory('Biryani', sortOrder: 1);
      final item = await catalog.addItem(
        categoryId: cat.id,
        name: 'Chicken Biryani',
        pricePaise: 18000,
      );
      expect(await catalog.items(categoryId: cat.id), hasLength(1));
      await catalog.deleteItem(item.id);
      expect(await catalog.items(categoryId: cat.id), isEmpty);
      expect(await catalog.getItem(item.id), isNull);
    });

    test('hides inactive items from sell screen but not from admin', () async {
      final cat = await catalog.addCategory('Tea');
      final item = await catalog.addItem(
        categoryId: cat.id,
        name: 'Chai',
        pricePaise: 1000,
      );
      await catalog.updateItem(item.id, active: false);
      expect(await catalog.items(), isEmpty);
      expect(await catalog.items(includeInactive: true), hasLength(1));
    });

    test('searches by name, local name and code', () async {
      final cat = await catalog.addCategory('Tea');
      await catalog.addItem(
        categoryId: cat.id,
        name: 'Sulaimani',
        localName: 'സുലൈമാനി',
        code: '12',
        pricePaise: 1500,
      );
      expect(await catalog.items(search: 'sulai'), hasLength(1));
      expect(await catalog.items(search: 'സുലൈ'), hasLength(1));
      expect(await catalog.items(search: '12'), hasLength(1));
      expect(await catalog.items(search: 'zzz'), isEmpty);
    });

    test('rejects negative prices', () async {
      final cat = await catalog.addCategory('X');
      expect(
        () => catalog.addItem(categoryId: cat.id, name: 'a', pricePaise: -1),
        throwsArgumentError,
      );
    });

    test('price category overrides the base price', () async {
      final cat = await catalog.addCategory('Mains');
      final item = await catalog.addItem(
        categoryId: cat.id,
        name: 'Meals',
        pricePaise: 10000,
      );
      final ac = await catalog.addPriceCategory('AC');
      expect(await catalog.effectivePrice(item, ac.id), 10000);
      await catalog.setItemPrice(item.id, ac.id, 12000);
      expect(await catalog.effectivePrice(item, ac.id), 12000);
      await catalog.setItemPrice(item.id, ac.id, 13000);
      expect(await catalog.effectivePrice(item, ac.id), 13000);
      expect(await catalog.effectivePrice(item, null), 10000);
    });

    test('every change is queued for sync', () async {
      final cat = await catalog.addCategory('A');
      await catalog.updateCategory(cat.id, name: 'B');
      await catalog.deleteCategory(cat.id);
      final out = await db.select(db.syncOutbox).get();
      expect(out.map((o) => o.op), ['upsert', 'upsert', 'delete']);
    });
  });

  group('floors and tables', () {
    test('tables belong to floors and names are unique per floor', () async {
      final f = await catalog.addFloor('AC');
      await catalog.addTable(f.id, 'T1');
      expect(() => catalog.addTable(f.id, 'T1'), throwsStateError);
      final g = await catalog.addFloor('Non AC');
      await catalog.addTable(g.id, 'T1');
      expect(await catalog.tables(floorId: f.id), hasLength(1));
      expect(await catalog.tables(), hasLength(2));
    });

    test('table inherits the price category of its floor', () async {
      final ac = await catalog.addPriceCategory('AC');
      final f = await catalog.addFloor('AC Hall', priceCategoryId: ac.id);
      final t = await catalog.addTable(f.id, 'A1');
      expect(await catalog.priceCategoryOfTable(t.id), ac.id);
    });
  });

  group('printers', () {
    test('validates purpose', () async {
      expect(
        () => catalog.addPrinter(name: 'x', host: '1.2.3.4', purpose: 'oven'),
        throwsArgumentError,
      );
      final p = await catalog.addPrinter(
        name: 'Kitchen',
        host: '192.168.1.50',
        purpose: 'kitchen',
      );
      expect(p.port, 9100);
      expect(await catalog.printers(purpose: 'kitchen'), hasLength(1));
      expect(await catalog.printers(purpose: 'bill'), isEmpty);
    });
  });

  group('staff', () {
    test('PIN login finds the right person', () async {
      final a = await access.addStaff(
        name: 'Anas',
        role: Role.waiter,
        pin: '1234',
      );
      await access.addStaff(name: 'Sana', role: Role.cashier, pin: '4321');
      expect((await access.findByPin('1234'))!.id, a.id);
      expect(await access.findByPin('9999'), isNull);
    });

    test('PIN is stored hashed; only the hash is uploaded', () async {
      final a = await access.addStaff(
        name: 'Anas',
        role: Role.waiter,
        pin: '1234',
      );
      expect(a.pinHash, isNot(contains('1234')));
      final out = await db.select(db.syncOutbox).get();
      expect(out.single.payload.contains('pinHash'), isTrue);
      expect(out.single.payload.contains('1234'), isFalse);
    });

    test('rejects weak PINs but lets people share a PIN', () async {
      expect(
        () => access.addStaff(name: 'a', role: Role.waiter, pin: '12'),
        throwsArgumentError,
      );
      expect(
        () => access.addStaff(name: 'a', role: Role.waiter, pin: 'abcd'),
        throwsArgumentError,
      );
      final a = await access.addStaff(
        name: 'a',
        role: Role.waiter,
        pin: '1111',
      );
      final b = await access.addStaff(
        name: 'b',
        role: Role.waiter,
        pin: '1111',
      );
      expect((await access.findAllByPin('1111')).map((s) => s.id).toSet(), {
        a.id,
        b.id,
      });
      // changing to a PIN someone else has is fine too
      final c = await access.addStaff(
        name: 'c',
        role: Role.waiter,
        pin: '2222',
      );
      await access.changePin(c.id, '1111');
      expect(await access.findAllByPin('1111'), hasLength(3));
    });

    test('inactive staff cannot log in', () async {
      final a = await access.addStaff(
        name: 'Anas',
        role: Role.waiter,
        pin: '1234',
      );
      await access.updateStaff(a.id, active: false);
      expect(await access.findByPin('1234'), isNull);
    });

    test(
      'deleting staff removes them, frees the PIN, drops their phone',
      () async {
        final boss = await access.addStaff(
          name: 'Boss',
          role: Role.owner,
          pin: '1000',
        );
        final a = await access.addStaff(
          name: 'Anas',
          role: Role.waiter,
          pin: '1234',
        );
        final phone = await access.pairDevice('Phone', staffId: a.id);
        await access.deleteStaff(a.id, actor: boss.id);

        expect(await access.getStaff(a.id), isNull);
        expect(await access.findByPin('1234'), isNull);
        expect(await access.authenticateDevice(phone.token), isNull);
        expect(
          (await access.listStaff(includeInactive: true)).map((s) => s.id),
          [boss.id],
        );
        // the PIN can be given to someone new
        await access.addStaff(name: 'Sana', role: Role.waiter, pin: '1234');
        final out = await db.select(db.syncOutbox).get();
        expect(out.any((o) => o.op == 'delete' && o.rowId == a.id), isTrue);
      },
    );

    test('cannot delete yourself or the last owner', () async {
      final boss = await access.addStaff(
        name: 'Boss',
        role: Role.owner,
        pin: '1000',
      );
      final other = await access.addStaff(
        name: 'Other',
        role: Role.owner,
        pin: '2000',
      );
      expect(
        () => access.deleteStaff(boss.id, actor: boss.id),
        throwsStateError,
      );
      await access.deleteStaff(other.id, actor: boss.id); // not the last owner
      expect(
        () => access.deleteStaff(boss.id, actor: 'someone-else'),
        throwsStateError,
      );
    });

    test('changing a PIN replaces the old one', () async {
      final a = await access.addStaff(
        name: 'Anas',
        role: Role.waiter,
        pin: '1234',
      );
      await access.changePin(a.id, '5678');
      expect(await access.findByPin('1234'), isNull);
      expect((await access.findByPin('5678'))!.id, a.id);
    });
  });

  group('devices', () {
    test('a paired device authenticates until revoked', () async {
      final p = await access.pairDevice('Waiter phone 1');
      expect((await access.authenticateDevice(p.token))!.id, p.device.id);
      expect(await access.authenticateDevice('nope'), isNull);
      await access.revokeDevice(p.device.id);
      expect(await access.authenticateDevice(p.token), isNull);
    });

    test('token is stored only as a hash', () async {
      final p = await access.pairDevice('Phone');
      expect(p.device.tokenHash, isNot(p.token));
    });
  });

  group('customers', () {
    test('normalises Indian phone numbers and blocks duplicates', () async {
      await customers.add(name: 'Rahim', phone: '+91 98470 12345');
      expect((await customers.findByPhone('09847012345'))!.name, 'Rahim');
      expect(
        () => customers.add(name: 'Other', phone: '9847012345'),
        throwsStateError,
      );
    });

    test('search by name or phone', () async {
      await customers.add(name: 'Rahim', phone: '9847012345');
      await customers.add(name: 'Salim', phone: '9446000000');
      expect(await customers.search('ahi'), hasLength(1));
      expect(await customers.search('9446'), hasLength(1));
      expect(await customers.search(''), hasLength(2));
    });

    test('stats are zero for a new customer', () async {
      final c = await customers.add(name: 'New');
      final s = await customers.stats(c.id);
      expect(s.visits, 0);
      expect(s.totalPaise, 0);
      expect(s.lastVisit, isNull);
    });
  });

  group('settings', () {
    test('defaults, then saved values round trip', () async {
      expect((await settings.load()).taxMode, TaxMode.none);
      await settings.save(
        const AppSettings(
          restaurantName: 'Meelad Restaurant',
          addressLines: ['Kasaragod', 'Kerala'],
          taxMode: TaxMode.inclusive,
          serviceChargeBp: 500,
          gstin: '32ABCDE1234F1Z5',
        ),
      );
      final s = await settings.load();
      expect(s.restaurantName, 'Meelad Restaurant');
      expect(s.addressLines, ['Kasaragod', 'Kerala']);
      expect(s.taxMode, TaxMode.inclusive);
      expect(s.charges, hasLength(1));
    });
  });
}
