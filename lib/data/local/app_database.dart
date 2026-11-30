import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'daos/auth_dao.dart';
import 'daos/product_dao.dart';
import 'tables/pos_tables.dart';

part 'app_database.g.dart';

/// Database SQLite lokal NATA POS (Drift ORM + FTS5 + Triggers sinkronisasi).
///
/// Mengimplementasikan 10 tabel penuh dari `docs/ERD_SCHEMA.md` ditambah
/// virtual table `products_fts` (FTS5 `unicode61`), partial unique index
/// barcode aktif, serta tabel `local_settings` khusus konfigurasi perangkat.
@DriftDatabase(
  tables: [
    Stores,
    Users,
    Products,
    ProductUnits,
    Transactions,
    TransactionItems,
    KasbonRecords,
    KasbonPayments,
    StockPriceLogs,
    SyncQueue,
    LocalSettings,
  ],
  daos: [ProductDao, AuthDao],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? _openDefaultConnection());

  /// Constructor khusus unit test (mis. `NativeDatabase.memory()`).
  AppDatabase.forTesting(super.executor);

  static QueryExecutor _openDefaultConnection() {
    return driftDatabase(name: 'nata_pos_db');
  }

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON;');
          await customStatement('PRAGMA journal_mode = WAL;');
        },
        onCreate: (Migrator m) async {
          await m.createAll();
          await _createIndexesAndFts5();
        },
        onUpgrade: (Migrator m, int from, int to) async {
          if (from < 2) {
            await m.createTable(localSettings);
          }
          if (from < 3) {
            await m.addColumn(kasbonRecords, kasbonRecords.customerAddress);
          }
        },
      );

  Future<void> _createIndexesAndFts5() async {
    // Indeks performa & keunikan sesuai docs/ERD_SCHEMA.md
    await customStatement(
      '''
      CREATE INDEX IF NOT EXISTS idx_users_store_role
        ON users(store_id, role, is_active);
      ''',
    );
    await customStatement(
      '''
      CREATE UNIQUE INDEX IF NOT EXISTS idx_products_barcode_active
        ON products(store_id, barcode)
        WHERE barcode IS NOT NULL AND is_archived = 0;
      ''',
    );
    await customStatement(
      '''
      CREATE INDEX IF NOT EXISTS idx_product_units_product
        ON product_units(product_id);
      ''',
    );
    await customStatement(
      '''
      CREATE INDEX IF NOT EXISTS idx_trx_store_date
        ON transactions(store_id, trx_date, status);
      ''',
    );
    await customStatement(
      '''
      CREATE INDEX IF NOT EXISTS idx_trx_items_trx
        ON transaction_items(trx_id);
      ''',
    );

    // Virtual Table FTS5 untuk Autocomplete < 100ms
    await customStatement(
      '''
      CREATE VIRTUAL TABLE IF NOT EXISTS products_fts USING fts5(
        product_id UNINDEXED,
        name,
        barcode,
        category,
        tokenize = 'unicode61'
      );
      ''',
    );

    // Trigger 1: Insert produk aktif -> indeks ke products_fts
    await customStatement(
      '''
      CREATE TRIGGER IF NOT EXISTS trg_products_fts_ai
      AFTER INSERT ON products
      WHEN NEW.is_archived = 0
      BEGIN
        INSERT INTO products_fts(product_id, name, barcode, category)
        VALUES (NEW.product_id, NEW.name, COALESCE(NEW.barcode, ''), NEW.category);
      END;
      ''',
    );

    // Trigger 2: Update produk aktif / restore arsip -> perbarui entri products_fts
    await customStatement(
      '''
      CREATE TRIGGER IF NOT EXISTS trg_products_fts_au_active
      AFTER UPDATE OF name, barcode, category, is_archived ON products
      WHEN NEW.is_archived = 0
      BEGIN
        DELETE FROM products_fts WHERE product_id = OLD.product_id;
        INSERT INTO products_fts(product_id, name, barcode, category)
        VALUES (NEW.product_id, NEW.name, COALESCE(NEW.barcode, ''), NEW.category);
      END;
      ''',
    );

    // Trigger 3: Soft-delete produk (is_archived = 1) -> hapus dari products_fts
    await customStatement(
      '''
      CREATE TRIGGER IF NOT EXISTS trg_products_fts_au_archived
      AFTER UPDATE OF is_archived ON products
      WHEN NEW.is_archived = 1
      BEGIN
        DELETE FROM products_fts WHERE product_id = OLD.product_id;
      END;
      ''',
    );

    // Trigger 4: Pengaman pembersihan FTS5 bila terjadi penghapusan baris
    await customStatement(
      '''
      CREATE TRIGGER IF NOT EXISTS trg_products_fts_ad
      AFTER DELETE ON products
      BEGIN
        DELETE FROM products_fts WHERE product_id = OLD.product_id;
      END;
      ''',
    );
  }
}
