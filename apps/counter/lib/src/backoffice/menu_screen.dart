import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:dishboard_ui/dishboard_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../runtime.dart';

/// Categories on the left, the items of the chosen category on the right.
class MenuScreen extends ConsumerStatefulWidget {
  const MenuScreen({super.key});
  @override
  ConsumerState<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends ConsumerState<MenuScreen> {
  List<Category> _cats = [];
  List<MenuItem> _all = [];
  String? _catId; // null = every category
  bool _loading = true;
  String _search = '';
  _Show _show = _Show.all;
  _Diet _diet = _Diet.any;

  void _update(VoidCallback f) => setState(f);

  CatalogRepo get _repo => ref.read(hubProvider).catalog;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool changed = true}) async {
    final cats = await _repo.categories(includeInactive: true);
    final id = cats.any((c) => c.id == _catId) ? _catId : null;
    final items = await _repo.items(includeInactive: true);
    if (mounted) {
      setState(() {
        _cats = cats;
        _catId = id;
        _all = items;
        _loading = false;
      });
      // Phones showing the menu pick up the change straight away.
      if (changed) ref.read(hubProvider).emit(const HubEvent('menu'));
    }
  }

  /// The items on show: category, stock/hidden state, veg/non-veg and search.
  List<MenuItem> get _items {
    final s = _search.trim().toLowerCase();
    return [
      for (final i in _all)
        if ((_catId == null || i.categoryId == _catId) &&
            switch (_show) {
              _Show.all => true,
              _Show.available => i.active && i.available,
              _Show.outOfStock => i.active && !i.available,
              _Show.hidden => !i.active,
            } &&
            switch (_diet) {
              _Diet.any => true,
              _Diet.veg => i.isVeg,
              _Diet.nonVeg => !i.isVeg,
            } &&
            (s.isEmpty ||
                i.name.toLowerCase().contains(s) ||
                (i.localName ?? '').toLowerCase().contains(s) ||
                (i.code ?? '').toLowerCase().startsWith(s)))
          i,
    ];
  }

  Future<void> _addCategory() async {
    final name = await askText(
      context,
      title: 'New category',
      hint: 'Biryani',
      required: true,
    );
    if (name == null) return;
    final c = await _repo.addCategory(name, sortOrder: _cats.length);
    _catId = c.id;
    await _load();
  }

  Future<void> _renameCategory(Category c) async {
    final name = await askText(
      context,
      title: 'Rename category',
      initial: c.name,
      required: true,
    );
    if (name == null) return;
    await _repo.updateCategory(c.id, name: name);
    await _load();
  }

  Future<void> _deleteCategory(Category c) async {
    final n = _all.where((i) => i.categoryId == c.id).length;
    if (!mounted) return;
    final ok = await confirm(
      context,
      'Delete ${c.name}?',
      n == 0 ? 'This category is empty.' : 'Its $n items will be hidden too.',
      yes: 'Delete',
      danger: true,
    );
    if (!ok) return;
    for (final i in _all.where((i) => i.categoryId == c.id)) {
      await _repo.deleteItem(i.id);
    }
    await _repo.deleteCategory(c.id);
    await _load();
  }

  Future<void> _editItem([MenuItem? item]) async {
    if (_cats.isEmpty) return;
    final printers = await _repo.printers(purpose: 'kitchen');
    final priceCats = await _repo.priceCategories();
    final existing = <String, int>{};
    if (item != null) {
      for (final pc in priceCats) {
        final p = await _repo.effectivePrice(item, pc.id);
        if (p != item.pricePaise) existing[pc.id] = p;
      }
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => _ItemDialog(
        repo: _repo,
        categories: _cats,
        categoryId: item?.categoryId ?? _catId ?? _cats.first.id,
        item: item,
        printers: printers,
        priceCategories: priceCats,
        existingOverrides: existing,
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final selected = _cats.where((c) => c.id == _catId).firstOrNull;
    final items = _items;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Menu'),
        actions: [
          if (_cats.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton.icon(
                key: const Key('add-item'),
                onPressed: () => _editItem(),
                icon: const Icon(Icons.add),
                label: const Text('Add item'),
              ),
            ),
        ],
      ),
      body: Row(
        children: [
          SizedBox(
            width: 260,
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    children: [
                      ListTile(
                        key: const Key('cat-all'),
                        selected: _catId == null,
                        leading: const Icon(Icons.apps),
                        title: const Text('All items'),
                        trailing: Text('${_all.length}'),
                        onTap: () => setState(() => _catId = null),
                      ),
                      for (final c in _cats)
                        ListTile(
                          selected: c.id == _catId,
                          title: Text(c.name),
                          onTap: () => setState(() => _catId = c.id),
                          trailing: PopupMenuButton<String>(
                            onSelected: (a) => a == 'rename'
                                ? _renameCategory(c)
                                : _deleteCategory(c),
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'rename',
                                child: Text('Rename'),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text('Delete'),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: OutlinedButton.icon(
                    key: const Key('add-category'),
                    onPressed: _addCategory,
                    icon: const Icon(Icons.add),
                    label: const Text('Add category'),
                  ),
                ),
              ],
            ),
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: _cats.isEmpty
                ? const Empty(
                    'Add a category to begin',
                    icon: Icons.restaurant_menu,
                  )
                : Column(
                    children: [
                      _filters(),
                      const Divider(height: 1),
                      Expanded(
                        child: items.isEmpty
                            ? Empty(
                                _all.isEmpty ||
                                        (_catId != null &&
                                            _search.isEmpty &&
                                            _show == _Show.all &&
                                            _diet == _Diet.any)
                                    ? 'No items in ${selected?.name ?? 'the menu'} yet'
                                    : 'No items match these filters',
                                icon: Icons.search_off,
                              )
                            : ListView.separated(
                                itemCount: items.length,
                                separatorBuilder: (_, _) =>
                                    const Divider(height: 1),
                                itemBuilder: (_, i) => _row(items[i]),
                              ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

extension on _MenuScreenState {
  Widget _filters() {
    final outCount = _all.where((i) => i.active && !i.available).length;
    final hiddenCount = _all.where((i) => !i.active).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: 240,
            child: TextField(
              key: const Key('menu-search'),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search name or code',
                isDense: true,
              ),
              onChanged: (v) => _update(() => _search = v),
            ),
          ),
          for (final s in _Show.values)
            ChoiceChip(
              key: Key('show-${s.name}'),
              label: Text(switch (s) {
                _Show.all => 'All',
                _Show.available => 'Available',
                _Show.outOfStock => 'Out of stock ($outCount)',
                _Show.hidden => 'Hidden ($hiddenCount)',
              }),
              selected: _show == s,
              onSelected: (_) => _update(() => _show = s),
            ),
          const SizedBox(width: 8),
          for (final d in _Diet.values)
            ChoiceChip(
              key: Key('diet-${d.name}'),
              label: Text(switch (d) {
                _Diet.any => 'Veg & non-veg',
                _Diet.veg => 'Veg',
                _Diet.nonVeg => 'Non-veg',
              }),
              selected: _diet == d,
              onSelected: (_) => _update(() => _diet = d),
            ),
        ],
      ),
    );
  }

  Widget _row(MenuItem it) {
    final cat = _cats.where((c) => c.id == it.categoryId).firstOrNull;
    return ListTile(
      leading: Icon(
        Icons.stop_circle_outlined,
        color: it.isVeg ? StatusColors.free : StatusColors.danger,
      ),
      title: Text(it.name),
      subtitle: Text(
        [
          if (_catId == null && cat != null) cat.name,
          if (it.localName != null) it.localName!,
          if (it.code != null) 'Code ${it.code}',
          if (!it.active) 'Hidden',
        ].join(' · '),
      ),
      onTap: () => _editItem(it),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            rupees(it.pricePaise),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(width: 16),
          Tooltip(
            message: it.available ? 'Available' : 'Out of stock',
            child: Switch(
              value: it.available,
              onChanged: (v) async {
                await _repo.updateItem(it.id, available: v);
                await _load();
              },
            ),
          ),
        ],
      ),
    );
  }
}

enum _Show { all, available, outOfStock, hidden }

enum _Diet { any, veg, nonVeg }

class _ItemDialog extends StatefulWidget {
  const _ItemDialog({
    required this.repo,
    required this.categories,
    required this.categoryId,
    required this.item,
    required this.printers,
    required this.priceCategories,
    required this.existingOverrides,
  });
  final CatalogRepo repo;
  final List<Category> categories;
  final String categoryId;
  final MenuItem? item;
  final List<Printer> printers;
  final List<PriceCategory> priceCategories;
  final Map<String, int> existingOverrides;

  @override
  State<_ItemDialog> createState() => _ItemDialogState();
}

class _ItemDialogState extends State<_ItemDialog> {
  late final _name = TextEditingController(text: widget.item?.name);
  late final _local = TextEditingController(text: widget.item?.localName);
  late final _code = TextEditingController(text: widget.item?.code);
  late final _price = TextEditingController(
    text: widget.item == null ? '' : _fmt(widget.item!.pricePaise),
  );
  late final _tax = TextEditingController(
    text: widget.item == null ? '0' : '${widget.item!.taxRateBp / 100}',
  );
  late final Map<String, TextEditingController> _overrides = {
    for (final pc in widget.priceCategories)
      pc.id: TextEditingController(
        text: widget.existingOverrides[pc.id] == null
            ? ''
            : _fmt(widget.existingOverrides[pc.id]!),
      ),
  };
  late String _cat = widget.categoryId;
  late bool _veg = widget.item?.isVeg ?? false;
  late bool _hidden = !(widget.item?.active ?? true);
  late String? _printer = widget.item?.kitchenPrinterId;
  String? _error;

  static String _fmt(int p) =>
      p % 100 == 0 ? '${p ~/ 100}' : (p / 100).toStringAsFixed(2);

  Future<void> _save() async {
    final name = _name.text.trim();
    final price = parseRupees(_price.text);
    if (name.isEmpty) return setState(() => _error = 'Enter a name');
    if (_price.text.trim().isEmpty) {
      return setState(() => _error = 'Enter a price');
    }
    final taxBp = ((double.tryParse(_tax.text) ?? 0) * 100).round();
    final r = widget.repo;
    final localName = _local.text.trim().isEmpty ? null : _local.text.trim();
    final code = _code.text.trim().isEmpty ? null : _code.text.trim();
    String id;
    if (widget.item == null) {
      final i = await r.addItem(
        categoryId: _cat,
        name: name,
        localName: localName,
        code: code,
        pricePaise: price,
        taxRateBp: taxBp,
        isVeg: _veg,
        kitchenPrinterId: _printer,
      );
      id = i.id;
    } else {
      id = widget.item!.id;
      await r.updateItem(
        id,
        name: name,
        localName: localName ?? '',
        code: code ?? '',
        categoryId: _cat,
        pricePaise: price,
        taxRateBp: taxBp,
        isVeg: _veg,
        kitchenPrinterId: _printer,
        active: !_hidden,
      );
    }
    for (final e in _overrides.entries) {
      if (e.value.text.trim().isNotEmpty) {
        await r.setItemPrice(id, e.key, parseRupees(e.value.text));
      }
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.item == null ? 'New item' : 'Edit item'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const Key('item-name'),
                controller: _name,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Name'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _local,
                decoration: const InputDecoration(
                  labelText: 'Name in Malayalam (optional)',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('item-price'),
                      controller: _price,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Price',
                        prefixText: '₹ ',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _code,
                      decoration: const InputDecoration(
                        labelText: 'Quick code (optional)',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _cat,
                decoration: const InputDecoration(labelText: 'Category'),
                items: [
                  for (final c in widget.categories)
                    DropdownMenuItem(value: c.id, child: Text(c.name)),
                ],
                onChanged: (v) => setState(() => _cat = v!),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                initialValue: _printer,
                decoration: const InputDecoration(
                  labelText: 'Kitchen printer for KOT',
                ),
                items: [
                  const DropdownMenuItem(
                    value: null,
                    child: Text('Default kitchen printer'),
                  ),
                  for (final p in widget.printers)
                    DropdownMenuItem(value: p.id, child: Text(p.name)),
                ],
                onChanged: (v) => setState(() => _printer = v),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _tax,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'GST rate',
                  suffixText: '%',
                  helperText:
                      'Used only when GST is switched on in Billing and tax',
                ),
              ),
              for (final pc in widget.priceCategories) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _overrides[pc.id],
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText:
                        '${pc.name} price (leave empty to use the normal price)',
                    prefixText: '₹ ',
                  ),
                ),
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Vegetarian'),
                value: _veg,
                onChanged: (v) => setState(() => _veg = v),
              ),
              if (widget.item != null)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Hide from the menu'),
                  value: _hidden,
                  onChanged: (v) => setState(() => _hidden = v),
                ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('item-save'),
          onPressed: _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
