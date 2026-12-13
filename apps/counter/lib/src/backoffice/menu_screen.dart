import 'package:dishboard_data/dishboard_data.dart';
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
  List<MenuItem> _items = [];
  String? _catId;
  bool _loading = true;

  CatalogRepo get _repo => ref.read(hubProvider).catalog;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final cats = await _repo.categories(includeInactive: true);
    final id = _catId != null && cats.any((c) => c.id == _catId)
        ? _catId
        : cats.firstOrNull?.id;
    final items = id == null
        ? <MenuItem>[]
        : await _repo.items(categoryId: id, includeInactive: true);
    if (mounted) {
      setState(() {
        _cats = cats;
        _catId = id;
        _items = items;
        _loading = false;
      });
    }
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
    final n = (await _repo.items(
      categoryId: c.id,
      includeInactive: true,
    )).length;
    if (!mounted) return;
    final ok = await confirm(
      context,
      'Delete ${c.name}?',
      n == 0 ? 'This category is empty.' : 'Its $n items will be hidden too.',
      yes: 'Delete',
      danger: true,
    );
    if (!ok) return;
    for (final i in await _repo.items(
      categoryId: c.id,
      includeInactive: true,
    )) {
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
        categoryId: item?.categoryId ?? _catId!,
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
                      for (final c in _cats)
                        ListTile(
                          selected: c.id == _catId,
                          title: Text(c.name),
                          onTap: () {
                            _catId = c.id;
                            _load();
                          },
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
            child: selected == null
                ? const Empty(
                    'Add a category to begin',
                    icon: Icons.restaurant_menu,
                  )
                : _items.isEmpty
                ? Empty('No items in ${selected.name} yet')
                : ListView.separated(
                    itemCount: _items.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final it = _items[i];
                      return ListTile(
                        leading: Icon(
                          Icons.stop_circle_outlined,
                          color: it.isVeg
                              ? StatusColors.free
                              : StatusColors.danger,
                        ),
                        title: Text(it.name),
                        subtitle: Text(
                          [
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
                              message: it.available
                                  ? 'Available'
                                  : 'Out of stock',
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
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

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
