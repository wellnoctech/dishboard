import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:material_ui/material_ui.dart';

import '../format.dart';
import 'pay_dialog.dart';

/// Percentage or fixed-amount discount. Returns (percentBp, flatPaise) with
/// only one set, or both null to remove the discount.
Future<({int? percentBp, int? flatPaise})?> showDiscountDialog(
  BuildContext context,
  OrderDto order,
) {
  return showDialog<({int? percentBp, int? flatPaise})>(
    context: context,
    builder: (_) => _DiscountDialog(order),
  );
}

class _DiscountDialog extends StatefulWidget {
  const _DiscountDialog(this.order);
  final OrderDto order;
  @override
  State<_DiscountDialog> createState() => _DiscountDialogState();
}

class _DiscountDialogState extends State<_DiscountDialog> {
  late bool _percent = widget.order.discountFlatPaise == null;
  late final _c = TextEditingController(
    text: widget.order.discountPercentBp != null
        ? '${widget.order.discountPercentBp! / 100}'
        : widget.order.discountFlatPaise != null
        ? '${widget.order.discountFlatPaise! / 100}'
        : '',
  );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Discount'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('Percent')),
              ButtonSegment(value: false, label: Text('Amount')),
            ],
            selected: {_percent},
            onSelectionChanged: (s) => setState(() => _percent = s.first),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('discount-value'),
            controller: _c,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              suffixText: _percent ? '%' : null,
              prefixText: _percent ? null : '₹ ',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () =>
              Navigator.pop(context, (percentBp: null, flatPaise: null)),
          child: const Text('Remove'),
        ),
        FilledButton(
          onPressed: () {
            final v = parseRupees(_c.text);
            Navigator.pop(
              context,
              _percent
                  ? (percentBp: v, flatPaise: null)
                  : (percentBp: null, flatPaise: v),
            );
          },
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

/// Chooses how many of each item to move onto a new bill.
Future<Map<String, int>?> showSplitDialog(
  BuildContext context,
  OrderDto order,
) {
  return showDialog<Map<String, int>>(
    context: context,
    builder: (_) => _SplitDialog(order),
  );
}

class _SplitDialog extends StatefulWidget {
  const _SplitDialog(this.order);
  final OrderDto order;
  @override
  State<_SplitDialog> createState() => _SplitDialogState();
}

class _SplitDialogState extends State<_SplitDialog> {
  final Map<String, int> _take = {};

  @override
  Widget build(BuildContext context) {
    final items = widget.order.liveItems;
    final movedTotal = items.fold<int>(
      0,
      (s, i) => s + (_take[i.id] ?? 0) * i.unitPricePaise,
    );
    return AlertDialog(
      title: const Text('Split bill'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Choose what goes on the new bill.'),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final i in items)
                    ListTile(
                      dense: true,
                      title: Text(i.name),
                      subtitle: Text('${i.quantity} on this bill'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: (_take[i.id] ?? 0) > 0
                                ? () => setState(
                                    () => _take[i.id] = _take[i.id]! - 1,
                                  )
                                : null,
                          ),
                          SizedBox(
                            width: 24,
                            child: Text(
                              '${_take[i.id] ?? 0}',
                              textAlign: TextAlign.center,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.add_circle_outline),
                            onPressed: (_take[i.id] ?? 0) < i.quantity
                                ? () => setState(
                                    () => _take[i.id] = (_take[i.id] ?? 0) + 1,
                                  )
                                : null,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const Divider(),
            Text('New bill: ${rupees(movedTotal)}'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: movedTotal == 0
              ? null
              : () => Navigator.pop(context, {
                  for (final e in _take.entries)
                    if (e.value > 0) e.key: e.value,
                }),
          child: const Text('Split'),
        ),
      ],
    );
  }
}

/// Picks one of [options] (id, label, sublabel).
Future<String?> showPicker(
  BuildContext context, {
  required String title,
  required List<({String id, String label, String? sub})> options,
  String empty = 'Nothing to choose from',
}) {
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 380,
        child: options.isEmpty
            ? Text(empty)
            : ListView(
                shrinkWrap: true,
                children: [
                  for (final o in options)
                    ListTile(
                      title: Text(o.label),
                      subtitle: o.sub == null ? null : Text(o.sub!),
                      onTap: () => Navigator.pop(ctx, o.id),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
      ],
    ),
  );
}

/// Finds or adds a customer for the order. Returns the chosen customer, or
/// null if cancelled. An empty id means "remove the customer".
Future<CustomerDto?> showCustomerPicker(BuildContext context, HubApi api) {
  return showDialog<CustomerDto>(
    context: context,
    builder: (_) => _CustomerPicker(api),
  );
}

class _CustomerPicker extends StatefulWidget {
  const _CustomerPicker(this.api);
  final HubApi api;
  @override
  State<_CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends State<_CustomerPicker> {
  final _q = TextEditingController();
  List<CustomerDto> _found = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _search('');
  }

  Future<void> _search(String q) async {
    try {
      final r = await widget.api.searchCustomers(q);
      if (mounted) setState(() => _found = r);
    } on HubException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _addNew() async {
    // What was typed in the search box becomes the starting point.
    final text = _q.text.trim();
    final digits = text.replaceAll(RegExp(r'\D'), '');
    final looksLikePhone =
        digits.length >= 6 &&
        digits.length >= text.replaceAll(' ', '').length - 3;
    final form = await showDialog<({String name, String phone, String place})>(
      context: context,
      builder: (_) => _NewCustomerForm(
        name: looksLikePhone ? '' : text,
        phone: looksLikePhone ? digits : '',
      ),
    );
    if (form == null || !mounted) return;
    try {
      final c = await widget.api.addCustomer(
        form.name.isEmpty ? 'Guest ${form.phone}' : form.name,
        phone: form.phone.isEmpty ? null : form.phone,
        place: form.place.isEmpty ? null : form.place,
      );
      if (mounted) Navigator.pop(context, c);
    } on HubException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Customer'),
      content: SizedBox(
        width: 400,
        height: 360,
        child: Column(
          children: [
            TextField(
              key: const Key('customer-search'),
              controller: _q,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Name or phone',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: _search,
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            Expanded(
              child: ListView(
                children: [
                  for (final c in _found)
                    ListTile(
                      leading: const Icon(Icons.person_outline),
                      title: Text(c.name),
                      subtitle: (c.phone == null && c.place == null)
                          ? null
                          : Text([?c.phone, ?c.place].join(' · ')),
                      onTap: () => Navigator.pop(context, c),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () =>
              Navigator.pop(context, const CustomerDto('', '', null)),
          child: const Text('Remove customer'),
        ),
        FilledButton(
          key: const Key('customer-add-new'),
          onPressed: _addNew,
          child: const Text('Add new'),
        ),
      ],
    );
  }
}

/// Name, phone and place for a new customer, all quick to fill in.
class _NewCustomerForm extends StatefulWidget {
  const _NewCustomerForm({required this.name, required this.phone});
  final String name;
  final String phone;
  @override
  State<_NewCustomerForm> createState() => _NewCustomerFormState();
}

class _NewCustomerFormState extends State<_NewCustomerForm> {
  late final _name = TextEditingController(text: widget.name);
  late final _phone = TextEditingController(text: widget.phone);
  final _place = TextEditingController();
  String? _error;

  void _save() {
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    if (name.isEmpty && phone.isEmpty) {
      setState(() => _error = 'Enter a name or a phone number');
      return;
    }
    Navigator.pop(context, (
      name: name,
      phone: phone,
      place: _place.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New customer'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('new-customer-name'),
              controller: _name,
              autofocus:
                  widget.name.isEmpty && widget.phone.isEmpty ||
                  widget.name.isEmpty,
              textInputAction: TextInputAction.next,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('new-customer-phone'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'Phone'),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('new-customer-place'),
              controller: _place,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _save(),
              decoration: const InputDecoration(
                labelText: 'Place (optional)',
                hintText: 'Area or town',
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('new-customer-save'),
          onPressed: _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
