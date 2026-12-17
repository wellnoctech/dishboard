import 'dto.dart';

/// A rule was broken or the request was refused. [message] is safe to show.
class HubException implements Exception {
  HubException(this.message, {this.code = 'rule'});
  final String message;

  /// `rule`, `forbidden`, `unauthorized`, `notFound` or `network`.
  final String code;

  @override
  String toString() => message;
}

/// The PIN is right but shared by several people: the person has to say who
/// they are. [choices] are the people who use that PIN.
class HubChoiceException extends HubException {
  HubChoiceException(this.choices)
    : super('Several people use this PIN. Choose your name.', code: 'choose');
  final List<({String id, String name, String role})> choices;
}

/// Everything a signed-in staff member can do with orders. The counter app
/// uses an in-process implementation and waiter phones use one that talks to
/// the hub over WiFi, so both share the same screens and tests.
abstract interface class HubApi {
  SessionDto get session;

  Future<MenuDto> menu();
  Future<List<TableStateDto>> tables();
  Future<OrderDto> order(String orderId);

  /// Open and billed orders, optionally for one table.
  Future<List<OrderDto>> activeOrders({String? tableId});

  /// Recent orders of any status, for the orders list.
  Future<List<OrderDto>> recentOrders({String? status, int limit = 100});

  Future<OrderDto> openOrder({
    String? tableId,
    String type = 'dineIn',
    int? guestCount,
    String? note,
  });
  Future<OrderDto> addItem(
    String orderId,
    String menuItemId, {
    int quantity = 1,
    String? note,
  });
  Future<OrderDto> setQuantity(String orderId, String itemId, int quantity);
  Future<OrderDto> setItemNote(String orderId, String itemId, String? note);
  Future<OrderDto> cancelItem(String orderId, String itemId, String reason);
  Future<OrderDto> sendKot(String orderId);
  Future<OrderDto> setDiscount(
    String orderId, {
    int? percentBp,
    int? flatPaise,
  });
  Future<OrderDto> setCustomer(String orderId, String? customerId);
  Future<OrderDto> moveToTable(String orderId, String tableId);
  Future<OrderDto> merge(String sourceId, String targetId);
  Future<OrderDto> split(String orderId, Map<String, int> parts);

  /// [print] false assigns the invoice number without printing the bill.
  Future<OrderDto> bill(String orderId, {bool print = true});
  Future<OrderDto> reopen(String orderId);

  /// [printBill] only matters when the order was not billed yet.
  Future<OrderDto> pay(
    String orderId,
    List<PaymentDto> payments, {
    bool printBill = true,
  });
  Future<OrderDto> voidOrder(String orderId, String reason);

  /// Cancels the order if nothing was ever ordered on it (so the table goes
  /// back to free). Returns whether it was discarded.
  Future<bool> discardIfEmpty(String orderId);
  Future<void> reprintBill(String orderId);

  /// Prints a provisional "waiter bill" at the bill printer. Does not bill
  /// the order or use an invoice number.
  Future<void> printWaiterBill(String orderId);

  Future<List<CustomerDto>> searchCustomers(String query);
  Future<CustomerDto> addCustomer(String name, {String? phone, String? place});

  /// Live changes from the hub. Clients refetch what the event names.
  Stream<HubEvent> events();
}
