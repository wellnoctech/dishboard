import 'dart:io';

import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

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
    this.items,
  );
  final SalesSummary summary;
  final List<KeyedTotal> byMethod;
  final List<KeyedTotal> byCategory;
  final List<KeyedTotal> byWaiter;
  final List<ItemSales> top;
  final List<KeyedTotal> byHour;
  final List<KeyedTotal> byDay;
  final List<KeyedTotal> byType;
  final List<ItemReportRow> items;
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
  ReportFilter _filter = ReportFilter.none;
  List<StaffData> _staff = [];
  late String _from;
  late String _to;

  @override
  void initState() {
    super.initState();
    _apply('today');
    ref.read(hubProvider).access.listStaff(includeInactive: true).then((s) {
      if (mounted) setState(() => _staff = s);
    });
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

  Future<_Data> _fetch(ReportRepo r, int offset) async {
    final f = _filter;
    return _Data(
      await r.summary(_from, _to, f: f),
      await r.byPaymentMethod(_from, _to, f: f),
      await r.byCategory(_from, _to, f: f),
      await r.byWaiter(_from, _to, f: f),
      await r.topItems(_from, _to, f: f, limit: 10),
      await r.byHour(_from, _to, f: f, utcOffsetMinutes: offset),
      await r.byDay(_from, _to, f: f),
      await r.byOrderType(_from, _to, f: f),
      await r.itemReport(_from, _to, f: f),
    );
  }

  void _setFilter(ReportFilter f) {
    setState(() => _filter = f);
    _apply(_range);
  }

  /// Saves rows as a spreadsheet-friendly CSV and says where it went.
  Future<void> _export(String name, List<List<Object>> rows) async {
    final dir = Directory(
      '${(await getApplicationDocumentsDirectory()).path}/DishBoard Reports',
    );
    await dir.create(recursive: true);
    final file = File('${dir.path}/$name-$_from-to-$_to.csv');
    await file.writeAsString('\uFEFF${toCsv(rows)}');
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Saved ${file.path}')));
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Reports'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Overview'),
              Tab(text: 'Items'),
              Tab(text: 'Days'),
            ],
          ),
        ),
        body: Column(
          children: [
            _controls(),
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
                  if (d.summary.orders == 0) {
                    return const Empty(
                      'No paid orders in this period',
                      icon: Icons.bar_chart,
                    );
                  }
                  return TabBarView(
                    children: [
                      _overview(d),
                      _ItemsTab(
                        key: ValueKey(
                          '$_from$_to${_filter.orderType}${_filter.waiterId}',
                        ),
                        rows: d.items,
                        onExport: (rows) => _export('items', rows),
                      ),
                      _daysTab(d),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _controls() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final r in const [
            ('today', 'Today'),
            ('yesterday', 'Yesterday'),
            ('week', 'Last 7 days'),
            ('month', 'Last 30 days'),
          ])
            ChoiceChip(
              label: Text(r.$2),
              selected: _range == r.$1,
              onSelected: (_) => _apply(r.$1),
            ),
          ChoiceChip(
            label: Text(_range == 'custom' ? '$_from to $_to' : 'Pick dates'),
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
          const SizedBox(width: 12),
          DropdownButton<String?>(
            key: const Key('filter-type'),
            value: _filter.orderType,
            hint: const Text('All order types'),
            onChanged: (v) => _setFilter(
              ReportFilter(orderType: v, waiterId: _filter.waiterId),
            ),
            items: const [
              DropdownMenuItem(value: null, child: Text('All order types')),
              DropdownMenuItem(value: 'dineIn', child: Text('Dine-in')),
              DropdownMenuItem(value: 'takeaway', child: Text('Takeaway')),
              DropdownMenuItem(value: 'delivery', child: Text('Delivery')),
            ],
          ),
          DropdownButton<String?>(
            key: const Key('filter-waiter'),
            value: _filter.waiterId,
            hint: const Text('All staff'),
            onChanged: (v) => _setFilter(
              ReportFilter(orderType: _filter.orderType, waiterId: v),
            ),
            items: [
              const DropdownMenuItem(value: null, child: Text('All staff')),
              for (final s in _staff)
                DropdownMenuItem(value: s.id, child: Text(s.name)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _overview(_Data d) {
    final s = d.summary;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _Stat('Sales', rupees(s.sales), key: const Key('stat-sales')),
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
                KeyedTotal(_hour(int.parse(h.key)), h.count, h.amount),
          ], money: true),
        ),
        _Section('Payment methods', _Bars(d.byMethod, money: true)),
        _Section('Order types', _Bars(d.byType, money: true)),
        _Section('Categories', _Bars(d.byCategory, money: true)),
        _Section('Waiters', _Bars(d.byWaiter, money: true)),
        _Section(
          'Top items',
          _Bars(
            [for (final i in d.top) KeyedTotal(i.name, i.quantity, i.revenue)],
            money: true,
            showCount: true,
          ),
        ),
      ],
    );
  }

  /// One row per business day with a total at the bottom.
  Widget _daysTab(_Data d) {
    final days = d.byDay;
    final orders = days.fold<int>(0, (a, r) => a + r.count);
    final sales = days.fold<int>(0, (a, r) => a + r.amount);
    final export = <List<Object>>[
      ['Date', 'Orders', 'Sales', 'Average bill'],
      for (final r in days)
        [
          r.key,
          r.count,
          _rs(r.amount),
          _rs(r.count == 0 ? 0 : (r.amount / r.count).round()),
        ],
      [
        'Total',
        orders,
        _rs(sales),
        _rs(orders == 0 ? 0 : (sales / orders).round()),
      ],
    ];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: OutlinedButton.icon(
            key: const Key('export-days'),
            onPressed: () => _export('days', export),
            icon: const Icon(Icons.download),
            label: const Text('Export CSV'),
          ),
        ),
        DataTable(
          columns: const [
            DataColumn(label: Text('Date')),
            DataColumn(label: Text('Orders'), numeric: true),
            DataColumn(label: Text('Sales'), numeric: true),
            DataColumn(label: Text('Average bill'), numeric: true),
          ],
          rows: [
            for (final r in days)
              DataRow(
                cells: [
                  DataCell(Text(r.key)),
                  DataCell(Text('${r.count}')),
                  DataCell(Text(rupees(r.amount))),
                  DataCell(
                    Text(
                      rupees(r.count == 0 ? 0 : (r.amount / r.count).round()),
                    ),
                  ),
                ],
              ),
            DataRow(
              cells: [
                const DataCell(
                  Text('Total', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                DataCell(Text('$orders')),
                DataCell(Text(rupees(sales))),
                DataCell(
                  Text(rupees(orders == 0 ? 0 : (sales / orders).round())),
                ),
              ],
            ),
          ],
        ),
      ],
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

String _rs(int paise) => (paise / 100).toStringAsFixed(2);

/// Rows to CSV text: quotes anything with a comma, quote or line break.
String toCsv(List<List<Object>> rows) {
  String cell(Object v) {
    final s = '$v';
    return s.contains(RegExp('[",\\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
  }

  return '${rows.map((r) => r.map(cell).join(',')).join('\n')}\n';
}

enum _Sort { quantity, revenue, name, category }

/// Product-wise report: what sold, how much, searchable and sortable.
class _ItemsTab extends StatefulWidget {
  const _ItemsTab({super.key, required this.rows, required this.onExport});
  final List<ItemReportRow> rows;
  final void Function(List<List<Object>> rows) onExport;

  @override
  State<_ItemsTab> createState() => _ItemsTabState();
}

class _ItemsTabState extends State<_ItemsTab> {
  _Sort _sort = _Sort.quantity;
  bool _ascending = false;
  String _search = '';
  String? _category;

  List<ItemReportRow> get _rows {
    final s = _search.trim().toLowerCase();
    final out = [
      for (final r in widget.rows)
        if ((_category == null || r.category == _category) &&
            (s.isEmpty || r.name.toLowerCase().contains(s)))
          r,
    ];
    int cmp(ItemReportRow a, ItemReportRow b) => switch (_sort) {
      _Sort.quantity => a.quantity.compareTo(b.quantity),
      _Sort.revenue => a.revenue.compareTo(b.revenue),
      _Sort.name => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      _Sort.category => a.category.compareTo(b.category),
    };
    out.sort((a, b) => _ascending ? cmp(a, b) : cmp(b, a));
    return out;
  }

  void _sortBy(_Sort s) => setState(() {
    if (_sort == s) {
      _ascending = !_ascending;
    } else {
      _sort = s;
      _ascending = s == _Sort.name || s == _Sort.category;
    }
  });

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final categories = {for (final r in widget.rows) r.category}.toList()
      ..sort();
    final totalQty = rows.fold<int>(0, (a, r) => a + r.quantity);
    final totalRev = rows.fold<int>(0, (a, r) => a + r.revenue);
    final idx = switch (_sort) {
      _Sort.name => 0,
      _Sort.category => 1,
      _Sort.quantity => 2,
      _Sort.revenue => 4,
    };
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 240,
              child: TextField(
                key: const Key('item-report-search'),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search item',
                  isDense: true,
                ),
                onChanged: (v) => setState(() => _search = v),
              ),
            ),
            DropdownButton<String?>(
              key: const Key('item-report-category'),
              value: _category,
              onChanged: (v) => setState(() => _category = v),
              items: [
                const DropdownMenuItem(
                  value: null,
                  child: Text('All categories'),
                ),
                for (final c in categories)
                  DropdownMenuItem(value: c, child: Text(c)),
              ],
            ),
            OutlinedButton.icon(
              key: const Key('export-items'),
              onPressed: () => widget.onExport([
                [
                  'Item',
                  'Category',
                  'Quantity sold',
                  'Bills',
                  'Sales',
                  'Average price',
                  'Share of sales %',
                  'Cancelled',
                ],
                for (final r in rows)
                  [
                    r.name,
                    r.category,
                    r.quantity,
                    r.orders,
                    _rs(r.revenue),
                    _rs(r.averagePrice),
                    totalRev == 0
                        ? '0.0'
                        : (r.revenue * 100 / totalRev).toStringAsFixed(1),
                    r.cancelled,
                  ],
              ]),
              icon: const Icon(Icons.download),
              label: const Text('Export CSV'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '${rows.length} items · $totalQty portions · ${rupees(totalRev)} '
          '(before discount and tax)',
        ),
        const SizedBox(height: 8),
        if (rows.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('No items match'),
          )
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              sortColumnIndex: idx,
              sortAscending: _ascending,
              columns: [
                DataColumn(
                  label: const Text('Item'),
                  onSort: (_, _) => _sortBy(_Sort.name),
                ),
                DataColumn(
                  label: const Text('Category'),
                  onSort: (_, _) => _sortBy(_Sort.category),
                ),
                DataColumn(
                  label: const Text('Sold'),
                  numeric: true,
                  onSort: (_, _) => _sortBy(_Sort.quantity),
                ),
                const DataColumn(label: Text('Bills'), numeric: true),
                DataColumn(
                  label: const Text('Sales'),
                  numeric: true,
                  onSort: (_, _) => _sortBy(_Sort.revenue),
                ),
                const DataColumn(label: Text('Avg price'), numeric: true),
                const DataColumn(label: Text('Share'), numeric: true),
                const DataColumn(label: Text('Cancelled'), numeric: true),
              ],
              rows: [
                for (final r in rows)
                  DataRow(
                    cells: [
                      DataCell(Text(r.name)),
                      DataCell(Text(r.category)),
                      DataCell(
                        Text(
                          '${r.quantity}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      DataCell(Text('${r.orders}')),
                      DataCell(Text(rupees(r.revenue))),
                      DataCell(Text(rupees(r.averagePrice))),
                      DataCell(
                        Text(
                          totalRev == 0
                              ? '-'
                              : '${(r.revenue * 100 / totalRev).toStringAsFixed(1)}%',
                        ),
                      ),
                      DataCell(Text(r.cancelled == 0 ? '-' : '${r.cancelled}')),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
