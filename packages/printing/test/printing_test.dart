import 'dart:convert';

import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_printing/dishboard_printing.dart';
import 'package:test/test.dart';

class FakeTransport implements PrinterTransport {
  final sent = <(String, List<int>)>[];
  final failing = <String>{};
  @override
  Future<void> send(String host, int port, List<int> bytes) async {
    if (failing.contains(host)) throw Exception('connection refused');
    sent.add((host, bytes));
  }
}

String ascii(List<int> b) =>
    String.fromCharCodes(b.where((x) => x >= 0x20 && x < 0x7f || x == 10));

void main() {
  group('EscPos', () {
    test('starts with initialise and ends a cut', () {
      final b =
          (EscPos()
                ..line('hi')
                ..cut())
              .bytes;
      expect(b.sublist(0, 2), [0x1b, 0x40]);
      expect(b.sublist(b.length - 4), [0x1d, 0x56, 0x42, 0]);
    });

    test('row pads to the paper width', () {
      final b = (EscPos(charsPerLine: 20)..row('Tea', '15.00')).bytes;
      final text = utf8.decode(b.sublist(2));
      expect(text.trimRight().length, 20);
      expect(text, startsWith('Tea'));
      expect(text.trimRight(), endsWith('15.00'));
    });

    test('long left text is trimmed, not wrapped', () {
      final b = (EscPos(
        charsPerLine: 20,
      )..row('Very long item name here', '1.00')).bytes;
      expect(utf8.decode(b.sublist(2)).trimRight().length, 20);
    });

    test('non ASCII characters become question marks', () {
      expect(EscPos.latin('Tea ₹5 ചായ'), 'Tea ?5 ???'.codeUnits);
    });

    test('raster checks the data size', () {
      expect(
        () => EscPos().raster(widthPx: 8, heightPx: 2, bits: [0]),
        throwsArgumentError,
      );
      final b = (EscPos()..raster(widthPx: 8, heightPx: 1, bits: [0xff])).bytes;
      expect(b.sublist(2, 5), [0x1d, 0x76, 0x30]);
    });

    test('wrapText breaks at spaces and splits long words', () {
      expect(wrapText('aaa bbb ccc', 7), ['aaa bbb', 'ccc']);
      expect(wrapText('abcdefghij', 4), ['abcd', 'efgh', 'ij']);
    });
  });

  group('print queue', () {
    late HubDatabase db;
    late DateTime now;
    late FakeTransport transport;
    late PrintWorker worker;
    late OrderRepo orders;
    late CatalogRepo catalog;
    late String table, item;

    setUp(() async {
      now = DateTime.utc(2027, 1, 10, 6, 30);
      db = HubDatabase.memory(clock: () => now);
      transport = FakeTransport();
      worker = PrintWorker(db: db, transport: transport);
      catalog = CatalogRepo(db);
      orders = OrderRepo(db, catalog, SettingsRepo(db));
      await SettingsRepo(db).save(
        const AppSettings(
          restaurantName: 'Meelad Restaurant',
          addressLines: ['Kasaragod'],
          upiId: 'meelad@upi',
        ),
      );
      final floor = await catalog.addFloor('Hall');
      table = (await catalog.addTable(floor.id, 'T4')).id;
      await catalog.addPrinter(name: 'K', host: 'kitchen', purpose: 'kitchen');
      await catalog.addPrinter(name: 'B', host: 'bill', purpose: 'bill');
      final cat = await catalog.addCategory('Mains');
      item = (await catalog.addItem(
        categoryId: cat.id,
        name: 'Chicken Biryani',
        pricePaise: 18000,
      )).id;
    });
    tearDown(() => db.close());

    Future<Order> sentOrder() async {
      final o = await orders.openOrder(tableId: table);
      await orders.addItem(o.id, item, quantity: 2, note: 'less spicy');
      await orders.sendKot(o.id);
      return o;
    }

    test('prints a KOT with table, quantity and note', () async {
      await sentOrder();
      expect(await worker.runOnce(), 1);
      final text = ascii(transport.sent.single.$2);
      expect(transport.sent.single.$1, 'kitchen');
      expect(text, contains('KOT 1'));
      expect(text, contains('Table T4'));
      expect(text, contains('2 x Chicken Biryani'));
      expect(text, contains('less spicy'));
      expect(await worker.pendingCount(), 0);
    });

    test('prints the bill with totals and invoice number', () async {
      final o = await sentOrder();
      await orders.bill(o.id);
      await worker.runOnce();
      final bill = transport.sent.firstWhere((s) => s.$1 == 'bill');
      final text = ascii(bill.$2);
      expect(text, contains('Meelad Restaurant'));
      expect(text, contains('INV/26-27/000001'));
      expect(text, contains('360.00'));
      expect(text, contains('TOTAL'));
      expect(text, contains('upi://pay?pa=meelad@upi'));
      expect(text, isNot(contains('am='))); // the customer enters the amount
    });

    test('a waiter bill is marked and does not bill the order', () async {
      final o = await sentOrder();
      await orders.printWaiterBill(o.id, printedBy: 'Anas');
      await worker.runOnce();
      final slip = transport.sent.firstWhere((s) => s.$1 == 'bill');
      final text = ascii(slip.$2);
      expect(text, contains('Waiter bill - Anas')); // small note at the end
      expect(text, isNot(contains('WAITER BILL')));
      expect(text, isNot(contains('final bill')));
      expect(text, contains('360.00'));
      expect(text, isNot(contains('INV/')));
      final after = (await orders.getOrder(o.id))!;
      expect(after.status, 'open');
      expect(after.invoiceNo, isNull);
      // The real bill still gets the first invoice number afterwards.
      expect((await orders.bill(o.id)).invoiceNo, 'INV/26-27/000001');
    });

    test('a printer that is off keeps the job and retries later', () async {
      await sentOrder();
      transport.failing.add('kitchen');
      expect(await worker.runOnce(), 0);
      var job = (await db.select(db.printJobs).get()).single;
      expect(job.status, 'pending');
      expect(job.attempts, 1);
      expect(job.lastError, contains('connection refused'));

      // too early: still backing off
      expect(await worker.runOnce(), 0);
      expect((await db.select(db.printJobs).get()).single.attempts, 1);

      // printer comes back and the delay has passed
      transport.failing.clear();
      now = now.add(const Duration(seconds: 3));
      expect(await worker.runOnce(), 1);
      job = (await db.select(db.printJobs).get()).single;
      expect(job.status, 'printed');
      expect(transport.sent, hasLength(1));
    });

    test('a printed job is never printed again', () async {
      await sentOrder();
      await worker.runOnce();
      await worker.runOnce();
      expect(transport.sent, hasLength(1));
    });

    test('gives up after the maximum attempts, and can be retried', () async {
      final w = PrintWorker(
        db: db,
        transport: transport,
        maxAttempts: 2,
        baseDelay: Duration.zero,
      );
      await sentOrder();
      transport.failing.add('kitchen');
      await w.runOnce();
      await w.runOnce();
      final failed = await w.failedJobs();
      expect(failed, hasLength(1));
      transport.failing.clear();
      await w.runOnce();
      expect(transport.sent, isEmpty); // failed jobs are not retried alone
      await w.retry(failed.single.id);
      expect(await w.runOnce(), 1);
    });

    test('slips for one printer stay in order when it is down', () async {
      final w = PrintWorker(
        db: db,
        transport: transport,
        baseDelay: Duration.zero,
      );
      final a = await sentOrder();
      final b = await orders.openOrder(tableId: table);
      await orders.addItem(b.id, item);
      await orders.sendKot(b.id);
      transport.failing.add('kitchen');
      await w.runOnce();
      // only the first job was attempted
      final jobs = await db.select(db.printJobs).get();
      expect(jobs.where((j) => j.attempts > 0), hasLength(1));
      transport.failing.clear();
      await w.runOnce();
      await w.runOnce();
      expect(ascii(transport.sent[0].$2), contains('KOT 1'));
      expect(ascii(transport.sent[1].$2), contains('KOT 2'));
      expect(a.id, isNotEmpty);
    });

    test('another printer is not held up by a broken one', () async {
      final o = await sentOrder();
      await orders.bill(o.id);
      transport.failing.add('kitchen');
      await worker.runOnce();
      expect(transport.sent.map((s) => s.$1), ['bill']);
    });

    test('a switched-off printer fails with a clear message', () async {
      final k = (await catalog.printers(purpose: 'kitchen')).single;
      await sentOrder();
      await catalog.updatePrinter(k.id, active: false);
      await worker.runOnce();
      expect(
        (await db.select(db.printJobs).get()).single.lastError,
        contains('switched off'),
      );
    });

    test('test slip prints', () async {
      final k = (await catalog.printers(purpose: 'kitchen')).single;
      await worker.queueTest(k.id);
      await worker.runOnce();
      expect(ascii(transport.sent.single.$2), contains('Test print OK'));
    });
  });
}
