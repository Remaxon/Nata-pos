// Drift column `.check(...)` expressions reference the column getter itself.
// ignore_for_file: recursive_getters

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

const Uuid _uuid = Uuid();

/// Menghasilkan Primary Key UUID v4 (dilarang auto-increment integer).
String generateUuidV4() => _uuid.v4();

/// Menghasilkan timestamp ISO-8601 UTC standar NATA POS.
String nowUtcIso8601() => DateTime.now().toUtc().toIso8601String();

/// 1. Stores — Profil toko, paket langganan, dan konfigurasi struk/perangkat.
class Stores extends Table {
  @override
  String get tableName => 'stores';

  TextColumn get storeId => text().clientDefault(generateUuidV4)();
  TextColumn get storeName => text()();
  TextColumn get address => text().withDefault(const Constant(''))();
  TextColumn get phone => text().withDefault(const Constant(''))();
  TextColumn get logoPath => text().nullable()();
  TextColumn get qrisImagePath => text().nullable()();
  TextColumn get planType => text()
      .withDefault(const Constant('FREE'))
      .check(planType.isIn(const ['FREE', 'PRO']))();
  TextColumn get cloudAccountEmail => text().nullable()();
  TextColumn get receiptHeader => text().withDefault(const Constant(''))();
  TextColumn get receiptFooter =>
      text().withDefault(const Constant('Terima kasih telah berbelanja!'))();
  IntColumn get paperSize => integer()
      .withDefault(const Constant(58))
      .check(paperSize.isIn(const [58, 80]))();
  IntColumn get minStockDefault => integer().withDefault(const Constant(5))();
  TextColumn get deviceCode => text().withDefault(const Constant('D1'))();
  TextColumn get updatedAt => text().clientDefault(nowUtcIso8601)();

  @override
  Set<Column<Object>> get primaryKey => {storeId};
}

/// 2. Users — Master & Kasir dengan PIN 4 digit salted hash dan lockout.
class Users extends Table {
  @override
  String get tableName => 'users';

  TextColumn get userId => text().clientDefault(generateUuidV4)();
  TextColumn get storeId => text().references(Stores, #storeId)();
  TextColumn get fullName => text()();
  TextColumn get role => text().check(role.isIn(const ['MASTER', 'KASIR']))();
  TextColumn get pinHash => text()();
  TextColumn get pinSalt => text()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  IntColumn get failedAttempts => integer().withDefault(const Constant(0))();
  TextColumn get lockedUntil => text().nullable()();
  TextColumn get deviceId => text().nullable()();
  TextColumn get lastLoginAt => text().nullable()();
  TextColumn get updatedAt => text().clientDefault(nowUtcIso8601)();

  @override
  Set<Column<Object>> get primaryKey => {userId};
}

/// 3. Products — Katalog barang (INTEGER Rupiah & stok dasar, soft-delete).
class Products extends Table {
  @override
  String get tableName => 'products';

  TextColumn get productId => text().clientDefault(generateUuidV4)();
  TextColumn get storeId => text().references(Stores, #storeId)();
  TextColumn get barcode => text().nullable()();
  TextColumn get name => text()();
  TextColumn get category => text().withDefault(const Constant('Umum'))();
  TextColumn get baseUnit => text().withDefault(const Constant('Pcs'))();
  IntColumn get costPrice => integer().check(costPrice.isBiggerOrEqualValue(0))();
  IntColumn get sellPrice => integer().check(sellPrice.isBiggerOrEqualValue(0))();
  IntColumn get stockQty => integer().withDefault(const Constant(0))();
  IntColumn get minStock => integer().withDefault(const Constant(5))();
  TextColumn get expiredDate => text().nullable()();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  TextColumn get archivedAt => text().nullable()();
  TextColumn get syncStatus => text().withDefault(const Constant('SYNCED'))();
  TextColumn get updatedAt => text().clientDefault(nowUtcIso8601)();

  @override
  Set<Column<Object>> get primaryKey => {productId};
}

/// 4. Product Units — Konversi multi-satuan (Pcs / Renceng / Paket / Dus).
class ProductUnits extends Table {
  @override
  String get tableName => 'product_units';

