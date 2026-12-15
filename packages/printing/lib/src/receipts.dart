import 'dart:convert';

import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_domain/dishboard_domain.dart';

import 'escpos.dart';

/// Turns a queued print job into printer bytes.
abstract interface class ReceiptRenderer {
  Future<List<int>> render(PrintJob job, Printer printer, AppSettings settings);
}

/// Pure Dart renderer using the printer's built-in font. English only: other
/// scripts print as '?'. A raster renderer in the counter app handles
/// Malayalam.
class TextReceiptRenderer implements ReceiptRenderer {
  const TextReceiptRenderer();

  @override
  Future<List<int>> render(
    PrintJob job,
    Printer printer,
    AppSettings settings,
  ) async {
    final width = printer.paperWidthMm >= 80 ? 48 : 32;
    final data = jsonDecode(job.payload) as Map<String, Object?>;
    switch (job.kind) {
      case 'kot':
        return renderKot(data, width);
      case 'bill':
        return renderBill(data, settings, width);
      case 'test':
        return (EscPos(charsPerLine: width)
              ..centered('DishBoard')
              ..centered('Test print OK')
              ..line(DateTime.now().toIso8601String())
              ..cut())
            .bytes;
      default:
        throw StateError('Unknown print job kind ${job.kind}');
    }
  }

  List<int> renderKot(Map<String, Object?> d, int width) {
    final cancel = d['kind'] == 'kotCancel';
    final p = EscPos(charsPerLine: width);
    p
      ..align(TextAlign.center)
      ..bold(true)
      ..size(width: 2, height: 2)
      ..line(cancel ? 'CANCELLED' : 'KOT ${d['kotNo']}')
      ..size()
      ..bold(false)
      ..align(TextAlign.left);
    final table = d['table'];
    p
      ..bold(true)
      ..size(width: 2, height: 2)
      ..line(table != null ? 'Table $table' : _typeLabel('${d['orderType']}'))
      ..size()
      ..bold(false);
    p.row('Order #${d['orderNo']}', _hhmm('${d['time']}'));
    if (d['waiter'] != null) p.line('Waiter: ${d['waiter']}');
    p.rule();
    for (final i in (d['items'] as List).cast<Map<String, Object?>>()) {
      p
        ..bold(true)
        ..size(height: 2)
        ..line('${i['qty']} x ${i['name']}')
        ..size()
        ..bold(false);
      final note = i['note'];
      if (note != null) {
        for (final l in wrapText('** $note', width - 3)) {
          p.line('   $l');
        }
      }
    }
    p.rule();
    return (p..cut()).bytes;
  }

  List<int> renderBill(Map<String, Object?> d, AppSettings s, int width) {
    String money(int paise) => Money(paise).format(symbol: '');
    final p = EscPos(charsPerLine: width)
      ..align(TextAlign.center)
      ..bold(true)
      ..size(width: 2, height: 2);
    for (final l in wrapText(s.restaurantName, width ~/ 2)) {
      p.line(l);
    }
    p
      ..size()
      ..bold(false);
    for (final l in s.addressLines) {
      p.line(l);
    }
    if (s.phone.isNotEmpty) p.line('Ph: ${s.phone}');
    final taxed = d['taxMode'] != 'none';
    if (taxed && s.gstin.isNotEmpty) p.line('GSTIN: ${s.gstin}');
    p
      ..align(TextAlign.left)
      ..rule();
    if (d['waiterBill'] == true) {
      p
        ..align(TextAlign.center)
        ..bold(true)
        ..size(height: 2)
        ..line('WAITER BILL')
        ..size()
        ..bold(false)
        ..line('Not the final bill. Pay at the counter.')
        ..align(TextAlign.left);
      p.line(
        'Order #${d['orderNo']}'
        '${d['table'] == null ? '' : '  Table ${d['table']}'}',
      );
      if (d['printedBy'] != null) p.line('By: ${d['printedBy']}');
    }
    if (d['invoiceNo'] != null) p.line('Bill: ${d['invoiceNo']}');
    p.rule();
    p.row('Item', 'Amount');
    p.rule();
    for (final i in (d['items'] as List).cast<Map<String, Object?>>()) {
      p.line('${i['name']}');
      p.row(
        '  ${i['qty']} x ${money(i['unit'] as int)}',
        money(i['total'] as int),
      );
    }
    p.rule();
    p.row('Subtotal', money(d['subtotal'] as int));
    if ((d['discount'] as int) > 0) {
      p.row('Discount', '-${money(d['discount'] as int)}');
    }
    for (final c in (d['charges'] as List).cast<Map<String, Object?>>()) {
      p.row('${c['name']}', money(c['amount'] as int));
    }
    if (d['taxMode'] == 'exclusive') {
      for (final t in (d['taxLines'] as List).cast<Map<String, Object?>>()) {
        final pct = (t['rateBp'] as int) / 100;
        p.row('CGST ${pct / 2}%', money(t['cgst'] as int));
        p.row('SGST ${pct / 2}%', money(t['sgst'] as int));
      }
    } else if (d['taxMode'] == 'inclusive' && (d['taxTotal'] as int) > 0) {
      p.row('(incl. tax', '${money(d['taxTotal'] as int)})');
    }
    if ((d['roundOff'] as int) != 0) {
      p.row('Round off', money(d['roundOff'] as int));
    }
    p
      ..rule('=')
      ..bold(true)
      ..size(height: 2)
      ..row(
        'TOTAL',
        '${s.currencySymbol == '₹' ? 'Rs.' : s.currencySymbol}${money(d['grandTotal'] as int)}',
      )
      ..size()
      ..bold(false)
      ..rule('=');
    if (s.upiId.isNotEmpty) {
      // No amount in the code: UPI apps reject some pre-filled amounts, so
      // the customer types the amount themselves after scanning.
      p
        ..align(TextAlign.center)
        ..line('Scan to pay, enter the amount')
        ..qr(
          'upi://pay?pa=${s.upiId}&pn=${Uri.encodeComponent(s.restaurantName)}&cu=INR',
        )
        ..align(TextAlign.left);
    }
    p
      ..feed(1)
      ..centered(s.billFooter);
    return (p..cut()).bytes;
  }

  static String _typeLabel(String type) => switch (type) {
    'takeaway' => 'TAKEAWAY',
    'delivery' => 'DELIVERY',
    _ => 'DINE IN',
  };

  static String _hhmm(String iso) {
    final t = DateTime.tryParse(iso);
    if (t == null) return '';
    final l = t.toUtc().add(const Duration(minutes: 330));
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(l.hour)}:${two(l.minute)}';
  }
}
