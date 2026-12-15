/// Things a staff member may or may not do.
enum Permission {
  takeOrders,
  sendKot,
  cancelItemAfterKot,
  applyDiscount,
  settleBill,
  reprintBill,
  printWaiterBill,
  voidBill,
  openCashDrawer,
  manageMenu,
  manageTables,
  manageStaff,
  manageSettings,
  viewReports,
  manageCustomers,
}

/// Built-in roles. Owners can also adjust per-person permissions later.
enum Role {
  owner,
  manager,
  cashier,
  waiter,
  kitchen;

  Set<Permission> get permissions => _byRole[this]!;

  bool can(Permission p) => permissions.contains(p);

  static Role fromName(String name) =>
      Role.values.firstWhere((r) => r.name == name);
}

final Map<Role, Set<Permission>> _byRole = {
  Role.owner: Permission.values.toSet(),
  Role.manager: {
    for (final p in Permission.values)
      if (p != Permission.manageSettings) p,
  },
  Role.cashier: {
    Permission.takeOrders,
    Permission.sendKot,
    Permission.applyDiscount,
    Permission.settleBill,
    Permission.reprintBill,
    Permission.printWaiterBill,
    Permission.openCashDrawer,
    Permission.manageCustomers,
  },
  Role.waiter: {
    Permission.takeOrders,
    Permission.sendKot,
    Permission.printWaiterBill,
  },
  Role.kitchen: <Permission>{},
};