  TextColumn get unitId => text().clientDefault(generateUuidV4)();
  TextColumn get productId => text().references(Products, #productId)();
  TextColumn get unitName => text()();
  IntColumn get conversionQty =>
      integer().check(conversionQty.isBiggerOrEqualValue(1))();
  IntColumn get unitPrice =>
      integer().check(unitPrice.isBiggerOrEqualValue(0))();
  BoolColumn get isBase => boolean().withDefault(const Constant(false))();
  TextColumn get updatedAt => text().clientDefault(nowUtcIso8601)();

  @override
  Set<Column<Object>> get primaryKey => {unitId};
}

/// 5. Transactions — Header transaksi penjualan (No Hard-Delete, Void via Master).
@DataClassName('PosTransaction')
class Transactions extends Table {
  @override
  String get tableName => 'transactions';

  TextColumn get trxId => text().clientDefault(generateUuidV4)();
  TextColumn get storeId => text().references(Stores, #storeId)();
  TextColumn get invoiceNo => text()();
  TextColumn get cashierId => text().references(Users, #userId)();
  TextColumn get trxDate => text()();
  IntColumn get subtotal => integer().check(subtotal.isBiggerOrEqualValue(0))();
  IntColumn get discountAmount => integer()
      .withDefault(const Constant(0))
      .check(discountAmount.isBiggerOrEqualValue(0))();
  IntColumn get totalAmount =>
      integer().check(totalAmount.isBiggerOrEqualValue(0))();
  IntColumn get paidAmount =>
      integer().check(paidAmount.isBiggerOrEqualValue(0))();
  IntColumn get changeAmount => integer()
      .withDefault(const Constant(0))
      .check(changeAmount.isBiggerOrEqualValue(0))();
  TextColumn get paymentMethod => text()
      .check(paymentMethod.isIn(const ['TUNAI', 'TRANSFER', 'QRIS', 'KASBON']))();
  TextColumn get status => text()
      .withDefault(const Constant('COMPLETED'))
      .check(status.isIn(const ['COMPLETED', 'VOID']))();
  TextColumn get voidReason => text().nullable()();
  TextColumn get voidByUserId =>
      text().nullable().references(Users, #userId)();
  TextColumn get voidAt => text().nullable()();
  TextColumn get syncStatus => text().withDefault(const Constant('SYNCED'))();
  TextColumn get updatedAt => text().clientDefault(nowUtcIso8601)();

  @override
  Set<Column<Object>> get primaryKey => {trxId};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
        {storeId, invoiceNo},
      ];
}

/// 6. Transaction Items — Detail item penjualan dengan HPP & Price Snapshot.
class TransactionItems extends Table {
  @override
  String get tableName => 'transaction_items';

  TextColumn get itemId => text().clientDefault(generateUuidV4)();
  TextColumn get trxId => text().references(Transactions, #trxId)();
  TextColumn get productId => text().references(Products, #productId)();
  TextColumn get productNameSnapshot => text()();
  TextColumn get unitNameSnapshot => text()();
  IntColumn get conversionQtySnapshot =>
      integer().check(conversionQtySnapshot.isBiggerOrEqualValue(1))();
  IntColumn get qty => integer().check(qty.isBiggerOrEqualValue(1))();
  IntColumn get sellPriceSnapshot =>
      integer().check(sellPriceSnapshot.isBiggerOrEqualValue(0))();
  IntColumn get costPriceSnapshot =>
      integer().check(costPriceSnapshot.isBiggerOrEqualValue(0))();
  IntColumn get itemDiscount => integer()
      .withDefault(const Constant(0))
      .check(itemDiscount.isBiggerOrEqualValue(0))();
  IntColumn get lineSubtotal =>
      integer().check(lineSubtotal.isBiggerOrEqualValue(0))();

  @override
  Set<Column<Object>> get primaryKey => {itemId};
}

/// 7. Kasbon Records — Buku piutang pelanggan terhubung 1-ke-1 dengan transaksi.
class KasbonRecords extends Table {
  @override
  String get tableName => 'kasbon_records';

  TextColumn get kasbonId => text().clientDefault(generateUuidV4)();
  TextColumn get storeId => text().references(Stores, #storeId)();
  TextColumn get trxId => text().unique().references(Transactions, #trxId)();
  TextColumn get customerName => text()();
  TextColumn get customerPhone => text().nullable()();
  TextColumn get customerAddress => text().nullable()();
  IntColumn get totalDebt =>
      integer().check(totalDebt.isBiggerOrEqualValue(0))();
  IntColumn get paidDebt => integer()
      .withDefault(const Constant(0))
      .check(paidDebt.isBiggerOrEqualValue(0))();
  TextColumn get status => text()
      .withDefault(const Constant('BELUM_LUNAS'))
      .check(status.isIn(const ['BELUM_LUNAS', 'LUNAS', 'VOID']))();
  TextColumn get syncStatus => text().withDefault(const Constant('SYNCED'))();
  TextColumn get updatedAt => text().clientDefault(nowUtcIso8601)();

  @override
  Set<Column<Object>> get primaryKey => {kasbonId};
}

/// 8. Kasbon Payments — Riwayat pembayaran cicilan kasbon.
class KasbonPayments extends Table {
  @override
  String get tableName => 'kasbon_payments';

  TextColumn get paymentId => text().clientDefault(generateUuidV4)();
  TextColumn get kasbonId => text().references(KasbonRecords, #kasbonId)();
  TextColumn get storeId => text().references(Stores, #storeId)();
  IntColumn get amount => integer().check(amount.isBiggerThanValue(0))();
  TextColumn get paymentMethod =>
      text().check(paymentMethod.isIn(const ['TUNAI', 'TRANSFER', 'QRIS']))();
  TextColumn get receivedByUserId => text().references(Users, #userId)();
  TextColumn get paidAt => text().clientDefault(nowUtcIso8601)();
  TextColumn get note => text().nullable()();
  TextColumn get syncStatus => text().withDefault(const Constant('SYNCED'))();

  @override
  Set<Column<Object>> get primaryKey => {paymentId};
}

/// 9. Stock & Price Audit Logs — Audit log penuh (Master & Kasir + stock_delta).
class StockPriceLogs extends Table {
  @override
  String get tableName => 'stock_price_logs';

  TextColumn get logId => text().clientDefault(generateUuidV4)();
  TextColumn get storeId => text().references(Stores, #storeId)();
  TextColumn get productId => text().references(Products, #productId)();
  TextColumn get actorUserId => text().references(Users, #userId)();
  TextColumn get actorRole =>
      text().check(actorRole.isIn(const ['MASTER', 'KASIR']))();
  TextColumn get actionType => text().check(
        actionType.isIn(
          const ['RESTOCK', 'PRICE_UPDATE', 'RETUR', 'SALE', 'VOID_RESTORE'],
        ),
      )();
  IntColumn get stockDelta => integer().withDefault(const Constant(0))();
  IntColumn get oldValue => integer().withDefault(const Constant(0))();
  IntColumn get newValue => integer().withDefault(const Constant(0))();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get createdAt => text().clientDefault(nowUtcIso8601)();
  TextColumn get syncStatus => text().withDefault(const Constant('SYNCED'))();

  @override
  Set<Column<Object>> get primaryKey => {logId};
}

/// 10. Local Outbox Sync Queue — Antrean sinkronisasi offline-first (Plan Pro).
@DataClassName('SyncQueueEntry')
class SyncQueue extends Table {
  @override
  String get tableName => 'sync_queue';

  TextColumn get queueId => text().clientDefault(generateUuidV4)();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get operation =>
      text().check(operation.isIn(const ['UPSERT', 'DELTA']))();
  TextColumn get payloadJson => text()();
  IntColumn get retryCount => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
  TextColumn get status => text()
      .withDefault(const Constant('PENDING'))
      .check(status.isIn(const ['PENDING', 'SYNCING', 'FAILED']))();
  TextColumn get createdAt => text().clientDefault(nowUtcIso8601)();

  @override
  Set<Column<Object>> get primaryKey => {queueId};
}

/// Tabel konfigurasi lokal khusus perangkat (tidak disinkronkan ke Cloud):
/// menyimpan `device_id`, pertanyaan pemulihan lokal & hash jawabannya.
class LocalSettings extends Table {
  @override
  String get tableName => 'local_settings';

  TextColumn get settingKey => text()();
  TextColumn get settingValue => text()();
  TextColumn get updatedAt => text().clientDefault(nowUtcIso8601)();

  @override
  Set<Column<Object>> get primaryKey => {settingKey};
}
