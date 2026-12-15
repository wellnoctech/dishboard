import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:material_ui/material_ui.dart';

import '../format.dart';

const _methods = [
  ('cash', 'Cash', Icons.payments_outlined),
  ('upi', 'UPI', Icons.qr_code_2),
  ('card', 'Card', Icons.credit_card),
  ('other', 'Other', Icons.more_horiz),
];

class _Row {
  _Row(this.method, int paise)
    : controller = TextEditingController(text: _fmt(paise));
  String method;
  final TextEditingController controller;
  int get paise => parseRupees(controller.text);
  static String _fmt(int p) =>
      p % 100 == 0 ? '${p ~/ 100}' : (p / 100).toStringAsFixed(2);
}

/// Parses text like `180` or `180.50` into paise. Anything else is 0.
int parseRupees(String text) {
  final v = double.tryParse(text.trim());
  if (v == null || v < 0) return 0;
  return (v * 100).round();
}

/// Takes payment for a bill. Cash shows change; payments can be split across
/// methods. Returns the payments to send, which add up to the bill exactly.
///
/// When the bill has not been printed yet ([askPrint]) the dialog offers to
/// print it as part of paying, or to skip printing (the guest already has
/// one).
Future<({List<PaymentDto> payments, bool printBill})?> showPayDialog(
  BuildContext context,
  int totalPaise, {
  bool askPrint = false,
  bool printDefault = true,
}) {
  return showDialog<({List<PaymentDto> payments, bool printBill})>(
    context: context,
    builder: (_) => _PayDialog(totalPaise, askPrint, printDefault),
  );
}

class _PayDialog extends StatefulWidget {
  const _PayDialog(this.total, this.askPrint, this.printDefault);
  final int total;
  final bool askPrint;
  final bool printDefault;
  @override
  State<_PayDialog> createState() => _PayDialogState();
}

class _PayDialogState extends State<_PayDialog> {
  late final List<_Row> _rows = [_Row('cash', widget.total)];
  final _tendered = TextEditingController();
  late bool _print = widget.printDefault;

  int get _paid => _rows.fold(0, (s, r) => s + r.paise);
  int get _remaining => widget.total - _paid;
  bool get _single => _rows.length == 1;

  int get _tenderedPaise => parseRupees(_tendered.text);
  int get _change {
    if (!_single || _rows.first.method != 'cash') return 0;
    final t = _tenderedPaise;
    return t > widget.total ? t - widget.total : 0;
  }

  void _setSingle(String method) => setState(() {
    _rows.first.method = method;
    _tendered.clear();
  });

  void _split() => setState(() {
    final rest = _remaining > 0 ? _remaining : 0;
    _rows.first.controller.text = _Row._fmt(widget.total ~/ 2);
    _rows.add(_Row('upi', widget.total - widget.total ~/ 2));
    if (rest == 0) return;
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final ok = _remaining == 0 && _rows.every((r) => r.paise > 0);
    return AlertDialog(
      title: Row(
        children: [
          const Expanded(child: Text('Take payment')),
          Text(
            rupees(widget.total),
            style: t.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_single) ...[
                Wrap(
                  spacing: 8,
                  children: [
                    for (final m in _methods)
                      ChoiceChip(
                        avatar: Icon(m.$3, size: 18),
                        label: Text(m.$2),
                        selected: _rows.first.method == m.$1,
                        onSelected: (_) => _setSingle(m.$1),
                      ),
                  ],
                ),
                if (_rows.first.method == 'cash') ...[
                  const SizedBox(height: 16),
                  TextField(
                    key: const Key('cash-received'),
                    controller: _tendered,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Cash received',
                      prefixText: '₹ ',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      ActionChip(
                        label: const Text('Exact'),
                        onPressed: () => setState(
                          () => _tendered.text = _Row._fmt(widget.total),
                        ),
                      ),
                      for (final n in const [100, 200, 500, 2000])
                        if (n * 100 >= widget.total)
                          ActionChip(
                            label: Text('₹$n'),
                            onPressed: () =>
                                setState(() => _tendered.text = '$n'),
                          ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_change > 0)
                    Text(
                      'Change to return: ${rupees(_change)}',
                      key: const Key('change'),
                      style: t.textTheme.titleMedium?.copyWith(
                        color: t.colorScheme.primary,
                      ),
                    ),
                ],
              ] else ...[
                for (var i = 0; i < _rows.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        DropdownButton<String>(
                          value: _rows[i].method,
                          items: [
                            for (final m in _methods)
                              DropdownMenuItem(value: m.$1, child: Text(m.$2)),
                          ],
                          onChanged: (v) =>
                              setState(() => _rows[i].method = v!),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _rows[i].controller,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(prefixText: '₹ '),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: _rows.length > 1
                              ? () => setState(() => _rows.removeAt(i))
                              : null,
                        ),
                      ],
                    ),
                  ),
                Row(
                  children: [
                    TextButton.icon(
                      onPressed: () => setState(
                        () => _rows.add(
                          _Row('cash', _remaining > 0 ? _remaining : 0),
                        ),
                      ),
                      icon: const Icon(Icons.add),
                      label: const Text('Add method'),
                    ),
                    const Spacer(),
                    Text(
                      _remaining == 0
                          ? 'Fully covered'
                          : _remaining > 0
                          ? 'Remaining ${rupees(_remaining)}'
                          : 'Over by ${rupees(-_remaining)}',
                      key: const Key('remaining'),
                      style: TextStyle(
                        color: _remaining == 0
                            ? t.colorScheme.primary
                            : t.colorScheme.error,
                      ),
                    ),
                  ],
                ),
              ],
              if (_single)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: _split,
                    child: const Text('Split payment'),
                  ),
                ),
              if (widget.askPrint)
                CheckboxListTile(
                  key: const Key('print-bill'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _print,
                  onChanged: (v) => setState(() => _print = v ?? true),
                  title: const Text('Print the bill'),
                  subtitle: const Text('Untick if the guest already has one'),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed:
              ok &&
                  (!(_single && _rows.first.method == 'cash') ||
                      _tendered.text.isEmpty ||
                      _tenderedPaise >= widget.total)
              ? () => Navigator.pop(context, (
                  payments: [
                    for (final r in _rows) PaymentDto(r.method, r.paise),
                  ],
                  printBill: !widget.askPrint || _print,
                ))
              : null,
          child: const Text('Confirm payment'),
        ),
      ],
    );
  }
}
