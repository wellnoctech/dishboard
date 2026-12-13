import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Recent orders of any status, to find a bill and reprint it.
class OrdersScreen extends ConsumerStatefulWidget {
  const OrdersScreen({super.key});
  @override
  ConsumerState<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends ConsumerState<OrdersScreen> {
  String? _status;
  Future<List<OrderDto>>? _future;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _future = ref
        .read(hubApiProvider)
        .recentOrders(status: _status, limit: 200);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Orders'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => setState(_load),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(8),
              children: [
                for (final s in const [
                  (null, 'All'),
                  ('open', 'Open'),
                  ('billed', 'Billed'),
                  ('paid', 'Paid'),
                  ('voided', 'Voided'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(s.$2),
                      selected: _status == s.$1,
                      onSelected: (_) => setState(() {
                        _status = s.$1;
                        _load();
                      }),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<OrderDto>>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.hasError) {
                  return ErrorRetry(snap.error!, () => setState(_load));
                }
                final orders = snap.data!;
                if (orders.isEmpty) return const Empty('No orders');
                return ListView.separated(
                  itemCount: orders.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final o = orders[i];
                    return ListTile(
                      leading: CircleAvatar(child: Text('${o.orderNo}')),
                      title: Text(
                        '${o.invoiceNo ?? 'Order ${o.orderNo}'} · ${o.type == 'dineIn' ? 'Dine in' : o.type}',
                      ),
                      subtitle: Text(
                        [
                          '${o.liveItems.length} items',
                          if (o.customerName != null) o.customerName!,
                          if (o.waiterName != null) o.waiterName!,
                          if (o.createdAt != null) clockTime(o.createdAt!),
                        ].join(' · '),
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            rupees(o.totals.grandTotalPaise),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            o.status,
                            style: TextStyle(
                              color: switch (o.status) {
                                'paid' => StatusColors.free,
                                'voided' => StatusColors.danger,
                                'billed' => StatusColors.billed,
                                _ => StatusColors.occupied,
                              },
                            ),
                          ),
                        ],
                      ),
                      onTap: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => OrderScreen(orderId: o.id),
                          ),
                        );
                        if (mounted) setState(_load);
                      },
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
