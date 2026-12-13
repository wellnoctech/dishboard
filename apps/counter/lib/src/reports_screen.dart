import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'runtime.dart';

class _Data {
  _Data(
    this.summary,
    this.byMethod,
    this.byCategory,
    this.byWaiter,
    this.top,
    this.byHour,
    this.byDay,
    this.byType,
  );
  final SalesSummary summary;
  final List<KeyedTotal> byMethod;
  final List<KeyedTotal> byCategory;
  final List<KeyedTotal> byWaiter;
  final List<ItemSales> top;
  final List<KeyedTotal> byHour;
  final List<KeyedTotal> byDay;
  final List<KeyedTotal> byType;
}

/// Sales reports for a range of business days.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});
  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  String _range = 'today';
  DateTimeRange? _custom;
  Future<_Data>? _future;
  late String _from;
  late String _to;

  @override
  void initState() {
    super.initState();
    _apply('today');
  }

  String _fmt(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _apply(String range, {DateTimeRange? custom}) async {
    final hub = ref.read(hubProvider);
    final s = await hub.settings.load();
    final todayStr = businessDateFor(
      hub.now,
      utcOffsetMinutes: s.utcOffsetMinutes,
      cutoverHour: s.cutoverHour,
    );
    final today = DateTime.parse(todayStr);
    var from = today, to = today;
    switch (range) {
      case 'yesterday':
        from = to = today.subtract(const Duration(days: 1));
      case 'week':
        from = today.subtract(const Duration(days: 6));
      case 'month':
        from = today.subtract(const Duration(days: 29));
      case 'custom':
        if (custom != null) {
          from = custom.start;
          to = custom.end;
        }
    }
    _from = _fmt(from);
    _to = _fmt(to);
    final r = hub.reports;
    setState(() {
      _range = range;
      _custom = custom ?? _custom;
      _future = _fetch(r, s.utcOffsetMinutes);
    });
  }

  Future<_Data> _fetch(ReportRepo r, int offset) async => _Data(
    await r.summary(_from, _to),
    await r.byPaymentMethod(_from, _to),
    await r.byCategory(_from, _to),
    await r.byWaiter(_from, _to),
    await r.topItems(_from, _to, limit: 10),
    await r.byHour(_from, _to, utcOffsetMinutes: offset),
    await r.byDay(_from, _to),
    await r.byOrderType(_from, _to),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Reports')),
      body: Column(
        children: [
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(8),
              children: [
                for (final r in const [
                  ('today', 'Today'),
                  ('yesterday', 'Yesterday'),
                  ('week', 'Last 7 days'),
                  ('month', 'Last 30 days'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(r.$2),
                      selected: _range == r.$1,
                      onSelected: (_) => _apply(r.$1),
                    ),
                  ),
                ChoiceChip(
                  label: Text(
                    _range == 'custom' ? '$_from to $_to' : 'Pick dates',
                  ),
                  selected: _range == 'custom',
                  onSelected: (_) async {
                    final picked = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2024),
                      lastDate: DateTime.now().add(const Duration(days: 1)),
                      initialDateRange: _custom,
                    );
                    if (picked != null) _apply('custom', custom: picked);
                  },
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<_Data>(
              future: _future,
              builder: (ctx, snap) {
                if (!snap.hasData) {
                  if (snap.hasError) {
                    return ErrorRetry(snap.error!, () => _apply(_range));
                  }
                  return const Center(child: CircularProgressIndicator());
                }
                final d = snap.data!;
                final s = d.summary;
                if (s.orders == 0) {
                  return const Empty(
                    'No paid orders in this period',
                    icon: Icons.bar_chart,
                  );
                }
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        _Stat(
                          'Sales',
                          rupees(s.sales),
                          key: const Key('stat-sales'),
                        ),
                        _Stat('Orders', '${s.orders}'),
                        _Stat('Average bill', rupees(s.averageOrder)),
                        _Stat('Guests', '${s.guests}'),
                        _Stat('Discounts', rupees(s.discount)),
                        _Stat('Tax collected', rupees(s.tax)),
                        _Stat('Voided orders', '${s.voidedOrders}'),
                        _Stat('Cancelled items', '${s.cancelledItems}'),
                      ],
                    ),
                    const SizedBox(height: 24),
                    if (d.byDay.length > 1)
                      _Section('Sales by day', _Bars(d.byDay, money: true)),
                    _Section(
                      'Busy hours',
                      _Bars([
                        for (final h in d.byHour)
                          if (h.count > 0)
                            KeyedTotal(
                              _hour(int.parse(h.key)),
                              h.count,
                              h.amount,
                            ),
                      ], money: true),
                    ),
                    _Section('Payment methods', _Bars(d.byMethod, money: true)),
                    _Section('Order types', _Bars(d.byType, money: true)),
                    _Section('Categories', _Bars(d.byCategory, money: true)),
                    _Section('Waiters', _Bars(d.byWaiter, money: true)),
                    _Section(
                      'Top items',
                      _Bars(
                        [
                          for (final i in d.top)
                            KeyedTotal(i.name, i.quantity, i.revenue),
                        ],
                        money: true,
                        showCount: true,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  String _hour(int h) {
    final h12 = h % 12 == 0 ? 12 : h % 12;
    return '$h12 ${h < 12 ? 'am' : 'pm'}';
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, {super.key});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SizedBox(
      width: 190,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: t.bodyMedium),
              const SizedBox(height: 4),
              Text(
                value,
                style: t.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.child);
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        child,
      ],
    ),
  );
}

class _Bars extends StatelessWidget {
  const _Bars(this.rows, {this.money = false, this.showCount = false});
  final List<KeyedTotal> rows;
  final bool money;
  final bool showCount;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const Text('Nothing to show');
    final max = rows.map((r) => r.amount).fold<int>(1, (a, b) => b > a ? b : a);
    return Column(
      children: [
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                SizedBox(
                  width: 150,
                  child: Text(r.key, overflow: TextOverflow.ellipsis),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: r.amount / max,
                      minHeight: 14,
                    ),
                  ),
                ),
                SizedBox(
                  width: 150,
                  child: Text(
                    showCount
                        ? '${r.count} × · ${rupees(r.amount)}'
                        : rupees(r.amount),
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
