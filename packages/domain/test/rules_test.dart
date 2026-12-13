import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:test/test.dart';

void main() {
  businessDateTests();
  group('invoice numbers', () {
    test('financial year runs April to March', () {
      expect(financialYearLabel(DateTime(2027, 1, 10)), '26-27');
      expect(financialYearLabel(DateTime(2027, 3, 31)), '26-27');
      expect(financialYearLabel(DateTime(2027, 4, 1)), '27-28');
      expect(financialYearLabel(DateTime(2026, 12, 31)), '26-27');
    });

    test('year start', () {
      expect(financialYearStart(DateTime(2027, 2, 1)), DateTime(2026, 4, 1));
      expect(financialYearStart(DateTime(2027, 6, 1)), DateTime(2027, 4, 1));
    });

    test('formats within 16 characters', () {
      final n = formatInvoiceNumber(
        prefix: 'meelad',
        date: DateTime(2027, 1, 10),
        sequence: 42,
      );
      expect(n, 'MEE/26-27/000042');
      expect(n.length, lessThanOrEqualTo(16));
    });

    test('strips odd characters from the prefix', () {
      expect(
        formatInvoiceNumber(
          prefix: 'a-b',
          date: DateTime(2027, 1, 1),
          sequence: 1,
        ),
        'AB/26-27/000001',
      );
    });

    test('rejects sequence below one', () {
      expect(
        () => formatInvoiceNumber(
          prefix: 'X',
          date: DateTime(2027, 1, 1),
          sequence: 0,
        ),
        throwsArgumentError,
      );
    });
  });

  group('permissions', () {
    test('owner can do everything', () {
      for (final p in Permission.values) {
        expect(Role.owner.can(p), isTrue);
      }
    });

    test('waiter takes orders but cannot settle or discount', () {
      expect(Role.waiter.can(Permission.takeOrders), isTrue);
      expect(Role.waiter.can(Permission.settleBill), isFalse);
      expect(Role.waiter.can(Permission.applyDiscount), isFalse);
    });

    test('manager cannot change settings', () {
      expect(Role.manager.can(Permission.manageSettings), isFalse);
      expect(Role.manager.can(Permission.voidBill), isTrue);
    });

    test('kitchen has no permissions', () {
      expect(Role.kitchen.permissions, isEmpty);
    });

    test('role lookup by name', () {
      expect(Role.fromName('cashier'), Role.cashier);
    });
  });

  group('order status', () {
    test('open can be billed then paid', () {
      var s = OrderStatus.open;
      s = s.moveTo(OrderStatus.billed);
      s = s.moveTo(OrderStatus.paid);
      expect(s.isFinal, isTrue);
    });

    test('billed can reopen', () {
      expect(OrderStatus.billed.canMoveTo(OrderStatus.open), isTrue);
    });

    test('paid and voided are final', () {
      expect(OrderStatus.paid.canMoveTo(OrderStatus.open), isFalse);
      expect(
        () => OrderStatus.voided.moveTo(OrderStatus.open),
        throwsStateError,
      );
    });

    test('only open orders are editable', () {
      expect(OrderStatus.open.isEditable, isTrue);
      expect(OrderStatus.billed.isEditable, isFalse);
    });

    test('item cannot go back to draft', () {
      expect(ItemStatus.sent.canMoveTo(ItemStatus.draft), isFalse);
      expect(ItemStatus.draft.canMoveTo(ItemStatus.sent), isTrue);
      expect(ItemStatus.served.canMoveTo(ItemStatus.cancelled), isFalse);
    });
  });
}

void businessDateTests() {
  group('business date', () {
    test('uses local date during the day', () {
      // 12:00 IST on 10 Jan 2027 = 06:30 UTC
      expect(businessDateFor(DateTime.utc(2027, 1, 10, 6, 30)), '2027-01-10');
    });

    test('1 am still belongs to the previous trading day', () {
      // 01:00 IST on 11 Jan = 19:30 UTC on 10 Jan
      expect(businessDateFor(DateTime.utc(2027, 1, 10, 19, 30)), '2027-01-10');
    });

    test('rolls over at the cutover hour', () {
      // 04:00 IST on 11 Jan = 22:30 UTC on 10 Jan
      expect(businessDateFor(DateTime.utc(2027, 1, 10, 22, 30)), '2027-01-11');
      expect(businessDateFor(DateTime.utc(2027, 1, 10, 22, 29)), '2027-01-10');
    });

    test('works across month and year ends', () {
      expect(
        businessDateFor(DateTime.utc(2027, 1, 1, 0, 0)),
        '2026-12-31'.replaceAll('2026-12-31', '2027-01-01'),
      );
      expect(businessDateFor(DateTime.utc(2026, 12, 31, 22, 30)), '2027-01-01');
    });
  });
}
