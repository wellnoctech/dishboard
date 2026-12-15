import 'package:drift/drift.dart';

/// Columns every synced business row carries.
mixin Tracked on Table {
  TextColumn get id => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

class Staff extends Table with Tracked {
  TextColumn get name => text()();
  TextColumn get role => text()();
  TextColumn get pinHash => text()();
  TextColumn get pinSalt => text()();
  BoolColumn get active => boolean().withDefault(const Constant(true))();
}

class Devices extends Table with Tracked {
  TextColumn get name => text()();
  TextColumn get tokenHash => text().unique()();

  /// The staff member this phone belongs to. Only they can sign in on it.
  TextColumn get staffId => text().nullable()();
  DateTimeColumn get lastSeenAt => dateTime().nullable()();
  DateTimeColumn get revokedAt => dateTime().nullable()();
}

class PriceCategories extends Table with Tracked {
  TextColumn get name => text()();
}

class Floors extends Table with Tracked {
  TextColumn get name => text()();
  TextColumn get priceCategoryId => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

class DiningTables extends Table with Tracked {
  TextColumn get floorId => text().references(Floors, #id)();
  TextColumn get name => text()();
  IntColumn get seats => integer().withDefault(const Constant(4))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get active => boolean().withDefault(const Constant(true))();
}

class Categories extends Table with Tracked {
  TextColumn get name => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get active => boolean().withDefault(const Constant(true))();
}

class Printers extends Table with Tracked {
  TextColumn get name => text()();
  TextColumn get host => text()();
  IntColumn get port => integer().withDefault(const Constant(9100))();

  /// `kitchen` or `bill`.
  TextColumn get purpose => text()();
  IntColumn get paperWidthMm => integer().withDefault(const Constant(80))();
  BoolColumn get active => boolean().withDefault(const Constant(true))();
}

class MenuItems extends Table with Tracked {
  TextColumn get categoryId => text().references(Categories, #id)();
  TextColumn get name => text()();
  TextColumn get localName => text().nullable()();
  TextColumn get code => text().nullable()();
  IntColumn get pricePaise => integer()();
  IntColumn get taxRateBp => integer().withDefault(const Constant(0))();
  BoolColumn get isVeg => boolean().withDefault(const Constant(false))();
  BoolColumn get available => boolean().withDefault(const Constant(true))();
  BoolColumn get active => boolean().withDefault(const Constant(true))();
  TextColumn get kitchenPrinterId => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

class ItemPrices extends Table with Tracked {
  TextColumn get menuItemId => text().references(MenuItems, #id)();
  TextColumn get priceCategoryId => text().references(PriceCategories, #id)();
  IntColumn get pricePaise => integer()();
}

class Customers extends Table with Tracked {
  TextColumn get name => text()();
  TextColumn get phone => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get notes => text().nullable()();

  /// Where the customer is from (area, town or address line).
  TextColumn get place => text().nullable()();
  DateTimeColumn get birthday => dateTime().nullable()();
}

class Orders extends Table with Tracked {
  /// Short number shown to staff, restarts each business day.
  IntColumn get orderNo => integer()();
  TextColumn get businessDate => text()();
  TextColumn get type => text().withDefault(const Constant('dineIn'))();
  TextColumn get tableId => text().nullable()();
  TextColumn get waiterId => text().nullable()();
  TextColumn get customerId => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('open'))();
  IntColumn get guestCount => integer().nullable()();
  TextColumn get note => text().nullable()();
  IntColumn get discountPercentBp => integer().nullable()();
  IntColumn get discountFlatPaise => integer().nullable()();
  TextColumn get invoiceNo => text().nullable()();
  DateTimeColumn get billedAt => dateTime().nullable()();
  DateTimeColumn get paidAt => dateTime().nullable()();
  TextColumn get voidReason => text().nullable()();

  /// Totals as printed on the bill, frozen when the bill is made.
  TextColumn get billSnapshot => text().nullable()();
}

class OrderItems extends Table with Tracked {
  TextColumn get orderId => text().references(Orders, #id)();
  TextColumn get menuItemId => text().nullable()();
  TextColumn get name => text()();
  IntColumn get unitPricePaise => integer()();
  IntColumn get quantity => integer()();
  IntColumn get taxRateBp => integer().withDefault(const Constant(0))();
  TextColumn get status => text().withDefault(const Constant('draft'))();
  TextColumn get note => text().nullable()();
  TextColumn get kotId => text().nullable()();
  TextColumn get kitchenPrinterId => text().nullable()();
  TextColumn get cancelReason => text().nullable()();
}

class Kots extends Table with Tracked {
  TextColumn get orderId => text().references(Orders, #id)();
  IntColumn get kotNo => integer()();
  TextColumn get businessDate => text()();
  TextColumn get printerId => text().nullable()();
}

class Payments extends Table with Tracked {
  TextColumn get orderId => text().references(Orders, #id)();
  TextColumn get method => text()();
  IntColumn get amountPaise => integer()();
  TextColumn get reference => text().nullable()();
  TextColumn get receivedBy => text().nullable()();
}

/// Durable print queue. Jobs survive restarts and are retried.
class PrintJobs extends Table with Tracked {
  /// `kot`, `bill` or `test`.
  TextColumn get kind => text()();
  TextColumn get printerId => text()();
  TextColumn get refId => text().nullable()();
  TextColumn get payload => text()();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get printedAt => dateTime().nullable()();
}

class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Gap-free counters: invoice numbers per financial year, plus the daily
/// order and KOT numbers. `scope` is e.g. `invoice:26-27` or `kot:2027-01-10`.
class Counters extends Table {
  TextColumn get scope => text()();
  IntColumn get last => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {scope};
}

class AuditLog extends Table {
  IntColumn get seq => integer().autoIncrement()();
  DateTimeColumn get at => dateTime()();
  TextColumn get actor => text().nullable()();
  TextColumn get action => text()();
  TextColumn get entity => text().nullable()();
  TextColumn get entityId => text().nullable()();
  TextColumn get detail => text().nullable()();
}

/// Changes waiting to be uploaded to the cloud, written in the same
/// transaction as the change itself.
class SyncOutbox extends Table {
  IntColumn get seq => integer().autoIncrement()();
  TextColumn get entity => text()();
  TextColumn get rowId => text()();
  TextColumn get op => text()();
  TextColumn get payload => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get uploadedAt => dateTime().nullable()();
  TextColumn get lastError => text().nullable()();
}

/// Remembers answers to commands so a retried command is never run twice.
class ProcessedCommands extends Table {
  TextColumn get commandId => text()();
  TextColumn get response => text()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {commandId};
}
