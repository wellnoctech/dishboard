import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';

import 'login_choice.dart';
import 'runtime.dart';
import 'setup_screen.dart';
import 'shell.dart';
import 'switch_business.dart';

/// Root widget of the counter app.
class CounterApp extends ConsumerWidget {
  const CounterApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      themeMode: ref.watch(themeModeProvider),
      title: 'DishBoard Counter',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      darkTheme: buildTheme(brightness: Brightness.dark),
      home: const _Gate(),
    );
  }
}

/// Loading, then first-run setup, then PIN login, then the app.
class _Gate extends ConsumerWidget {
  const _Gate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final runtime = ref.watch(runtimeProvider);
    return runtime.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        body: ErrorRetry(
          'DishBoard could not start: $e',
          () => ref.invalidate(runtimeProvider),
        ),
      ),
      data: (rt) => _SignedIn(rt, key: ValueKey(rt)),
    );
  }
}

class _SignedIn extends ConsumerStatefulWidget {
  const _SignedIn(this.rt, {super.key});
  final CounterRuntime rt;
  @override
  ConsumerState<_SignedIn> createState() => _SignedInState();
}

class _SignedInState extends ConsumerState<_SignedIn> {
  bool? _hasStaff;
  String _restaurantName = 'DishBoard';
  String _cloudEmail = '';

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final staff = await widget.rt.hub.access.listStaff(includeInactive: true);
    final name = (await widget.rt.hub.settings.load()).restaurantName;
    final email = await widget.rt.hub.settings.getRaw('cloud.email') ?? '';
    if (mounted) {
      setState(() {
        _cloudEmail = email;
        _hasStaff = staff.isNotEmpty;
        if (staff.isNotEmpty) _restaurantName = name;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (_hasStaff == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!_hasStaff!) {
      return SetupScreen(
        runtime: widget.rt,
        onDone: (api) {
          if (api == null) {
            // Restored from the cloud: start fresh so the restaurant's name
            // and settings are picked up, then ask for a PIN.
            ref.invalidate(runtimeProvider);
            return;
          }
          ref.read(sessionProvider.notifier).signIn(api);
          setState(() => _hasStaff = true);
        },
      );
    }
    if (session == null) {
      return PinLoginScreen(
        title: _restaurantName,
        subtitle: _cloudEmail.isEmpty
            ? 'Enter your PIN'
            : 'Enter your PIN  ·  cloud account $_cloudEmail',
        footer: TextButton(
          key: const Key('switch-business'),
          onPressed: () => switchBusinessWithOwnerPin(context, ref),
          child: const Text('Not this restaurant? Switch business'),
        ),
        onSubmit: (pin) async {
          try {
            final api = await loginWithPinChoosing(context, widget.rt.hub, pin);
            if (api == null) return 'Choose your name to sign in';
            ref.read(sessionProvider.notifier).signIn(api);
            return null;
          } on HubException catch (e) {
            return e.message;
          }
        },
      );
    }
    return const CounterShell();
  }
}

/// Overrides that connect the shared screens to the signed-in session.
List<Override> sessionOverrides() => [
  hubApiProvider.overrideWith((ref) {
    final api = ref.watch(sessionProvider);
    if (api == null) throw StateError('Nobody is signed in');
    return api;
  }),
];
