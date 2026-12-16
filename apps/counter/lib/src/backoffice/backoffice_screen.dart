import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../runtime.dart';
import 'cloud_screen.dart';
import 'updates_screen.dart';
import 'devices_screen.dart';
import 'menu_screen.dart';
import 'printers_screen.dart';
import 'settings_screen.dart';
import 'staff_screen.dart';
import 'tables_setup_screen.dart';

/// The owner's admin area: everything that sets the restaurant up.
class BackOfficeScreen extends ConsumerWidget {
  const BackOfficeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final staff = ref.watch(sessionProvider)!.session.staff;
    final tiles = <_Tile>[
      if (staff.can('manageMenu'))
        _Tile(
          'Menu',
          'Categories, items and prices',
          Icons.restaurant_menu,
          () => const MenuScreen(),
        ),
      if (staff.can('manageTables'))
        _Tile(
          'Floors and tables',
          'Halls, tables and AC pricing',
          Icons.table_restaurant,
          () => const TablesSetupScreen(),
        ),
      if (staff.can('manageSettings'))
        _Tile(
          'Printers',
          'Kitchen and bill printers, print queue',
          Icons.print,
          () => const PrintersScreen(),
        ),
      if (staff.can('manageStaff'))
        _Tile(
          'Staff',
          'Waiters, cashiers and PINs',
          Icons.badge_outlined,
          () => const StaffScreen(),
        ),
      if (staff.can('manageStaff'))
        _Tile(
          'Waiter phones',
          'Pair phones with a QR code',
          Icons.phone_android,
          () => const DevicesScreen(),
        ),
      if (staff.can('manageSettings'))
        _Tile(
          'Billing and tax',
          'Restaurant details, GST, service charge',
          Icons.receipt_long,
          () => const SettingsScreen(),
        ),
      if (staff.can('manageSettings'))
        _Tile(
          'Cloud and backups',
          'Cloud copy and daily backups',
          Icons.cloud_outlined,
          () => const CloudScreen(),
        ),
      if (staff.can('manageSettings'))
        _Tile(
          'App updates',
          'Version and new releases',
          Icons.system_update_alt,
          () => const UpdatesScreen(),
        ),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Back Office')),
      body: tiles.isEmpty
          ? const Empty('Nothing for your role here')
          : GridView.count(
              padding: const EdgeInsets.all(16),
              crossAxisCount: MediaQuery.sizeOf(context).width > 1000 ? 3 : 2,
              childAspectRatio: 2.6,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              children: [
                for (final t in tiles)
                  Card(
                    child: InkWell(
                      key: Key('bo-${t.title}'),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => t.build()),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Icon(t.icon, size: 36),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    t.title,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                  Text(
                                    t.subtitle,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _Tile {
  const _Tile(this.title, this.subtitle, this.icon, this.build);
  final String title;
  final String subtitle;
  final IconData icon;
  final Widget Function() build;
}
