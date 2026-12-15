import 'dart:async';

import 'package:dishboard_data/dishboard_data.dart';
import 'package:dishboard_domain/dishboard_domain.dart';
import 'package:dishboard_hub_protocol/dishboard_hub_protocol.dart';

import 'hub.dart';

/// The in-process [HubApi] for one signed-in staff member. Every call checks
/// the member's role first. The counter uses it directly and the HTTP server
/// uses it on behalf of phones.
class LocalHubApi implements HubApi {
  LocalHubApi(this._hub, this._staff, this._token);
  final Hub _hub;
  final StaffData _staff;
  final String _token;

  Role get _role => Role.fromName(_staff.role);
  String get staffId => _staff.id;
  Role get role => _role;

  @override
  SessionDto get session => SessionDto(
    token: _token,
    staff: StaffDto(
      id: _staff.id,
      name: _staff.name,
      role: _staff.role,
      permissions: Hub.permissionNames(_role),
    ),
  );

  void _need(Permission p) {
    if (!_role.can(p)) {
      throw HubException('You are not allowed to do this', code: 'forbidden');
    }
  }

  /// Runs [body], turning rule violations into [HubException]s, then tells
  /// connected screens that [orderId] changed.
  Future<T> _run<T>(Future<T> Function() body, {String? orderId}) async {
    try {
      final result = await body();
      if (orderId != null) {
        _hub.emit(HubEvent('order', orderId: orderId));
        _hub.emit(const HubEvent('tables'));
      }
      return result;
    } on RuleViolation catch (e) {
      throw HubException(e.message);
    }
  }

  // ---- reading -------------------------------------------------------

  @override
  Future<MenuDto> menu() async {
    final items = await _hub.catalog.items();
    final prices = await _allItemPrices();
    final s = await _hub.settings.load();
    return MenuDto(
      restaurantName: s.restaurantName,
      taxMode: s.taxMode.name,
      categories: [
        for (final c in await _hub.catalog.categories())
          CategoryDto(c.id, c.name),
      ],
      items: [
        for (final i in items)
          MenuItemDto(
            id: i.id,
            categoryId: i.categoryId,
            name: i.name,
            localName: i.localName,
            code: i.code,
            pricePaise: i.pricePaise,
            isVeg: i.isVeg,
            available: i.available,
            prices: prices[i.id] ?? const {},
          ),
      ],
      floors: [
        for (final f in await _hub.catalog.floors())
          FloorDto(f.id, f.name, f.priceCategoryId),
      ],
      tables: [
        for (final t in await _hub.catalog.tables())
          TableDto(t.id, t.floorId, t.name, t.seats),
      ],
    );
  }

  Future<Map<String, Map<String, int>>> _allItemPrices() async {
    final rows = await (_hub.db.select(
      _hub.db.itemPrices,
    )..where((t) => t.deletedAt.isNull())).get();
    final out = <String, Map<String, int>>{};
    for (final r in rows) {
      (out[r.menuItemId] ??= {})[r.priceCategoryId] = r.pricePaise;
    }
    return out;
  }

  @override
  Future<List<TableStateDto>> tables() async => [
    for (final s in await _hub.orders.tableStates())
      TableStateDto(
        tableId: s.table.id,
        status: s.status,
        orderIds: s.orderIds,
        runningTotalPaise: s.runningTotal.paise,
      ),
  ];

  @override
  Future<OrderDto> order(String orderId) => _run(() => _dto(orderId));

  @override
  Future<List<OrderDto>> activeOrders({String? tableId}) => _run(
    () async => [
      for (final o in await _hub.orders.activeOrders(tableId: tableId))
        await _dto(o.id),
    ],
  );

  @override
  Future<List<OrderDto>> recentOrders({String? status, int limit = 100}) =>
      _run(
        () async => [
          for (final o in await _hub.orders.orders(
            status: status,
            limit: limit,
          ))
            await _dto(o.id),
        ],
      );

