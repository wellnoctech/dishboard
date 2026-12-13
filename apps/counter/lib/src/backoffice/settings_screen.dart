import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../runtime.dart';

/// Restaurant details, GST, service charge and bill wording.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});
  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  AppSettings? _s;
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  final _gstin = TextEditingController();
  final _prefix = TextEditingController();
  final _service = TextEditingController();
  final _footer = TextEditingController();
  final _upi = TextEditingController();
  late TaxMode _tax;
  late bool _round;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await ref.read(hubProvider).settings.load();
    if (!mounted) return;
    setState(() {
      _s = s;
      _name.text = s.restaurantName;
      _address.text = s.addressLines.join('\n');
      _phone.text = s.phone;
      _gstin.text = s.gstin;
      _prefix.text = s.invoicePrefix;
      _service.text = s.serviceChargeBp == 0
          ? ''
          : '${s.serviceChargeBp / 100}';
      _footer.text = s.billFooter;
      _upi.text = s.upiId;
      _tax = s.taxMode;
      _round = s.roundToRupee;
    });
  }

  Future<void> _save() async {
    final me = ref.read(sessionProvider)!;
    final s = _s!;
    if (_tax != TaxMode.none && _gstin.text.trim().isEmpty) {
      setState(() => _message = 'Enter your GSTIN to switch GST on');
      return;
    }
    await ref
        .read(hubProvider)
        .settings
        .save(
          AppSettings(
            restaurantName: _name.text.trim().isEmpty
                ? s.restaurantName
                : _name.text.trim(),
            addressLines: _address.text
                .split('\n')
                .where((l) => l.trim().isNotEmpty)
                .toList(),
            phone: _phone.text.trim(),
            gstin: _gstin.text.trim().toUpperCase(),
            taxMode: _tax,
            defaultTaxRateBp: s.defaultTaxRateBp,
            invoicePrefix: _prefix.text.trim().isEmpty
                ? 'INV'
                : _prefix.text.trim(),
            serviceChargeBp: ((double.tryParse(_service.text) ?? 0) * 100)
                .round(),
            roundToRupee: _round,
            billFooter: _footer.text.trim(),
            upiId: _upi.text.trim(),
            utcOffsetMinutes: s.utcOffsetMinutes,
            cutoverHour: s.cutoverHour,
          ),
          actor: me.staffId,
        );
    ref.invalidate(menuProvider);
    setState(() => _message = 'Saved');
  }

  Future<void> _applyGst() async {
    final rate = await showPicker(
      context,
      title: 'GST rate for all items',
      options: const [
        (id: '0', label: '0%', sub: null),
        (
          id: '500',
          label: '5%',
          sub: 'Restaurants without AC and most dine-in',
        ),
        (id: '1200', label: '12%', sub: null),
        (
          id: '1800',
          label: '18%',
          sub: 'Restaurants inside hotels, AC with liquor, etc.',
        ),
      ],
    );
    if (rate == null || !mounted) return;
    final repo = ref.read(hubProvider).catalog;
    for (final i in await repo.items(includeInactive: true)) {
      await repo.updateItem(i.id, taxRateBp: int.parse(rate));
    }
    setState(
      () => _message = 'Every item now uses ${int.parse(rate) / 100}% GST',
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_s == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Billing and tax'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              key: const Key('settings-save'),
              onPressed: _save,
              child: const Text('Save'),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: MaterialBanner(
                    content: Text(_message!),
                    actions: [
                      TextButton(
                        onPressed: () => setState(() => _message = null),
                        child: const Text('OK'),
                      ),
                    ],
                  ),
                ),
              Text('On the bill', style: t.titleMedium),
              const SizedBox(height: 12),
              TextField(
                key: const Key('set-name'),
                controller: _name,
                decoration: const InputDecoration(labelText: 'Restaurant name'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _address,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Address (one line per row)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _phone,
                decoration: const InputDecoration(labelText: 'Phone'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _footer,
                decoration: const InputDecoration(
                  labelText: 'Bill footer message',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _upi,
                decoration: const InputDecoration(
                  labelText: 'UPI ID for the payment QR (optional)',
                  hintText: 'name@bank',
                ),
              ),
              const SizedBox(height: 24),
              Text('GST', style: t.titleMedium),
              const SizedBox(height: 8),
              SegmentedButton<TaxMode>(
                segments: const [
                  ButtonSegment(value: TaxMode.none, label: Text('No GST')),
                  ButtonSegment(
                    value: TaxMode.exclusive,
                    label: Text('GST added on top'),
                  ),
                  ButtonSegment(
                    value: TaxMode.inclusive,
                    label: Text('Prices include GST'),
                  ),
                ],
                selected: {_tax},
                onSelectionChanged: (v) => setState(() => _tax = v.first),
              ),
              if (_tax != TaxMode.none) ...[
                const SizedBox(height: 12),
                TextField(
                  key: const Key('set-gstin'),
                  controller: _gstin,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(labelText: 'GSTIN'),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _applyGst,
                    icon: const Icon(Icons.percent),
                    label: const Text('Set GST rate for all items'),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _prefix,
                decoration: const InputDecoration(
                  labelText: 'Bill number prefix',
                  helperText: 'Bills are numbered like MEE/26-27/000001 and never skip a number',
                ),
              ),
              const SizedBox(height: 24),
              Text('Charges', style: t.titleMedium),
              const SizedBox(height: 12),
              TextField(
                controller: _service,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Service charge on dine-in',
                  suffixText: '%',
                  helperText: 'Leave empty for none',
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Round the bill to the nearest rupee'),
                value: _round,
                onChanged: (v) => setState(() => _round = v),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
