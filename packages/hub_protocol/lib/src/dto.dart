/// Plain data shapes sent between the hub and its clients. Money is always
/// integer paise.
library;

Map<String, Object?> _m(Object? v) => (v as Map).cast<String, Object?>();
List<Map<String, Object?>> _l(Object? v) =>
    (v as List).map((e) => _m(e)).toList();

final class StaffDto {
  const StaffDto({
    required this.id,
    required this.name,
    required this.role,
    this.permissions = const [],
  });
  factory StaffDto.fromJson(Map<String, Object?> j) => StaffDto(
    id: j['id'] as String,
    name: j['name'] as String,
    role: j['role'] as String,
    permissions: ((j['permissions'] ?? const []) as List).cast<String>(),
  );
  final String id;
  final String name;
  final String role;
  final List<String> permissions;
  bool can(String permission) => permissions.contains(permission);
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'role': role,
    'permissions': permissions,
  };
}

final class SessionDto {
  const SessionDto({required this.token, required this.staff});
  factory SessionDto.fromJson(Map<String, Object?> j) => SessionDto(
    token: j['token'] as String,
    staff: StaffDto.fromJson(_m(j['staff'])),
  );
  final String token;
  final StaffDto staff;
  Map<String, Object?> toJson() => {'token': token, 'staff': staff.toJson()};
}

final class CategoryDto {
  const CategoryDto(this.id, this.name);
  factory CategoryDto.fromJson(Map<String, Object?> j) =>
      CategoryDto(j['id'] as String, j['name'] as String);
  final String id;
  final String name;
  Map<String, Object?> toJson() => {'id': id, 'name': name};
}

final class MenuItemDto {
  const MenuItemDto({
    required this.id,
    required this.categoryId,
    required this.name,
    required this.pricePaise,
    this.localName,
    this.code,
    this.isVeg = false,
    this.available = true,
    this.prices = const {},
  });
  factory MenuItemDto.fromJson(Map<String, Object?> j) => MenuItemDto(
    id: j['id'] as String,
    categoryId: j['categoryId'] as String,
    name: j['name'] as String,
    localName: j['localName'] as String?,
    code: j['code'] as String?,
    pricePaise: j['pricePaise'] as int,
    isVeg: j['isVeg'] as bool? ?? false,
    available: j['available'] as bool? ?? true,
    prices: {
      for (final e in _m(j['prices'] ?? const {}).entries)
        e.key: e.value as int,
    },
  );
  final String id;
  final String categoryId;
  final String name;
  final String? localName;
  final String? code;
  final int pricePaise;
  final bool isVeg;
  final bool available;

  /// Price per price category id, where it differs from [pricePaise].
  final Map<String, int> prices;

  int priceFor(String? priceCategoryId) => priceCategoryId == null
      ? pricePaise
      : prices[priceCategoryId] ?? pricePaise;

  Map<String, Object?> toJson() => {
    'id': id,
    'categoryId': categoryId,
    'name': name,
    'localName': localName,
    'code': code,
    'pricePaise': pricePaise,
    'isVeg': isVeg,
    'available': available,
    'prices': prices,
  };
}

final class FloorDto {
  const FloorDto(this.id, this.name, this.priceCategoryId);
  factory FloorDto.fromJson(Map<String, Object?> j) => FloorDto(
    j['id'] as String,
    j['name'] as String,
    j['priceCategoryId'] as String?,
  );
  final String id;
  final String name;
  final String? priceCategoryId;
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'priceCategoryId': priceCategoryId,
  };
}

final class TableDto {
  const TableDto(this.id, this.floorId, this.name, this.seats);
  factory TableDto.fromJson(Map<String, Object?> j) => TableDto(
    j['id'] as String,
    j['floorId'] as String,
    j['name'] as String,
    j['seats'] as int,
  );
  final String id;
  final String floorId;
  final String name;
  final int seats;
  Map<String, Object?> toJson() => {
    'id': id,
    'floorId': floorId,
    'name': name,
    'seats': seats,
  };
}

