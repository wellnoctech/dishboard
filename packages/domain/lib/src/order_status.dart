/// Lifecycle of an order (one bill, possibly many KOTs).
enum OrderStatus {
  /// Being taken; may still have unsent items.
  open,

  /// Bill is being settled (printed, waiting for payment).
  billed,

  /// Fully paid and closed.
  paid,

  /// Cancelled before payment.
  voided;

  bool get isFinal => this == paid || this == voided;

  /// Whether items can still be added or changed.
  bool get isEditable => this == open;

  static const _next = <OrderStatus, Set<OrderStatus>>{
    open: {billed, paid, voided},
    billed: {open, paid, voided},
    paid: {},
    voided: {},
  };

  bool canMoveTo(OrderStatus to) => _next[this]!.contains(to);

  OrderStatus moveTo(OrderStatus to) {
    if (!canMoveTo(to)) {
      throw StateError('Cannot move an order from $name to ${to.name}');
    }
    return to;
  }
}

/// Where an item is in the kitchen.
enum ItemStatus {
  /// Added but not sent to the kitchen yet.
  draft,
  sent,
  preparing,
  ready,
  served,
  cancelled;

  bool get isActive => this != cancelled;

  static const _next = <ItemStatus, Set<ItemStatus>>{
    draft: {sent, cancelled},
    sent: {preparing, ready, served, cancelled},
    preparing: {ready, served, cancelled},
    ready: {served, cancelled},
    served: {},
    cancelled: {},
  };

  bool canMoveTo(ItemStatus to) => _next[this]!.contains(to);
}

/// Kinds of order the restaurant takes.
enum OrderType { dineIn, takeaway, delivery }

/// How a payment was made.
enum PaymentMethod { cash, card, upi, other }
