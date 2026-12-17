import 'dart:async';

import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../prefs.dart';
import '../providers.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/order_dialogs.dart';
import '../widgets/pay_dialog.dart';

/// Taking, sending, billing and paying one order. On a wide screen the menu
/// and the bill sit side by side; on a phone the bill opens from a bar at the
/// bottom.
class OrderScreen extends ConsumerStatefulWidget {
  /// Opens an existing order, or, with [tableId] / [type] and no [orderId],
  /// a new empty order that is only created once the first item is added.
  /// That way looking at a table and leaving leaves no trace.
  const OrderScreen({
    super.key,
    this.orderId,
    this.tableId,
    this.type = 'dineIn',
  }) : assert(orderId != null || tableId != null || type != 'dineIn');
  final String? orderId;
  final String? tableId;
  final String type;

  @override
  ConsumerState<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends ConsumerState<OrderScreen> {
  final _orderN = ValueNotifier<OrderDto?>(null);
  OrderDto? get _order => _orderN.value;
  set _order(OrderDto? v) => _orderN.value = v;
  Object? _error;
  String _search = '';
  String? _categoryId;
  StreamSubscription<HubEvent>? _sub;
  late String? _id = widget.orderId;
  Future<OrderDto?>? _creating;

  HubApi get _api => ref.read(hubApiProvider);
  bool _can(String p) => _api.session.staff.can(p);

  @override
  void initState() {
    super.initState();
    if (_id == null) {
      _order = OrderDto(
        id: '',
        orderNo: 0,
        type: widget.type,
        status: 'open',
        items: const [],
        tableId: widget.tableId,
        totals: const TotalsDto(
          subtotalPaise: 0,
          discountPaise: 0,
          charges: [],
          taxLines: [],
          taxTotalPaise: 0,
          roundOffPaise: 0,
          grandTotalPaise: 0,
        ),
      );
    } else {
      _reload();
    }
    _sub = _api.events().listen((e) {
      // The menu changed (an item went out of stock, a price moved...).
      if (e.type == 'menu') ref.invalidate(menuProvider);
      if (e.type == 'order' && _id != null && e.orderId == _id) _reload();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _orderN.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    try {
      final o = await _api.order(_id!);
      if (mounted) {
        setState(() {
          _order = o;
          _error = null;
        });
      }
    } on HubException catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  /// Creates the real order the first time something is added to a draft.
  Future<OrderDto?> _materialize() {
    return _creating ??= () async {
      final o = await guarded(
        context,
        () => _api.openOrder(tableId: widget.tableId, type: widget.type),
      );
      if (o != null) _id = o.id;
      if (o == null) _creating = null; // allow another try
      return o;
    }();
  }

  /// Runs an action that returns the updated order.
  Future<void> _act(Future<OrderDto> Function() action) async {
    final o = await guarded(context, action);
    if (o != null && mounted) setState(() => _order = o);
  }

  String? _priceCategory(MenuDto menu, OrderDto o) {
    final tableId = o.tableId;
    if (tableId == null) return null;
    final table = menu.tables.where((t) => t.id == tableId).firstOrNull;
    final floor = menu.floors.where((f) => f.id == table?.floorId).firstOrNull;
    return floor?.priceCategoryId;
  }

  String _title(MenuDto menu, OrderDto o) {
    final table = menu.tables.where((t) => t.id == o.tableId).firstOrNull;
    final where = table != null
        ? 'Table ${table.name}'
        : (o.type == 'takeaway' ? 'Takeaway' : 'Delivery');
    return o.orderNo == 0
        ? '$where · New order'
        : '$where · Order ${o.orderNo}';
  }

  @override
  Widget build(BuildContext context) {
    final menuAsync = ref.watch(menuProvider);
    final order = _order;
    if (_error != null && order == null) {
      return Scaffold(appBar: AppBar(), body: ErrorRetry(_error!, _reload));
    }
    if (order == null || !menuAsync.hasValue) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final menu = menuAsync.requireValue;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final priceCat = _priceCategory(menu, order);

    final menuPane = _MenuPane(
      menu: menu,
      priceCategoryId: priceCat,
      enabled: order.isOpen && _can('takeOrders'),
      search: _search,
      categoryId: _categoryId,
      onSearch: (v) => setState(() => _search = v),
      onCategory: (v) => setState(() => _categoryId = v),
      onAdd: (item, qty, note) async {
        var id = order.id;
        if (id.isEmpty) {
          final created = await _materialize();
          if (created == null) return;
          id = created.id;
        }
        await _act(() => _api.addItem(id, item.id, quantity: qty, note: note));
      },
      banner: order.isOpen
          ? null
          : (order.isBilled
                ? 'This order is billed. Reopen it to add items.'
                : 'This order is closed.'),
    );
    final cartPane = _CartPane(
      order: order,
      menu: menu,
      can: _can,
      onQty: (i, q) => _act(() => _api.setQuantity(order.id, i.id, q)),
      onNote: (i) async {
        final n = await askText(
          context,
          title: 'Note for ${i.name}',
          initial: i.note,
          hint: 'Less spicy',
        );
        if (n != null) await _act(() => _api.setItemNote(order.id, i.id, n));
      },
      onCancelItem: (i) async {
        final r = await askText(
          context,
          title: 'Cancel ${i.name}?',
          hint: 'Reason',
          required: true,
          confirmLabel: 'Cancel item',
        );
        if (r != null) await _act(() => _api.cancelItem(order.id, i.id, r));
      },
      onSendKot: () => _act(() => _api.sendKot(order.id)),
      onBill: () => _act(() => _api.bill(order.id)),
      onReopen: () => _act(() => _api.reopen(order.id)),
      onPay: _pay,
      onReprint: () async {
        final messenger = ScaffoldMessenger.of(context);
        await guarded(context, () => _api.reprintBill(order.id));
        if (mounted) {
          messenger.showSnackBar(
            const SnackBar(content: Text('Bill sent to printer')),
          );
        }
      },
      onWaiterBill: () async {
        final messenger = ScaffoldMessenger.of(context);
        var ok = true;
        await guarded(context, () async {
          try {
            await _api.printWaiterBill(order.id);
          } on HubException {
            ok = false;
            rethrow;
          }
        });
        if (mounted && ok) {
          messenger.showSnackBar(
            const SnackBar(
              content: Text('Waiter bill sent to the counter printer'),
            ),
          );
        }
      },
      onMenuAction: (a) => _menuAction(a, order, menu),
    );

    return PopScope(
      // Items not yet sent to the kitchen are only a draft: leaving asks
      // whether to throw them away.
      canPop: !_hasUnsentItems,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _discardIfEmpty();
        } else {
          unawaited(_confirmDiscard());
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_title(menu, order)),
          actions: [
            if (order.customerName != null)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Chip(
                  avatar: const Icon(Icons.person, size: 16),
                  label: Text(order.customerName!),
                ),
              ),
            if (order.id.isNotEmpty &&
                (!order.isOpen && !order.isBilled || _can('takeOrders')))
              _OrderMenu(
                order: order,
                can: _can,
                onSelected: (a) => _menuAction(a, order, menu),
              ),
          ],
        ),
        body: wide
            ? Row(
                children: [
                  Expanded(flex: 3, child: menuPane),
                  const VerticalDivider(width: 1),
                  SizedBox(width: 420, child: cartPane),
                ],
              )
            : Column(
                children: [
                  Expanded(child: menuPane),
                  _PhoneBar(
                    order: order,
                    onOpen: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => Scaffold(
                          appBar: AppBar(title: Text(_title(menu, order))),
                          body: ValueListenableBuilder<OrderDto?>(
                            valueListenable: _orderN,
                            builder: (ctx, current, _) => _CartPane(
                              order: current ?? order,
                              menu: menu,
                              can: _can,
                              onQty: cartPane.onQty,
                              onNote: cartPane.onNote,
                              onCancelItem: cartPane.onCancelItem,
                              onSendKot: () async {
                                await _act(() => _api.sendKot(order.id));
                                if (ctx.mounted) Navigator.pop(ctx);
                              },
                              onBill: cartPane.onBill,
                              onReopen: cartPane.onReopen,
                              onPay: _pay,
                              onReprint: cartPane.onReprint,
                              onWaiterBill: cartPane.onWaiterBill,
                              onMenuAction: cartPane.onMenuAction,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  bool get _hasUnsentItems =>
      _order?.items.any((i) => i.isDraft && !i.isCancelled) ?? false;

  /// Asks before throwing away items that were never sent to the kitchen.
  /// A brand new order that was never sent disappears without a trace.
  Future<void> _confirmDiscard() async {
    final order = _order;
    if (order == null) return;
    final ok = await confirm(
      context,
      'Discard changes?',
      'The items that were not sent to the kitchen will be removed.',
      yes: 'Discard',
      no: 'Keep editing',
      danger: true,
    );
    if (!ok || !mounted) return;
    try {
      if (order.id.isNotEmpty) {
        for (final i in order.items.where((i) => i.isDraft && !i.isCancelled)) {
          await _api.setQuantity(order.id, i.id, 0);
        }
        await _api.discardIfEmpty(order.id);
      }
    } on HubException catch (e) {
      if (mounted) setState(() => _error = e);
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// Leaving an order nobody ordered anything on frees its table again.
  void _discardIfEmpty() {
    final o = _order;
    if (_id == null || _id!.isEmpty || o == null || !o.isOpen) return;
    if (o.liveItems.isNotEmpty) return;
    // Not awaited: the hub tells everyone the table changed.
    unawaited(_api.discardIfEmpty(_id!).then((_) {}, onError: (Object _) {}));
  }

  Future<void> _pay() async {
    final order = _order!;
    final result = await showPayDialog(
      context,
      order.totals.grandTotalPaise,
      askPrint: order.isOpen, // a billed order was already printed
      // The guest already holds a waiter bill: no need for another slip.
      printDefault: order.waiterBillPrinted
          ? false
          : ref.read(printBillOnPayProvider),
    );
    if (result == null) return;
    if (order.isOpen && !order.waiterBillPrinted) {
      ref.read(printBillOnPayProvider.notifier).set(result.printBill);
    }
    await _act(
      () => _api.pay(order.id, result.payments, printBill: result.printBill),
    );
    if (mounted && _order?.status == 'paid') {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Paid. Table is free.')));
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _menuAction(String action, OrderDto order, MenuDto menu) async {
    switch (action) {
      case 'discount':
        final d = await showDiscountDialog(context, order);
        if (d != null) {
          await _act(
            () => d.percentBp == null && d.flatPaise == null
                ? _api.setDiscount(order.id, percentBp: 0)
                : _api.setDiscount(
                    order.id,
                    percentBp: d.percentBp,
                    flatPaise: d.flatPaise,
                  ),
          );
        }
      case 'newOnTable':
        // For a second bill at the same table, e.g. guests paying apart.
        final tableId = order.tableId;
        if (tableId == null || !mounted) return;
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => OrderScreen(tableId: tableId),
          ),
        );
      case 'customer':
        final c = await showCustomerPicker(context, _api);
        if (c != null) {
          await _act(
            () => _api.setCustomer(order.id, c.id.isEmpty ? null : c.id),
          );
        }
      case 'move':
        final states = await _api.tables();
        if (!mounted) return;
        final id = await showPicker(
          context,
          title: 'Move to table',
          options: [
            for (final t in menu.tables.where((t) => t.id != order.tableId))
              (
                id: t.id,
                label: 'Table ${t.name}',
                sub:
                    states
                            .where((s) => s.tableId == t.id)
                            .firstOrNull
                            ?.status ==
                        'free'
                    ? 'Free'
                    : 'Has an order',
              ),
          ],
        );
        if (id != null) await _act(() => _api.moveToTable(order.id, id));
      case 'merge':
        final others = (await _api.activeOrders(tableId: order.tableId))
            .where((o) => o.id != order.id && o.isOpen)
            .toList();
        if (!mounted) return;
        final id = await showPicker(
          context,
          title: 'Merge another order into this one',
          empty: 'No other open order on this table',
          options: [
            for (final o in others)
              (
                id: o.id,
                label: 'Order ${o.orderNo}',
                sub:
                    '${o.liveItems.length} items · ${rupees(o.totals.grandTotalPaise)}',
              ),
          ],
        );
        if (id != null) await _act(() => _api.merge(id, order.id));
      case 'split':
        final parts = await showSplitDialog(context, order);
        if (parts != null && mounted) {
          final fresh = await guarded(
            context,
            () => _api.split(order.id, parts),
          );
          if (fresh != null && mounted) {
            await _reload();
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'New bill: order ${fresh.orderNo} on the same table',
                ),
              ),
            );
          }
        }
      case 'void':
        final r = await askText(
          context,
          title: 'Void this order?',
          hint: 'Reason',
          required: true,
          confirmLabel: 'Void order',
        );
        if (r != null) {
          await _act(() => _api.voidOrder(order.id, r));
          if (mounted && _order?.status == 'voided') {
            Navigator.of(context).maybePop();
          }
        }
    }
  }
}

class _OrderMenu extends StatelessWidget {
  const _OrderMenu({
    required this.order,
    required this.can,
    required this.onSelected,
  });
  final OrderDto order;
  final bool Function(String) can;
  final void Function(String) onSelected;

  @override
  Widget build(BuildContext context) {
    final closed = order.status == 'paid' || order.status == 'voided';
    return PopupMenuButton<String>(
      tooltip: 'More',
      onSelected: onSelected,
      itemBuilder: (_) => [
        if (!closed) ...[
          const PopupMenuItem(value: 'customer', child: Text('Customer')),
          if (can('applyDiscount') && (order.isOpen || order.isBilled))
            const PopupMenuItem(value: 'discount', child: Text('Discount')),
          if (order.tableId != null && can('takeOrders'))
            const PopupMenuItem(
              value: 'newOnTable',
              child: Text('New separate order on this table'),
            ),
          if (order.tableId != null && order.isOpen) ...[
            const PopupMenuItem(
              value: 'move',
              child: Text('Move to another table'),
            ),
            const PopupMenuItem(
              value: 'merge',
              child: Text('Merge with another order'),
            ),
          ],
          if (order.isOpen && order.liveItems.length + 0 > 0)
            const PopupMenuItem(value: 'split', child: Text('Split bill')),
          if (can('voidBill'))
            const PopupMenuItem(value: 'void', child: Text('Void order')),
        ],
      ],
    );
  }
}

class _PhoneBar extends StatelessWidget {
  const _PhoneBar({required this.order, required this.onOpen});
  final OrderDto order;
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context) {
    final n = order.liveItems.fold<int>(0, (s, i) => s + i.quantity);
    return Material(
      elevation: 8,
      color: Theme.of(context).colorScheme.primaryContainer,
      child: SafeArea(
        top: false,
        child: InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Badge(label: Text('$n'), child: const Icon(Icons.receipt_long)),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    order.hasDrafts ? 'View order · not sent' : 'View order',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Text(
                  rupees(order.totals.grandTotalPaise),
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const Icon(Icons.chevron_right),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _MenuPane extends StatelessWidget {
  const _MenuPane({
    required this.menu,
    required this.priceCategoryId,
    required this.enabled,
    required this.search,
    required this.categoryId,
    required this.onSearch,
    required this.onCategory,
    required this.onAdd,
    this.banner,
  });
  final MenuDto menu;
  final String? priceCategoryId;
  final bool enabled;
  final String search;
  final String? categoryId;
  final ValueChanged<String> onSearch;
  final ValueChanged<String?> onCategory;
  final void Function(MenuItemDto item, int qty, String? note) onAdd;
  final String? banner;

  @override
  Widget build(BuildContext context) {
    final q = search.trim().toLowerCase();
    final items = menu.items.where((i) {
      if (categoryId != null && i.categoryId != categoryId) return false;
      if (q.isEmpty) return true;
      return i.name.toLowerCase().contains(q) ||
          (i.localName ?? '').toLowerCase().contains(q) ||
          (i.code ?? '').toLowerCase().startsWith(q);
    }).toList();

    return Column(
      children: [
        if (banner != null)
          MaterialBanner(
            content: Text(banner!),
            actions: const [SizedBox.shrink()],
            leading: const Icon(Icons.lock_outline),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: TextField(
            key: const Key('menu-search'),
            decoration: const InputDecoration(
              hintText: 'Search item or code',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: onSearch,
          ),
        ),
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: const Text('All'),
                  selected: categoryId == null,
                  onSelected: (_) => onCategory(null),
                ),
              ),
              for (final c in menu.categories)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(c.name),
                    selected: categoryId == c.id,
                    onSelected: (_) => onCategory(c.id),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? const Empty('No items found', icon: Icons.search_off)
              : GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 190,
                    mainAxisExtent: 96,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                  ),
                  itemCount: items.length,
                  itemBuilder: (ctx, i) {
                    final item = items[i];
                    final ok = enabled && item.available;
                    return _ItemCard(
                      item: item,
                      price: item.priceFor(priceCategoryId),
                      enabled: ok,
                      onTap: () => onAdd(item, 1, null),
                      onLongPress: !ok
                          ? null
                          : () async {
                              final r = await _askQtyNote(ctx, item);
                              if (r != null) onAdd(item, r.$1, r.$2);
                            },
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<(int, String?)?> _askQtyNote(BuildContext context, MenuItemDto item) {
    var qty = 1;
    final note = TextEditingController();
    return showDialog<(int, String?)>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(item.name),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton.filledTonal(
                    onPressed: qty > 1 ? () => set(() => qty--) : null,
                    icon: const Icon(Icons.remove),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      '$qty',
                      style: Theme.of(ctx).textTheme.headlineMedium,
                    ),
                  ),
                  IconButton.filledTonal(
                    onPressed: () => set(() => qty++),
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: note,
                decoration: const InputDecoration(
                  hintText: 'Note for kitchen (optional)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, (
                qty,
                note.text.trim().isEmpty ? null : note.text.trim(),
              )),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ItemCard extends StatelessWidget {
  const _ItemCard({
    required this.item,
    required this.price,
    required this.enabled,
    required this.onTap,
    this.onLongPress,
  });
  final MenuItemDto item;
  final int price;
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Opacity(
      opacity: item.available ? 1 : 0.5,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.stop_circle_outlined,
                      size: 14,
                      color: item.isVeg
                          ? StatusColors.free
                          : StatusColors.danger,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        item.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: t.textTheme.titleSmall,
                      ),
                    ),
                  ],
                ),
                if (item.localName != null)
                  Text(
                    item.localName!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.textTheme.bodySmall,
                  ),
                const Spacer(),
                Text(
                  item.available ? rupeesShort(price) : 'Unavailable',
                  style: t.textTheme.titleSmall?.copyWith(
                    color: item.available
                        ? t.colorScheme.primary
                        : t.colorScheme.error,
                    fontWeight: FontWeight.bold,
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

// ---------------------------------------------------------------------------

class _CartPane extends StatelessWidget {
  const _CartPane({
    required this.order,
    required this.menu,
    required this.can,
    required this.onQty,
    required this.onNote,
    required this.onCancelItem,
    required this.onSendKot,
    required this.onBill,
    required this.onReopen,
    required this.onPay,
    required this.onReprint,
    required this.onWaiterBill,
    required this.onMenuAction,
  });
  final OrderDto order;
  final MenuDto menu;
  final bool Function(String) can;
  final void Function(OrderItemDto, int) onQty;
  final void Function(OrderItemDto) onNote;
  final void Function(OrderItemDto) onCancelItem;
  final VoidCallback onSendKot;
  final VoidCallback onBill;
  final VoidCallback onReopen;
  final VoidCallback onPay;
  final VoidCallback onReprint;
  final VoidCallback onWaiterBill;
  final void Function(String) onMenuAction;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final items = order.items;
    final totals = order.totals;
    return Column(
      children: [
        Expanded(
          child: items.isEmpty
              ? const Empty(
                  'Tap an item to add it',
                  icon: Icons.restaurant_menu,
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(8),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, i) => _Line(
                    item: items[i],
                    editable: order.isOpen && can('takeOrders'),
                    canCancelSent: can('cancelItemAfterKot'),
                    onQty: (q) => onQty(items[i], q),
                    onNote: () => onNote(items[i]),
                    onCancel: () => onCancelItem(items[i]),
                  ),
                ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              _sum(t, 'Subtotal', rupees(totals.subtotalPaise)),
              if (totals.discountPaise > 0)
                _sum(t, 'Discount', '-${rupees(totals.discountPaise)}'),
              if (can('applyDiscount') &&
                  (order.isOpen || order.isBilled) &&
                  order.liveItems.isNotEmpty)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    key: const Key('discount'),
                    onPressed: () => onMenuAction('discount'),
                    icon: const Icon(Icons.percent, size: 18),
                    label: Text(
                      totals.discountPaise > 0
                          ? 'Change discount'
                          : 'Add discount',
                    ),
                  ),
                ),
              for (final c in totals.charges)
                _sum(t, c.name, rupees(c.amountPaise)),
              if (menu.taxMode == 'exclusive')
                for (final l in totals.taxLines) ...[
                  _sum(
                    t,
                    'CGST ${l.rateBp / 200}%',
                    rupees(l.taxPaise ~/ 2 + l.taxPaise % 2),
                  ),
                  _sum(t, 'SGST ${l.rateBp / 200}%', rupees(l.taxPaise ~/ 2)),
                ]
              else if (menu.taxMode == 'inclusive' && totals.taxTotalPaise > 0)
                _sum(t, 'Includes tax', rupees(totals.taxTotalPaise)),
              if (totals.roundOffPaise != 0)
                _sum(t, 'Round off', rupees(totals.roundOffPaise)),
              const SizedBox(height: 4),
              Row(
                children: [
                  Text('Total', style: t.textTheme.titleLarge),
                  const Spacer(),
                  Text(
                    rupees(totals.grandTotalPaise),
                    key: const Key('grand-total'),
                    style: t.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              if (order.invoiceNo != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Bill ${order.invoiceNo}',
                    style: t.textTheme.bodySmall,
                  ),
                ),
              const SizedBox(height: 12),
              _actions(context),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sum(ThemeData t, String l, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Text(l, style: t.textTheme.bodyMedium),
        const Spacer(),
        Text(v, style: t.textTheme.bodyMedium),
      ],
    ),
  );

  Widget _actions(BuildContext context) {
    final buttons = <Widget>[];
    if (order.isOpen) {
      if (order.hasDrafts && can('sendKot')) {
        buttons.add(
          Expanded(
            child: FilledButton.icon(
              key: const Key('send-kot'),
              onPressed: onSendKot,
              icon: const Icon(Icons.local_fire_department),
              label: const Text('Send KOT'),
            ),
          ),
        );
      }
      if (!order.hasDrafts && order.liveItems.isNotEmpty && can('settleBill')) {
        buttons.add(
          Expanded(
            child: FilledButton.icon(
              key: const Key('bill'),
              onPressed: onBill,
              icon: const Icon(Icons.receipt_long),
              label: const Text('Bill'),
            ),
          ),
        );
        buttons.add(const SizedBox(width: 8));
        buttons.add(
          Expanded(
            child: FilledButton.tonalIcon(
              key: const Key('pay'),
              onPressed: onPay,
              icon: const Icon(Icons.payments),
              label: const Text('Pay'),
            ),
          ),
        );
      }
    } else if (order.isBilled) {
      if (can('settleBill')) {
        buttons.add(
          Expanded(
            child: FilledButton.icon(
              key: const Key('pay'),
              onPressed: onPay,
              icon: const Icon(Icons.payments),
              label: const Text('Take payment'),
            ),
          ),
        );
        buttons.add(const SizedBox(width: 8));
        buttons.add(
          OutlinedButton(onPressed: onReopen, child: const Text('Reopen')),
        );
      }
      if (can('reprintBill')) {
        buttons.add(const SizedBox(width: 8));
        buttons.add(
          IconButton.outlined(
            tooltip: 'Reprint bill',
            onPressed: onReprint,
            icon: const Icon(Icons.print),
          ),
        );
      }
    } else if (order.status == 'paid' && can('reprintBill')) {
      buttons.add(
        Expanded(
          child: OutlinedButton.icon(
            onPressed: onReprint,
            icon: const Icon(Icons.print),
            label: const Text('Reprint bill'),
          ),
        ),
      );
    }
    // Waiters cannot bill, but can print a provisional bill for the guest.
    if ((order.isOpen || order.isBilled) &&
        !order.hasDrafts &&
        order.liveItems.isNotEmpty &&
        can('printWaiterBill') &&
        !can('settleBill')) {
      if (buttons.isNotEmpty) buttons.add(const SizedBox(width: 8));
      buttons.add(
        Expanded(
          child: FilledButton.icon(
            key: const Key('waiter-bill'),
            onPressed: onWaiterBill,
            icon: const Icon(Icons.print),
            label: const Text('Print bill'),
          ),
        ),
      );
    }
    if (buttons.isEmpty) return const SizedBox.shrink();
    return Row(children: buttons);
  }
}

class _Line extends StatelessWidget {
  const _Line({
    required this.item,
    required this.editable,
    required this.canCancelSent,
    required this.onQty,
    required this.onNote,
    required this.onCancel,
  });
  final OrderItemDto item;
  final bool editable;
  final bool canCancelSent;
  final ValueChanged<int> onQty;
  final VoidCallback onNote;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cancelled = item.isCancelled;
    final style = cancelled
        ? t.textTheme.bodyLarge?.copyWith(
            decoration: TextDecoration.lineThrough,
            color: t.disabledColor,
          )
        : t.textTheme.bodyLarge;
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      title: Text(item.name, style: style),
      subtitle: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('${rupees(item.unitPricePaise)} each'),
          if (item.note != null)
            Text(
              '“${item.note}”',
              style: TextStyle(color: t.colorScheme.tertiary),
            ),
          if (!item.isDraft) _StatusChip(item.status),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (item.isDraft && editable) ...[
            IconButton(
              tooltip: 'Less',
              onPressed: () => onQty(item.quantity - 1),
              icon: const Icon(Icons.remove_circle_outline),
            ),
            Text('${item.quantity}', style: t.textTheme.titleMedium),
            IconButton(
              tooltip: 'More',
              onPressed: () => onQty(item.quantity + 1),
              icon: const Icon(Icons.add_circle_outline),
            ),
            IconButton(
              tooltip: 'Note',
              onPressed: onNote,
              icon: const Icon(Icons.edit_note),
            ),
          ] else
            Text('× ${item.quantity}', style: t.textTheme.titleMedium),
          const SizedBox(width: 8),
          SizedBox(
            width: 76,
            child: Text(
              cancelled ? '' : rupees(item.totalPaise),
              textAlign: TextAlign.right,
              style: t.textTheme.titleSmall,
            ),
          ),
          if (!item.isDraft && !cancelled && editable && canCancelSent)
            IconButton(
              tooltip: 'Cancel item',
              onPressed: onCancel,
              icon: const Icon(Icons.cancel_outlined),
            ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip(this.status);
  final String status;
  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      'sent' => ('In kitchen', StatusColors.occupied),
      'preparing' => ('Preparing', StatusColors.occupied),
      'ready' => ('Ready', StatusColors.free),
      'served' => ('Served', StatusColors.free),
      'cancelled' => ('Cancelled', StatusColors.danger),
      _ => (status, Colors.grey),
    };
    return Text(
      label,
      style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 12),
    );
  }
}
