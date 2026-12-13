import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:dishboard_hub/dishboard_hub.dart';
import 'package:material_ui/material_ui.dart';

import 'sample_data.dart';

/// First run: name the restaurant and create the owner's PIN.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.hub, required this.onDone});
  final Hub hub;
  final void Function(LocalHubApi api) onDone;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _name = TextEditingController();
  final _owner = TextEditingController();
  final _pin = TextEditingController();
  bool _sample = false;
  bool _busy = false;
  String? _error;

  Future<void> _create() async {
    final pin = _pin.text.trim();
    if (_name.text.trim().isEmpty || _owner.text.trim().isEmpty) {
      setState(() => _error = 'Enter the restaurant name and your name');
      return;
    }
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) {
      setState(() => _error = 'The PIN must be 4 to 6 digits');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final hub = widget.hub;
      final current = await hub.settings.load();
      await hub.settings.save(
        AppSettings(
          restaurantName: _name.text.trim(),
          invoicePrefix: _name.text
              .trim()
              .replaceAll(RegExp('[^A-Za-z]'), '')
              .padRight(3, 'X')
              .substring(0, 3),
          taxMode: current.taxMode,
        ),
      );
      await hub.access.addStaff(
        name: _owner.text.trim(),
        role: Role.owner,
        pin: pin,
      );
      if (_sample) await loadSampleRestaurant(hub);
      final api = await hub.loginWithPin(pin);
      widget.onDone(api);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(24),
            children: [
              Text('Welcome to DishBoard', style: t.textTheme.headlineMedium),
              const SizedBox(height: 4),
              Text(
                'Set up your restaurant in a minute.',
                style: t.textTheme.bodyLarge,
              ),
              const SizedBox(height: 24),
              TextField(
                key: const Key('setup-restaurant'),
                controller: _name,
                decoration: const InputDecoration(labelText: 'Restaurant name'),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('setup-owner'),
                controller: _owner,
                decoration: const InputDecoration(
                  labelText: 'Your name (owner)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('setup-pin'),
                controller: _pin,
                obscureText: true,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Choose a PIN (4 to 6 digits)',
                  helperText: 'You will use this to sign in at the counter',
                ),
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _sample,
                onChanged: (v) => setState(() => _sample = v ?? false),
                title: const Text('Start with a sample menu and tables'),
                subtitle: const Text(
                  'You can change or delete everything later',
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    _error!,
                    style: TextStyle(color: t.colorScheme.error),
                  ),
                ),
              const SizedBox(height: 8),
              FilledButton(
                key: const Key('setup-create'),
                onPressed: _busy ? null : _create,
                child: _busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Create restaurant'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
