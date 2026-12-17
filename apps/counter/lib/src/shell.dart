import 'dart:async';

import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'backoffice/backoffice_screen.dart';
import 'customers_screen.dart';
import 'orders_screen.dart';
import 'reports_screen.dart';
import 'runtime.dart';

/// Navigation for the signed-in counter user.
class CounterShell extends ConsumerStatefulWidget {
  const CounterShell({super.key});
  @override
  ConsumerState<CounterShell> createState() => _CounterShellState();
}

class _Dest {
  const _Dest(this.label, this.icon, this.permission, this.build);
  final String label;
  final IconData icon;
  final String? permission;
  final Widget Function() build;
}

class _CounterShellState extends ConsumerState<CounterShell> {
  int _index = 0;

  static final _all = <_Dest>[
    _Dest(
      'Tables',
      Icons.table_restaurant,
      'takeOrders',
      () => const TablesScreen(),
    ),
    _Dest(
      'Orders',
      Icons.receipt_long,
      'takeOrders',
      () => const OrdersScreen(),
    ),
    _Dest(
      'Customers',
      Icons.people_outline,
      'manageCustomers',
      () => const CustomersScreen(),
    ),
    _Dest(
      'Reports',
      Icons.bar_chart,
      'viewReports',
      () => const ReportsScreen(),
    ),
    _Dest(
      'Back Office',
      Icons.settings_outlined,
      null,
      () => const BackOfficeScreen(),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final api = ref.watch(sessionProvider)!;
    final staff = api.session.staff;
    final dests = [
      for (final d in _all)
        if (d.permission == null
            ? staff.permissions.any(
                (p) => const [
                  'manageMenu',
                  'manageTables',
                  'manageStaff',
                  'manageSettings',
                ].contains(p),
              )
            : staff.can(d.permission!))
          d,
    ];
    if (_index >= dests.length) _index = 0;

    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            labelType: NavigationRailLabelType.all,
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Tooltip(
                message: 'DishBoard',
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.asset(
                    'assets/logo.png',
                    width: 44,
                    height: 44,
                    filterQuality: FilterQuality.medium,
                    semanticLabel: 'DishBoard',
                  ),
                ),
              ),
            ),
            trailing: Expanded(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const _StatusDots(),
                      const ThemeButton(),
                      const SizedBox(height: 4),
                      Tooltip(
                        message: '${staff.name} (${staff.role})',
                        child: CircleAvatar(
                          child: Text(staff.name.characters.first),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Sign out',
                        icon: const Icon(Icons.logout),
                        onPressed: () =>
                            ref.read(sessionProvider.notifier).signOut(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            destinations: [
              for (final d in dests)
                NavigationRailDestination(
                  icon: Icon(d.icon),
                  label: Text(d.label),
                ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: dests[_index].build()),
        ],
      ),
    );
  }
}

/// Small indicators for printers waiting and cloud sync.
class _StatusDots extends ConsumerStatefulWidget {
  const _StatusDots();
  @override
  ConsumerState<_StatusDots> createState() => _StatusDotsState();
}

class _StatusDotsState extends ConsumerState<_StatusDots> {
  Timer? _timer;
  int _pending = 0;
  int _failed = 0;
  bool _syncOn = false;
  bool _syncOk = true;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final rt = ref.read(runtimeProvider).value;
    if (rt == null) return;
    final pending = await rt.hub.printWorker.pendingCount();
    final failed = (await rt.hub.printWorker.failedJobs()).length;
    final s = rt.sync == null ? null : await rt.sync!.status();
    if (!mounted) return;
    setState(() {
      _pending = pending;
      _failed = failed;
      _syncOn = s != null;
      _syncOk = s?.healthy ?? true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bad = Theme.of(context).colorScheme.error;
    final printerColor = _failed > 0
        ? bad
        : (_pending > 0 ? StatusColors.occupied : StatusColors.free);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: _failed > 0
              ? '$_failed print job(s) failed. Check Back Office > Printers.'
              : _pending > 0
              ? '$_pending print job(s) waiting'
              : 'Printers OK',
          child: Icon(Icons.print, size: 18, color: printerColor),
        ),
        const SizedBox(height: 6),
        Tooltip(
          message: !_syncOn
              ? 'Cloud backup is not set up'
              : (_syncOk
                    ? 'Cloud backup OK'
                    : 'Cloud backup is waiting for internet'),
          child: Icon(
            !_syncOn ? Icons.cloud_off : Icons.cloud_done,
            size: 18,
            color: !_syncOn
                ? Theme.of(context).disabledColor
                : (_syncOk ? StatusColors.free : StatusColors.occupied),
          ),
        ),
      ],
    );
  }
}