/// Everything a client needs to show the sell screen.
final class MenuDto {
  const MenuDto({
    required this.categories,
    required this.items,
    required this.floors,
    required this.tables,
    required this.restaurantName,
    this.taxMode = 'none',
  });
  factory MenuDto.fromJson(Map<String, Object?> j) => MenuDto(
    categories: _l(j['categories']).map(CategoryDto.fromJson).toList(),
    items: _l(j['items']).map(MenuItemDto.fromJson).toList(),
    floors: _l(j['floors']).map(FloorDto.fromJson).toList(),
    tables: _l(j['tables']).map(TableDto.fromJson).toList(),
    restaurantName: j['restaurantName'] as String,
    taxMode: j['taxMode'] as String? ?? 'none',
  );
  final List<CategoryDto> categories;
  final List<MenuItemDto> items;
  final List<FloorDto> floors;
  final List<TableDto> tables;
  final String restaurantName;
  final String taxMode;
  Map<String, Object?> toJson() => {
    'categories': [for (final c in categories) c.toJson()],
    'items': [for (final i in items) i.toJson()],
    'floors': [for (final f in floors) f.toJson()],
    'tables': [for (final t in tables) t.toJson()],
    'restaurantName': restaurantName,
    'taxMode': taxMode,
  };
}

final class TableStateDto {
  const TableStateDto({
    required this.tableId,
    required this.status,
    required this.orderIds,
    required this.runningTotalPaise,
  });
  factory TableStateDto.fromJson(Map<String, Object?> j) => TableStateDto(
    tableId: j['tableId'] as String,
    status: j['status'] as String,
    orderIds: (j['orderIds'] as List).cast<String>(),
    runningTotalPaise: j['runningTotalPaise'] as int,
  );

  /// `free`, `occupied` or `billed`.
  final String status;
  final String tableId;
  final List<String> orderIds;
  final int runningTotalPaise;
  Map<String, Object?> toJson() => {
    'tableId': tableId,
    'status': status,
    'orderIds': orderIds,
    'runningTotalPaise': runningTotalPaise,
  };
}

final class OrderItemDto {
  const OrderItemDto({
    required this.id,
    required this.name,
    required this.quantity,
    required this.unitPricePaise,
    required this.status,
    this.note,
  });
  factory OrderItemDto.fromJson(Map<String, Object?> j) => OrderItemDto(
    id: j['id'] as String,
    name: j['name'] as String,
    quantity: j['quantity'] as int,
    unitPricePaise: j['unitPricePaise'] as int,
    status: j['status'] as String,
    note: j['note'] as String?,
  );
  final String id;
  final String name;
  final int quantity;
  final int unitPricePaise;
  final String status;
  final String? note;
  int get totalPaise => quantity * unitPricePaise;
  bool get isDraft => status == 'draft';
  bool get isCancelled => status == 'cancelled';
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'quantity': quantity,
    'unitPricePaise': unitPricePaise,
    'status': status,
    'note': note,
  };
}

final class ChargeDto {
  const ChargeDto(this.name, this.amountPaise);
  factory ChargeDto.fromJson(Map<String, Object?> j) =>
      ChargeDto(j['name'] as String, j['amountPaise'] as int);
  final String name;
  final int amountPaise;
  Map<String, Object?> toJson() => {'name': name, 'amountPaise': amountPaise};
}

final class TaxLineDto {
  const TaxLineDto(this.rateBp, this.taxablePaise, this.taxPaise);
  factory TaxLineDto.fromJson(Map<String, Object?> j) => TaxLineDto(
    j['rateBp'] as int,
    j['taxablePaise'] as int,
    j['taxPaise'] as int,
  );
  final int rateBp;
  final int taxablePaise;
  final int taxPaise;
  Map<String, Object?> toJson() => {
    'rateBp': rateBp,
    'taxablePaise': taxablePaise,
    'taxPaise': taxPaise,
  };
}

final class TotalsDto {
  const TotalsDto({
    required this.subtotalPaise,
    required this.discountPaise,
    required this.charges,
    required this.taxLines,
    required this.taxTotalPaise,
    required this.roundOffPaise,
    required this.grandTotalPaise,
  });
  factory TotalsDto.fromJson(Map<String, Object?> j) => TotalsDto(
    subtotalPaise: j['subtotalPaise'] as int,
    discountPaise: j['discountPaise'] as int,
    charges: _l(j['charges']).map(ChargeDto.fromJson).toList(),
    taxLines: _l(j['taxLines']).map(TaxLineDto.fromJson).toList(),
    taxTotalPaise: j['taxTotalPaise'] as int,
    roundOffPaise: j['roundOffPaise'] as int,
    grandTotalPaise: j['grandTotalPaise'] as int,
  );
  final int subtotalPaise;
  final int discountPaise;
  final List<ChargeDto> charges;
  final List<TaxLineDto> taxLines;
  final int taxTotalPaise;
  final int roundOffPaise;
  final int grandTotalPaise;
  Map<String, Object?> toJson() => {
    'subtotalPaise': subtotalPaise,
    'discountPaise': discountPaise,
    'charges': [for (final c in charges) c.toJson()],
    'taxLines': [for (final t in taxLines) t.toJson()],
    'taxTotalPaise': taxTotalPaise,
    'roundOffPaise': roundOffPaise,
    'grandTotalPaise': grandTotalPaise,
  };
}