  Future<OrderDto> _dto(String orderId) async {
    final d = await _hub.orders.detail(orderId);
    final o = d.order;
    String? waiter;
    if (o.waiterId != null) {
      waiter = (await _hub.access.getStaff(o.waiterId!))?.name;
    }
    String? customer;
    if (o.customerId != null) {
      customer = (await _hub.customers.get(o.customerId!))?.name;
    }
    final t = d.totals;
    return OrderDto(
      id: o.id,
      orderNo: o.orderNo,
      type: o.type,
      status: o.status,
      tableId: o.tableId,
      invoiceNo: o.invoiceNo,
      customerId: o.customerId,
      customerName: customer,
      waiterName: waiter,
      guestCount: o.guestCount,
      note: o.note,
      discountPercentBp: o.discountPercentBp,
      discountFlatPaise: o.discountFlatPaise,
      createdAt: o.createdAt,
      waiterBillPrinted: await _hub.orders.hasWaiterBill(o.id),
      items: [
        for (final i in d.items)
          OrderItemDto(
            id: i.id,
            name: i.name,
            quantity: i.quantity,
            unitPricePaise: i.unitPricePaise,
            status: i.status,
            note: i.note,
          ),
      ],
      totals: TotalsDto(
        subtotalPaise: t.subtotal.paise,
        discountPaise: t.discount.paise,
        charges: [for (final c in t.charges) ChargeDto(c.name, c.amount.paise)],
        taxLines: [
          for (final l in t.taxLines)
            TaxLineDto(l.rateBp, l.taxable.paise, l.tax.paise),
        ],
        taxTotalPaise: t.taxTotal.paise,
        roundOffPaise: t.roundOff.paise,
        grandTotalPaise: t.grandTotal.paise,
      ),
    );
  }

  // ---- order taking --------------------------------------------------

  @override
  Future<OrderDto> openOrder({
    String? tableId,
    String type = 'dineIn',
    int? guestCount,
    String? note,
  }) {
    _need(Permission.takeOrders);
    return _run(() async {
      final o = await _hub.orders.openOrder(
        type: OrderType.values.byName(type),
        tableId: tableId,
        waiterId: _staff.id,
        guestCount: guestCount,
        note: note,
      );
      _hub.emit(HubEvent('order', orderId: o.id, tableId: tableId));
      _hub.emit(const HubEvent('tables'));
      return _dto(o.id);
    });
  }

  @override
  Future<OrderDto> addItem(
    String orderId,
    String menuItemId, {
    int quantity = 1,
    String? note,
  }) {
    _need(Permission.takeOrders);
    return _run(() async {
      await _hub.orders.addItem(
        orderId,
        menuItemId,
        quantity: quantity,
        note: note,
      );
      return _dto(orderId);
    }, orderId: orderId);
  }

  @override
  Future<OrderDto> setQuantity(String orderId, String itemId, int quantity) {
    _need(Permission.takeOrders);
    return _run(() async {
      await _hub.orders.setQuantity(itemId, quantity);
      return _dto(orderId);
    }, orderId: orderId);
  }

  @override
  Future<OrderDto> setItemNote(String orderId, String itemId, String? note) {
    _need(Permission.takeOrders);
    return _run(() async {
      await _hub.orders.setItemNote(itemId, note);
      return _dto(orderId);
    }, orderId: orderId);
  }

  @override
  Future<OrderDto> cancelItem(String orderId, String itemId, String reason) {
    _need(Permission.takeOrders);
    return _run(() async {
      final items = await _hub.orders.itemsOf(orderId);
      final item = items.where((i) => i.id == itemId).firstOrNull;
      if (item != null && item.status != ItemStatus.draft.name) {
        _need(Permission.cancelItemAfterKot);
      }
      await _hub.orders.cancelItem(itemId, reason, actor: _staff.id);
      return _dto(orderId);
    }, orderId: orderId);
  }

  @override
  Future<OrderDto> sendKot(String orderId) {
    _need(Permission.sendKot);
    return _run(() async {
      await _hub.orders.sendKot(orderId, actor: _staff.id);
      return _dto(orderId);
    }, orderId: orderId);
  }

  @override
  Future<OrderDto> setDiscount(
    String orderId, {
    int? percentBp,
    int? flatPaise,
  }) {
    _need(Permission.applyDiscount);
    return _run(() async {
      await _hub.orders.setDiscount(
        orderId,
        percentBp: percentBp,
        flat: flatPaise == null ? null : Money(flatPaise),
        actor: _staff.id,
      );
      return _dto(orderId);
    }, orderId: orderId);
  }

