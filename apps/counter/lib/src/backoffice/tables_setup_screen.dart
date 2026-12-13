import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../runtime.dart';

/// Floors (halls) with their tables, and price categories such as AC.
class TablesSetupScreen extends ConsumerStatefulWidget {
  const TablesSetupScreen({super.key});
  @override
  ConsumerState<TablesSetupScreen> createState() => _TablesSetupScreenState();
}

class _TablesSetupScreenState extends ConsumerState<TablesSetupScreen> {
  List<Floor> _floors = [];
  List<PriceCategory> _priceCats = [];
  Map<String, List<DiningTable>> _tables = {};
  bool _loading = true;

  CatalogRepo get _repo => ref.read(hubProvider).catalog;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final floors = await _repo.floors();
    final pcs = await _repo.priceCategories();
    final all = await _repo.tables();
    if (mounted) {
      setState(() {
        _floors = floors;
        _priceCats = pcs;
        _tables = {
          for (final f in floors)
            f.id: all.where((t) => t.floorId == f.id).toList(),
        };
        _loading = false;
      });
    }
  }

  Future<void> _addPriceCategory() async {
    final n = await askText(
      context,
      title: 'New price category',
      hint: 'AC',
      required: true,
    );
    if (n == null) return;
    await _repo.addPriceCategory(n);
    await _load();
  }

  Future<void> _editFloor([Floor? f]) async {
    final name = TextEditingController(text: f?.name);
    String? pc = f?.priceCategoryId;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(f == null ? 'New floor' : 'Edit floor'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const Key('floor-name'),
                controller: name,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Name',
                  hintText: 'AC Hall',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                initialValue: pc,
                decoration: const InputDecoration(labelText: 'Pricing'),
                items: [
                  const DropdownMenuItem(
                    value: null,
                    child: Text('Normal prices'),
                  ),
                  for (final p in _priceCats)
                    DropdownMenuItem(
                      value: p.id,
                      child: Text('${p.name} prices'),
                    ),
                ],
                onChanged: (v) => set(() => pc = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('floor-save'),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    if (f == null) {
      await _repo.addFloor(
        name.text,
        priceCategoryId: pc,
        sortOrder: _floors.length,
      );
    } else {
      await _repo.updateFloor(f.id, name: name.text, priceCategoryId: pc);
    }
    await _load();
  }

  Future<void> _addTables(Floor f) async {
    final prefix = TextEditingController(text: 'T');
    final count = TextEditingController(text: '1');
    final seats = TextEditingController(text: '4');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Add tables to ${f.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('tbl-prefix'),
              controller: prefix,
              decoration: const InputDecoration(
                labelText: 'Name prefix',
                helperText: 'Tables are named T1, T2, T3...',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('tbl-count'),
              controller: count,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'How many'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: seats,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Seats each'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('tbl-add'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final n = (int.tryParse(count.text) ?? 0).clamp(0, 100);
    var next = (_tables[f.id]?.length ?? 0) + 1;
    var made = 0;
    var guard = 0;
    while (made < n && guard++ < 1000) {
      try {
        await _repo.addTable(
          f.id,
          '${prefix.text.trim()}$next',
          seats: int.tryParse(seats.text) ?? 4,
          sortOrder: next,
        );
        made++;
      } on StateError {
        // name already used, try the next number
      }
      next++;
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Floors and tables'),
        actions: [
          TextButton.icon(
            onPressed: _addPriceCategory,
            icon: const Icon(Icons.sell_outlined),
            label: Text(
              _priceCats.isEmpty
                  ? 'Add price category (e.g. AC)'
                  : 'Price categories: ${_priceCats.map((p) => p.name).join(', ')}',
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: FilledButton.icon(
              key: const Key('add-floor'),
              onPressed: () => _editFloor(),
              icon: const Icon(Icons.add),
              label: const Text('Add floor'),
            ),
          ),
        ],
      ),
      body: _floors.isEmpty
          ? const Empty(
              'Add a floor, then its tables',
              icon: Icons.table_restaurant,
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final f in _floors)
                  Card(
                    margin: const EdgeInsets.only(bottom: 16),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                f.name,
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              const SizedBox(width: 12),
                              if (f.priceCategoryId != null)
                                Chip(
                                  label: Text(
                                    '${_priceCats.where((p) => p.id == f.priceCategoryId).firstOrNull?.name ?? ''} prices',
                                  ),
                                ),
                              const Spacer(),
                              TextButton(
                                onPressed: () => _editFloor(f),
                                child: const Text('Edit'),
                              ),
                              FilledButton.tonalIcon(
                                key: Key('add-tables-${f.name}'),
                                onPressed: () => _addTables(f),
                                icon: const Icon(Icons.add),
                                label: const Text('Add tables'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final t
                                  in _tables[f.id] ?? const <DiningTable>[])
                                InputChip(
                                  label: Text('${t.name} · ${t.seats}'),
                                  onDeleted: () async {
                                    await _repo.deleteTable(t.id);
                                    await _load();
                                  },
                                ),
                              if ((_tables[f.id] ?? const []).isEmpty)
                                const Text('No tables yet'),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
