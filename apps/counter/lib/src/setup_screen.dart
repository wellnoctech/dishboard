import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:dishboard_hub/dishboard_hub.dart';
import 'package:material_ui/material_ui.dart';

import 'runtime.dart';
import 'sample_data.dart';

enum SetupMode { create, signIn, offline }

/// First run: create an account and a restaurant, or sign in to an existing
/// account, or set up without cloud copy.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.runtime, required this.onDone});
  final CounterRuntime runtime;
  final void Function(LocalHubApi api) onDone;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  final _owner = TextEditingController();
  final _pin = TextEditingController();
  SetupMode _mode = SetupMode.create;
  bool _sample = false;
  bool _busy = false;
  bool _showPassword = false;
  String? _error;

  Hub get hub => widget.runtime.hub;

  Future<void> _create() async {
    final pin = _pin.text.trim();
    final email = _email.text.trim();
    if (_mode != SetupMode.offline) {
      if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
        return setState(() => _error = 'Enter a valid email address');
      }
      if (_password.text.length < 6) {
        return setState(
          () => _error = 'The password must be at least 6 characters',
        );
      }
    }
    if (_name.text.trim().isEmpty || _owner.text.trim().isEmpty) {
      return setState(() => _error = 'Enter the restaurant name and your name');
    }
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) {
      return setState(() => _error = 'The PIN must be 4 to 6 digits');
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Cloud account first, so a typo never leaves a half-made restaurant.
      if (_mode != SetupMode.offline) {
        final problem = await CounterRuntime.verifyCloudAccount(
          email,
          _password.text,
          create: _mode == SetupMode.create,
        );
        if (problem != null) {
          return setState(() {
            _busy = false;
            _error = problem;
          });
        }
      }
      final current = await hub.settings.load();
      final cleaned = _name.text.trim().replaceAll(RegExp('[^A-Za-z]'), '');
      await hub.settings.save(
        AppSettings(
          restaurantName: _name.text.trim(),
          invoicePrefix: cleaned.padRight(3, 'X').substring(0, 3).toUpperCase(),
          taxMode: current.taxMode,
        ),
      );
      await hub.access.addStaff(
        name: _owner.text.trim(),
        role: Role.owner,
        pin: pin,
      );
      if (_sample) await loadSampleRestaurant(hub);
      if (_mode != SetupMode.offline) {
        // A cloud hiccup here must not block the restaurant from opening.
        await widget.runtime.saveCloudLogin(email, _password.text);
      }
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
    final cloud = _mode != SetupMode.offline;
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(24),
            children: [
              Text('Welcome to DishBoard', style: t.textTheme.headlineMedium),
              const SizedBox(height: 4),
              Text(
                'Billing and kitchen orders for your restaurant.',
                style: t.textTheme.bodyLarge,
              ),
              const SizedBox(height: 20),
              SegmentedButton<SetupMode>(
                key: const Key('setup-mode'),
                segments: const [
                  ButtonSegment(
                    value: SetupMode.create,
                    label: Text('New account'),
                  ),
                  ButtonSegment(
                    value: SetupMode.signIn,
                    label: Text('I have an account'),
                  ),
                  ButtonSegment(
                    value: SetupMode.offline,
                    label: Text('No cloud'),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => setState(() {
                  _mode = s.first;
                  _error = null;
                }),
              ),
              const SizedBox(height: 8),
              Text(switch (_mode) {
                SetupMode.create =>
                  'Your account keeps a safe copy of your sales online, so you can '
                      'see them from anywhere. Service never waits for the internet.',
                SetupMode.signIn => 'Use the same restaurant name as before to reconnect to its cloud copy.',
                SetupMode.offline =>
                  'Everything works on this computer only. You can add cloud copy '
                      'later in Back Office.',
              }, style: t.textTheme.bodySmall),
              const SizedBox(height: 16),
              if (cloud) ...[
                TextField(
                  key: const Key('setup-email'),
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email'),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('setup-password'),
                  controller: _password,
                  obscureText: !_showPassword,
                  decoration: InputDecoration(
                    labelText: _mode == SetupMode.create
                        ? 'Choose a password'
                        : 'Password',
                    suffixIcon: IconButton(
                      tooltip: _showPassword ? 'Hide' : 'Show',
                      icon: Icon(
                        _showPassword ? Icons.visibility_off : Icons.visibility,
                      ),
                      onPressed: () =>
                          setState(() => _showPassword = !_showPassword),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
              ],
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
                    key: const Key('setup-error'),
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
                    : Text(switch (_mode) {
                        SetupMode.create => 'Create account and restaurant',
                        SetupMode.signIn => 'Sign in and set up restaurant',
                        SetupMode.offline => 'Create restaurant',
                      }),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
