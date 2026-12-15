import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';

import 'connection.dart';
import 'pair_screen.dart';

/// Root widget of the waiter app.
class WaiterApp extends ConsumerWidget {
  const WaiterApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(waiterProvider);
    final Widget home = switch (s.stage) {
      Stage.loading => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      Stage.unpaired => PairScreen(notice: s.notice),
      Stage.signedOut => PinLoginScreen(
        title: s.staffName == null ? 'DishBoard' : 'Hi, ${s.staffName}',
        subtitle: 'Enter your PIN',
        onSubmit: ref.read(waiterProvider.notifier).login,
      ),
      Stage.signedIn => _Home(s.api!),
    };
    return MaterialApp(
      themeMode: ref.watch(themeModeProvider),
      title: 'DishBoard Waiter',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      darkTheme: buildTheme(brightness: Brightness.dark),
      home: home,
    );
  }
}

/// Connects the shared screens to whoever is signed in on this phone.
List<Override> waiterOverrides() => [
  hubApiProvider.overrideWith((ref) {
    final api = ref.watch(waiterProvider).api;
    if (api == null) throw StateError('Nobody is signed in');
    return api;
  }),
];

class _Home extends ConsumerWidget {
  const _Home(this.api);
  final HubApi api;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return TablesScreen(
      actions: [
        const ThemeButton(),
        PopupMenuButton<String>(
          key: const Key('waiter-menu'),
          onSelected: (v) async {
            final c = ref.read(waiterProvider.notifier);
            if (v == 'out') {
              c.signOut();
            } else if (v == 'unpair') {
              final ok = await confirm(
                context,
                'Disconnect this phone?',
                'You will need a new QR code from the counter to use it again.',
                yes: 'Disconnect',
                danger: true,
              );
              if (ok) await c.unpair();
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              enabled: false,
              child: Text(
                '${api.session.staff.name} (${api.session.staff.role})',
              ),
            ),
            const PopupMenuItem(value: 'out', child: Text('Sign out')),
            const PopupMenuItem(
              value: 'unpair',
              child: Text('Disconnect from counter'),
            ),
          ],
        ),
      ],
    );
  }
}
