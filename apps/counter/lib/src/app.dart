import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';

import 'runtime.dart';
import 'setup_screen.dart';
import 'shell.dart';

/// Root widget of the counter app.
class CounterApp extends StatelessWidget {
  const CounterApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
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
      data: (rt) => _SignedIn(rt),
    );
  }
}

class _SignedIn extends ConsumerStatefulWidget {
  const _SignedIn(this.rt);
  final CounterRuntime rt;
  @override
  ConsumerState<_SignedIn> createState() => _SignedInState();
}

class _SignedInState extends ConsumerState<_SignedIn> {
  bool? _hasStaff;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final staff = await widget.rt.hub.access.listStaff(includeInactive: true);
    if (mounted) setState(() => _hasStaff = staff.isNotEmpty);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (_hasStaff == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!_hasStaff!) {
      return SetupScreen(
        hub: widget.rt.hub,
        onDone: (api) {
          ref.read(sessionProvider.notifier).signIn(api);
          setState(() => _hasStaff = true);
        },
      );
    }
    if (session == null) {
      return PinLoginScreen(
        title: 'DishBoard',
        subtitle: 'Enter your PIN',
        onSubmit: (pin) async {
          try {
            final api = await widget.rt.hub.loginWithPin(pin);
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