  @override
  Future<OrderDto> setCustomer(String orderId, String? customerId) {
    _need(Permission.takeOrders);
    return _run(() async {
      await _hub.orders.setCustomer(orderId, customerId);
      return _dto(orderId);
    }, orderId: orderId);
  }

  @override
  Future<OrderDto> moveToTable(String orderId, String tableId) {
    _need(Permission.takeOrders);
    return _run(() async {
      await _hub.orders.moveToTable(orderId, tableId);
      return _dto(orderId);
    }, orderId: orderId);
  }

  @override
  Future<OrderDto> merge(String sourceId, String targetId) {
    _need(Permission.takeOrders);
    return _run(() async {
      await _hub.orders.merge(sourceId, targetId, actor: _staff.id);
      _hub.emit(HubEvent('order', orderId: sourceId));
      return _dto(targetId);
    }, orderId: targetId);
  }

  @override
  Future<OrderDto> split(String orderId, Map<String, int> parts) {
    _need(Permission.takeOrders);
    return _run(() async {
      final fresh = await _hub.orders.split(orderId, parts, actor: _staff.id);
      _hub.emit(HubEvent('order', orderId: orderId));
      _hub.emit(HubEvent('order', orderId: fresh.id));
      return _dto(fresh.id);
    }, orderId: orderId);
  }

  // ---- billing -------------------------------------------------------

  @override
  Future<OrderDto> bill(String orderId, {bool print = true}) {
    _need(Permission.settleBill);
    return _run(() async {
      await _hub.orders.bill(orderId, actor: _staff.id, print: print);
      return _dto(orderId);
    }, orderId: orderId);
  }

  @override
  Future<OrderDto> reopen(String orderId) {
    _need(Permission.settleBill);
    return _run(() async {
      await _hub.orders.reopen(orderId, actor: _staff.id);
      return _dto(orderId);
    }, orderId: orderId);
  }

  @override
  Future<OrderDto> pay(
    String orderId,
    List<PaymentDto> payments, {
    bool printBill = true,
  }) {
    _need(Permission.settleBill);
    return _run(() async {
      await _hub.orders.pay(
        orderId,
        [
          for (final p in payments)
            PaymentInput(
              PaymentMethod.values.byName(p.method),
              Money(p.amountPaise),
              reference: p.reference,
            ),
        ],
        actor: _staff.id,
        printBill: printBill,
      );
      return _dto(orderId);
    }, orderId: orderId);
  }

  @override
  Future<OrderDto> voidOrder(String orderId, String reason) {
    _need(Permission.voidBill);
    return _run(() async {
      await _hub.orders.voidOrder(orderId, reason, actor: _staff.id);
      return _dto(orderId);
    }, orderId: orderId);
  }

  @override
  Future<bool> discardIfEmpty(String orderId) {
    _need(Permission.takeOrders);
    return _run(() async {
      final n = await _hub.orders.discardEmptyOrders(
        orderId: orderId,
        actor: _staff.id,
      );
      if (n > 0) {
        _hub.emit(HubEvent('order', orderId: orderId));
        _hub.emit(const HubEvent('tables'));
      }
      return n > 0;
    });
  }

  @override
  Future<void> printWaiterBill(String orderId) {
    _need(Permission.printWaiterBill);
    return _run(
      () => _hub.orders.printWaiterBill(
        orderId,
        actor: _staff.id,
        printedBy: _staff.name,
      ),
    );
  }

  @override
  Future<void> reprintBill(String orderId) {
    _need(Permission.reprintBill);
    return _run(() => _hub.orders.reprintBill(orderId, actor: _staff.id));
  }

  // ---- customers -----------------------------------------------------

  @override
  Future<List<CustomerDto>> searchCustomers(String query) async {
    _need(Permission.takeOrders);
    return [
      for (final c in await _hub.customers.search(query))
        CustomerDto(c.id, c.name, c.phone, c.place),
    ];
  }

  @override
  Future<CustomerDto> addCustomer(String name, {String? phone, String? place}) {
    _need(Permission.manageCustomers);
    return _run(() async {
      try {
        final c = await _hub.customers.add(
          name: name,
          phone: phone,
          place: place,
        );
        return CustomerDto(c.id, c.name, c.phone, c.place);
      } on StateError catch (e) {
        throw HubException(e.message);
      }
    });
  }

  @override
  Stream<HubEvent> events() => _hub.events;
}
