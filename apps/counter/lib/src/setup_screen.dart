import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:dishboard_hub/dishboard_hub.dart';
import 'package:dishboard_sync/dishboard_sync.dart';
import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'runtime.dart';
import 'sample_data.dart';

enum SetupMode { create, signIn, offline }

/// Where the first-run flow is.
enum _Step { account, pick, business, ownerPin }

/// First run. Sign in or create a cloud account; if the account already has a
/// restaurant it is chosen from the cloud and brought onto this computer, with
/// nothing to type again. Only a brand-new restaurant asks for its details.
/// "No cloud" sets up on this computer alone.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.runtime, required this.onDone});
  final CounterRuntime runtime;

  /// [api] is null after a restore: the app reloads and asks for a PIN.
  final void Function(LocalHubApi? api) onDone;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  final _owner = TextEditingController();
  final _pin = TextEditingController();
  SetupMode _mode = SetupMode.signIn;
  _Step _step = _Step.account;
  CloudLogin? _login;
  List<StaffData> _needPin = const [];
  bool _sample = false;
  bool _busy = false;
  bool _showPassword = false;
  String? _error;

  Hub get hub => widget.runtime.hub;

  bool get _cloud => _mode != SetupMode.offline;

  bool _validAccount() {
    final email = _email.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _error = 'Enter a valid email address');
      return false;
    }
    if (_password.text.length < 6) {
      setState(() => _error = 'The password must be at least 6 characters');
      return false;
    }
    return true;
  }

  /// The one button on the first screen.
  Future<void> _next() async {
    if (!_cloud) return _createBusiness();
    if (!_validAccount()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final login = await CounterRuntime.cloudSignIn(
        _email.text,
        _password.text,
        create: _mode == SetupMode.create,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _login = login;
        _step = login.restaurants.isEmpty ? _Step.business : _Step.pick;
      });
    } on CloudException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  Future<void> _restore(CloudRestaurant r) async {
    final ok = await confirm(
      context,
      'Open ${r.name} on this computer?',
      'Its menu, tables, staff, customers and past bills are copied here. '
          'If another computer is already running ${r.name} as its counter, '
          'switch that one off first, so only one counter takes orders.',
      yes: 'Open ${r.name}',
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.runtime.restoreFromCloud(_login!, r);
      if (!mounted) return;
      if (result.staffNeedingPin.isNotEmpty) {
        // Saved by an older version: nobody can sign in until a PIN is set.
        setState(() {
          _busy = false;
          _needPin = result.staffNeedingPin;
          _step = _Step.ownerPin;
        });
        return;
      }
      widget.onDone(null);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is CloudException ? e.message : '$e';
        });
      }
    }
  }

  Future<void> _setOwnerPin() async {
    final pin = _pin.text.trim();
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) {
      return setState(() => _error = 'The PIN must be 4 to 6 digits');
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final owner = _needPin.firstWhere(
        (s) => s.role == Role.owner.name,
        orElse: () => _needPin.first,
      );
      await hub.access.changePin(owner.id, pin);
      await hub.access.updateStaff(owner.id, active: true);
      widget.onDone(null);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  Future<void> _createBusiness() async {
    final pin = _pin.text.trim();
    if (_name.text.trim().isEmpty || _owner.text.trim().isEmpty) {
      return setState(() => _error = 'Enter the restaurant name and your name');
    }
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) {
      return setState(() => _error = 'The PIN must be 4 to 6 digits');
    }
    final login = _login;
    final name = _name.text.trim();
    final clash = login?.restaurants.where(
      (r) => r.name.trim().toLowerCase() == name.toLowerCase(),
    );
    if (clash != null && clash.isNotEmpty) {
      return setState(
        () => _error =
            '$name is already on this account. Go back and choose it from the list.',
      );
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final current = await hub.settings.load();
      final cleaned = name.replaceAll(RegExp('[^A-Za-z]'), '');
      await hub.settings.save(
        AppSettings(
          restaurantName: name,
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
      if (login != null) {
        // A cloud hiccup here must not block the restaurant from opening.
        await widget.runtime.saveCloudLogin(login.email, login.password);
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

  void _backToAccount() => setState(() {
    _step = _Step.account;
    _login = null;
    _error = null;
  });

  Widget _busyChild(String label) => _busy
      ? const SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        )
      : Text(label);

  Widget _errorText(ThemeData t) => _error == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            _error!,
            key: const Key('setup-error'),
            style: TextStyle(color: t.colorScheme.error),
          ),
        );

  Widget _signedInAs(ThemeData t) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Row(
      children: [
        const Icon(Icons.cloud_done_outlined, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Signed in as ${_login!.email}',
            key: const Key('setup-signed-in-as'),
            style: t.textTheme.bodyMedium,
          ),
        ),
        TextButton(
          key: const Key('setup-other-account'),
          onPressed: _busy ? null : _backToAccount,
          child: const Text('Not you?'),
        ),
      ],
    ),
  );

  List<Widget> _accountFields(ThemeData t) => [
    SegmentedButton<SetupMode>(
      key: const Key('setup-mode'),
      segments: const [
        ButtonSegment(value: SetupMode.signIn, label: Text('Sign in')),
        ButtonSegment(value: SetupMode.create, label: Text('New account')),
        ButtonSegment(value: SetupMode.offline, label: Text('No cloud')),
      ],
      selected: {_mode},
      onSelectionChanged: (s) => setState(() {
        _mode = s.first;
        _error = null;
      }),
    ),
    const SizedBox(height: 8),
    Text(switch (_mode) {
      SetupMode.signIn =>
        'Sign in with the email you used before. Your restaurant, menu and '
            'bills come back from the cloud, nothing to type again.',
      SetupMode.create =>
        'Your account keeps a safe copy of your sales online, so you can '
            'see them from anywhere. Service never waits for the internet.',
      SetupMode.offline =>
        'Everything works on this computer only. You can add cloud copy '
            'later in Back Office.',
    }, style: t.textTheme.bodySmall),
    const SizedBox(height: 16),
    if (_cloud) ...[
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
        onSubmitted: (_) => _busy ? null : _next(),
        decoration: InputDecoration(
          labelText: _mode == SetupMode.create
              ? 'Choose a password'
              : 'Password',
          suffixIcon: IconButton(
            tooltip: _showPassword ? 'Hide' : 'Show',
            icon: Icon(_showPassword ? Icons.visibility_off : Icons.visibility),
            onPressed: () => setState(() => _showPassword = !_showPassword),
          ),
        ),
      ),
      const SizedBox(height: 12),
    ],
  ];

  List<Widget> _businessFields() => [
    TextField(
      key: const Key('setup-restaurant'),
      controller: _name,
      decoration: const InputDecoration(labelText: 'Restaurant name'),
    ),
    const SizedBox(height: 12),
    TextField(
      key: const Key('setup-owner'),
      controller: _owner,
      decoration: const InputDecoration(labelText: 'Your name (owner)'),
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
      subtitle: const Text('You can change or delete everything later'),
    ),
  ];

  List<Widget> _body(ThemeData t) {
    switch (_step) {
      case _Step.pick:
        return [
          _signedInAs(t),
          Text('Choose your restaurant', style: t.textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final r in _login!.restaurants)
            Card(
              child: ListTile(
                key: Key('setup-pick-${r.id}'),
                leading: const Icon(Icons.storefront_outlined),
                title: Text(r.name),
                subtitle: const Text('Open it on this computer'),
                trailing: const Icon(Icons.chevron_right),
                enabled: !_busy,
                onTap: () => _restore(r),
              ),
            ),
          _errorText(t),
          if (_busy)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Center(child: CircularProgressIndicator()),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('setup-new-business'),
            onPressed: _busy
                ? null
                : () => setState(() {
                    _step = _Step.business;
                    _error = null;
                  }),
            icon: const Icon(Icons.add),
            label: const Text('Set up a new restaurant'),
          ),
        ];
      case _Step.ownerPin:
        return [
          Text('Set the owner PIN', style: t.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            'The cloud copy was saved before PINs were kept with it. Choose a '
            'new PIN for ${_needPin.firstWhere((s) => s.role == Role.owner.name, orElse: () => _needPin.first).name}. '
            'Other staff can be given PINs in Back Office.',
            style: t.textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('setup-pin'),
            controller: _pin,
            obscureText: true,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'New PIN (4 to 6 digits)',
            ),
          ),
          _errorText(t),
          const SizedBox(height: 8),
          FilledButton(
            key: const Key('setup-create'),
            onPressed: _busy ? null : _setOwnerPin,
            child: _busyChild('Save PIN and open'),
          ),
        ];
      case _Step.business:
        return [
          if (_login != null) _signedInAs(t),
          Text('Set up your restaurant', style: t.textTheme.titleMedium),
          const SizedBox(height: 12),
          ..._businessFields(),
          _errorText(t),
          const SizedBox(height: 8),
          FilledButton(
            key: const Key('setup-create'),
            onPressed: _busy ? null : _createBusiness,
            child: _busyChild('Create restaurant'),
          ),
          if ((_login?.restaurants ?? const []).isNotEmpty)
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                      _step = _Step.pick;
                      _error = null;
                    }),
              child: const Text('Back to my restaurants'),
            ),
        ];
      case _Step.account:
        return [
          ..._accountFields(t),
          if (!_cloud) ...[const SizedBox(height: 8), ..._businessFields()],
          _errorText(t),
          const SizedBox(height: 8),
          FilledButton(
            key: const Key('setup-create'),
            onPressed: _busy ? null : _next,
            child: _busyChild(switch (_mode) {
              SetupMode.signIn => 'Sign in',
              SetupMode.create => 'Create account',
              SetupMode.offline => 'Create restaurant',
            }),
          ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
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
              ..._body(t),
            ],
          ),
        ),
      ),
    );
  }
}
