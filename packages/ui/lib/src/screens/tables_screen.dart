import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../prefs.dart';
import '../providers.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'order_screen.dart';

/// Floors and tables with live status. Tapping a table opens its order, or
/// starts a new one.
class TablesScreen extends ConsumerStatefulWidget {
  const TablesScreen({super.key, this.actions = const []});

  /// Extra app bar buttons supplied by the host app.
  final List<Widget> actions;

  @override
  ConsumerState<TablesScreen> createState() => _TablesScreenState();
}

class _TablesScreenState extends ConsumerState<TablesScreen> {
  Future<void> _open({
    String? orderId,
    String? tableId,
    String type = 'dineIn',
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            OrderScreen(orderId: orderId, tableId: tableId, type: type),
      ),
    );
    ref.invalidate(tablesProvider);
    ref.invalidate(activeOrdersProvider);
  }

  Future<void> _tapTable(TableDto table, TableStateDto? state) async {
    final ids = state?.orderIds ?? const [];
    if (ids.isEmpty) {
      await _open(tableId: table.id);
    } else if (ids.length == 1) {
      await _open(orderId: ids.single);
    } else {
      await _chooseOrder(table, ids);
    }
  }

  Future<void> _chooseOrder(TableDto table, List<String> ids) async {
    final orders = await ref.read(activeOrdersProvider.future);
    if (!mounted) return;
    final mine = orders.where((o) => ids.contains(o.id)).toList();
    final pick = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                'Table ${table.name}',
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              subtitle: const Text('More than one order is open here'),
            ),
            for (final o in mine)
              ListTile(
                leading: CircleAvatar(child: Text('${o.orderNo}')),
                title: Text('Order ${o.orderNo}'),
                subtitle: Text(
                  '${o.liveItems.length} items · ${o.isBilled ? 'billed' : 'open'}',
                ),
                trailing: Text(rupees(o.totals.grandTotalPaise)),
                onTap: () => Navigator.pop(ctx, o.id),
              ),
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('New order on this table'),
              onTap: () => Navigator.pop(ctx, 'new'),
            ),
          ],
        ),
      ),
    );
    if (pick == null || !mounted) return;
    if (pick == 'new') {
      await _open(tableId: table.id);
    } else {
      await _open(orderId: pick);
    }
  }

  Future<void> _takeaway() async {
    await _open(type: 'takeaway');
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(hubEventsProvider, (_, e) {
      if (e.value?.type == 'menu') ref.invalidate(menuProvider);
      ref.invalidate(tablesProvider);
      ref.invalidate(activeOrdersProvider);
    });
    final menu = ref.watch(menuProvider);
    final states = ref.watch(tablesProvider);
    final api = ref.watch(hubApiProvider);
    final canOrder = api.session.staff.can('takeOrders');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tables'),
        actions: [
          if (canOrder)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: FilledButton.tonalIcon(
                onPressed: _takeaway,
                icon: const Icon(Icons.takeout_dining),
                label: const Text('Takeaway'),
              ),
            ),
          ...widget.actions,
        ],
      ),
      body: menu.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorRetry(e, () => ref.invalidate(menuProvider)),
        data: (m) {
          if (m.tables.isEmpty) {
            return const Empty(
              'No tables yet. Add them in Back Office.',
              icon: Icons.table_restaurant_outlined,
            );
          }
          final saved = ref.watch(tablesViewProvider);
          // Several floors: the choice is remembered; "All" shows every floor.
          final showAll =
              m.floors.length > 1 && saved == TablesViewNotifier.allFloors;
          final floorId = m.floors.any((f) => f.id == saved)
              ? saved!
              : m.floors.first.id;
          final stateById = {
            for (final s in states.value ?? const <TableStateDto>[])
              s.tableId: s,
          };
          final tables = m.tables.where((t) => t.floorId == floorId).toList();
          Widget card(TableDto t) => _TableCard(
            table: t,
            state: stateById[t.id],
            onTap: canOrder ? () => _tapTable(t, stateById[t.id]) : null,
            // Press and hold: pick an order or start another on this table.
            onLongPress:
                canOrder && (stateById[t.id]?.orderIds ?? const []).isNotEmpty
                ? () => _chooseOrder(t, stateById[t.id]!.orderIds)
                : null,
          );
          const grid = SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 180,
            mainAxisExtent: 120,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
          );
          return Column(
            children: [
              if (m.floors.length > 1)
                SizedBox(
                  height: 56,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          key: const Key('floor-all'),
                          label: const Text('All'),
                          selected: showAll,
                          onSelected: (_) => ref
                              .read(tablesViewProvider.notifier)
                              .set(TablesViewNotifier.allFloors),
                        ),
                      ),
                      for (final f in m.floors)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(f.name),
                            selected: !showAll && f.id == floorId,
                            onSelected: (_) =>
                                ref.read(tablesViewProvider.notifier).set(f.id),
                          ),
                        ),
                    ],
                  ),
                ),
              const _Legend(),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () async => ref.invalidate(tablesProvider),
                  child: showAll
                      ? ListView(
                          padding: const EdgeInsets.all(12),
                          children: [
                            for (final f in m.floors)
                              if (m.tables.any((x) => x.floorId == f.id)) ...[
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    4,
                                    8,
                                    4,
                                    8,
                                  ),
                                  child: Text(
                                    f.name,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                ),
                                GridView(
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  gridDelegate: grid,
                                  children: [
                                    for (final x in m.tables.where(
                                      (x) => x.floorId == f.id,
                                    ))
                                      card(x),
                                  ],
                                ),
                              ],
                          ],
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.all(12),
                          gridDelegate: grid,
                          itemCount: tables.length,
                          itemBuilder: (_, i) => card(tables[i]),
                        ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend();
  @override
  Widget build(BuildContext context) {
    Widget dot(Color c, String t) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, size: 12, color: c),
        const SizedBox(width: 4),
        Text(t, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(width: 16),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          dot(StatusColors.free, 'Free'),
          dot(StatusColors.occupied, 'Running'),
          dot(StatusColors.billed, 'Billed'),
        ],
      ),
    );
  }
}

class _TableCard extends StatelessWidget {
  const _TableCard({
    required this.table,
    required this.state,
    this.onTap,
    this.onLongPress,
  });
  final TableDto table;
  final TableStateDto? state;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final status = state?.status ?? 'free';
    final color = switch (status) {
      'occupied' => StatusColors.occupied,
      'billed' => StatusColors.billed,
      _ => StatusColors.free,
    };
    final t = Theme.of(context).textTheme;
    final count = state?.orderIds.length ?? 0;
    return Semantics(
      label: 'Table ${table.name}, $status',
      button: true,
      child: Card(
        clipBehavior: Clip.antiAlias,
        color: color.withValues(alpha: status == 'free' ? 0.08 : 0.16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: color, width: 1.5),
        ),
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        table.name,
                        style: t.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (count > 1)
                      Badge(label: Text('$count'), backgroundColor: color),
                  ],
                ),
                Text('${table.seats} seats', style: t.bodySmall),
                const Spacer(),
                if (status == 'free')
                  Text('Free', style: t.bodyMedium?.copyWith(color: color))
                else
                  Text(
                    rupees(state!.runningTotalPaise),
                    style: t.titleMedium?.copyWith(
                      color: color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