final class OrderDto {
  const OrderDto({
    required this.id,
    required this.orderNo,
    required this.type,
    required this.status,
    required this.items,
    required this.totals,
    this.tableId,
    this.invoiceNo,
    this.customerId,
    this.customerName,
    this.waiterName,
    this.guestCount,
    this.note,
    this.discountPercentBp,
    this.discountFlatPaise,
    this.createdAt,
    this.waiterBillPrinted = false,
  });
  factory OrderDto.fromJson(Map<String, Object?> j) => OrderDto(
    id: j['id'] as String,
    orderNo: j['orderNo'] as int,
    type: j['type'] as String,
    status: j['status'] as String,
    items: _l(j['items']).map(OrderItemDto.fromJson).toList(),
    totals: TotalsDto.fromJson(_m(j['totals'])),
    tableId: j['tableId'] as String?,
    invoiceNo: j['invoiceNo'] as String?,
    customerId: j['customerId'] as String?,
    customerName: j['customerName'] as String?,
    waiterName: j['waiterName'] as String?,
    guestCount: j['guestCount'] as int?,
    note: j['note'] as String?,
    discountPercentBp: j['discountPercentBp'] as int?,
    discountFlatPaise: j['discountFlatPaise'] as int?,
    createdAt: j['createdAt'] == null
        ? null
        : DateTime.parse(j['createdAt'] as String),
    waiterBillPrinted: j['waiterBillPrinted'] == true,
  );
  final String id;
  final int orderNo;
  final String type;
  final String status;
  final List<OrderItemDto> items;
  final TotalsDto totals;
  final String? tableId;
  final String? invoiceNo;
  final String? customerId;
  final String? customerName;
  final String? waiterName;
  final int? guestCount;
  final String? note;
  final int? discountPercentBp;
  final int? discountFlatPaise;
  final DateTime? createdAt;

  /// A waiter bill was already given to the guest.
  final bool waiterBillPrinted;

  List<OrderItemDto> get liveItems =>
      items.where((i) => !i.isCancelled).toList();
  bool get hasDrafts => items.any((i) => i.isDraft);
  bool get isOpen => status == 'open';
  bool get isBilled => status == 'billed';
  Map<String, Object?> toJson() => {
    'id': id,
    'orderNo': orderNo,
    'type': type,
    'status': status,
    'items': [for (final i in items) i.toJson()],
    'totals': totals.toJson(),
    'tableId': tableId,
    'invoiceNo': invoiceNo,
    'customerId': customerId,
    'customerName': customerName,
    'waiterName': waiterName,
    'guestCount': guestCount,
    'note': note,
    'discountPercentBp': discountPercentBp,
    'discountFlatPaise': discountFlatPaise,
    'createdAt': createdAt?.toIso8601String(),
    'waiterBillPrinted': waiterBillPrinted,
  };
}

final class CustomerDto {
  const CustomerDto(this.id, this.name, this.phone, [this.place]);
  factory CustomerDto.fromJson(Map<String, Object?> j) => CustomerDto(
    j['id'] as String,
    j['name'] as String,
    j['phone'] as String?,
    j['place'] as String?,
  );
  final String id;
  final String name;
  final String? phone;
  final String? place;
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'phone': phone,
    'place': place,
  };
}

final class PaymentDto {
  const PaymentDto(this.method, this.amountPaise, {this.reference});
  factory PaymentDto.fromJson(Map<String, Object?> j) => PaymentDto(
    j['method'] as String,
    j['amountPaise'] as int,
    reference: j['reference'] as String?,
  );
  final String method;
  final int amountPaise;
  final String? reference;
  Map<String, Object?> toJson() => {
    'method': method,
    'amountPaise': amountPaise,
    'reference': reference,
  };
}

/// A live change the hub pushes to connected clients, who then refetch.
final class HubEvent {
  const HubEvent(this.type, {this.orderId, this.tableId});
  factory HubEvent.fromJson(Map<String, Object?> j) => HubEvent(
    j['type'] as String,
    orderId: j['orderId'] as String?,
    tableId: j['tableId'] as String?,
  );

  /// `order`, `tables` or `menu`.
  final String type;
  final String? orderId;
  final String? tableId;
  Map<String, Object?> toJson() => {
    'type': type,
    'orderId': orderId,
    'tableId': tableId,
  };
}
