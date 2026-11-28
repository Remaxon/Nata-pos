import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nata_pos/core/constants/app_constants.dart';
import 'package:nata_pos/core/utils/pin_hasher.dart';
import 'package:nata_pos/data/local/app_database.dart';
import 'package:nata_pos/data/local/seed/toko_ayuk_seeder.dart';

final _uuidV4Regex = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  caseSensitive: false,
);

void main() {
  late AppDatabase db;
  late SeedResult seed;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    seed = await TokoAyukSeeder.seedIfEmpty(db);
  });

  tearDown(() async {
    await db.close();
  });

  group('Schema Integrity & Toko Ayuk Seeder', () {
    test('creates all 10 ERD tables, FTS5 virtual table, triggers, and FK', () async {
      final fkRow = await db.customSelect('PRAGMA foreign_keys;').getSingle();
      expect(fkRow.data.values.first, 1);

      final tableRows = await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name",
          )
          .get();
      final tableNames = tableRows.map((r) => r.read<String>('name')).toSet();

      expect(
        tableNames,
        containsAll(<String>[
          'stores',
          'users',
          'products',
          'product_units',
          'transactions',
          'transaction_items',
          'kasbon_records',
          'kasbon_payments',
          'stock_price_logs',
          'sync_queue',
          'products_fts',
        ]),
      );

      final triggerRows = await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'trigger'",
          )
          .get();
      final triggerNames =
          triggerRows.map((r) => r.read<String>('name')).toSet();

      expect(
        triggerNames,
        containsAll(<String>[
          'trg_products_fts_ai',
          'trg_products_fts_au_active',
          'trg_products_fts_au_archived',
          'trg_products_fts_ad',
        ]),
      );
    });

    test('seeds Toko Ayuk with UUID v4 PKs and stays idempotent', () async {
      expect(seed.seeded, isTrue);
      expect(_uuidV4Regex.hasMatch(seed.storeId), isTrue);
      expect(_uuidV4Regex.hasMatch(seed.masterUserId), isTrue);
      expect(_uuidV4Regex.hasMatch(seed.cashierUserId), isTrue);

      final store = await (db.select(db.stores)
            ..where((t) => t.storeId.equals(seed.storeId)))
          .getSingle();
      expect(store.storeName, TokoAyukSeeder.defaultStoreName);
      expect(store.planType, PlanType.free);

      final master = await (db.select(db.users)
            ..where((t) => t.userId.equals(seed.masterUserId)))
          .getSingle();
      expect(
        PinHasher.verifyPin(
          TokoAyukSeeder.defaultMasterPin,
          master.pinSalt,
          master.pinHash,
        ),
        isTrue,
      );

      final productsBefore = await db.select(db.products).get();
      expect(productsBefore.length, 8);
      for (final p in productsBefore) {
        expect(_uuidV4Regex.hasMatch(p.productId), isTrue);
      }

      // Pemanggilan kedua tidak boleh menggandakan data
      final secondSeed = await TokoAyukSeeder.seedIfEmpty(db);
      expect(secondSeed.seeded, isFalse);
      expect(secondSeed.storeId, seed.storeId);

      final productsAfter = await db.select(db.products).get();
      expect(productsAfter.length, 8);
    });

    test('enforces SQLite CHECK constraints from ERD_SCHEMA', () async {
      await expectLater(
        () => db.into(db.products).insert(
              ProductsCompanion.insert(
                storeId: seed.storeId,
                name: 'Produk Harga Negatif',
                costPrice: -100,
                sellPrice: 1000,
              ),
            ),
        throwsA(isA<SqliteException>()),
      );

      final activeProducts = await db.productDao.getActiveProducts(seed.storeId);
      await expectLater(
        () => db.into(db.productUnits).insert(
              ProductUnitsCompanion.insert(
                productId: activeProducts.first.productId,
                unitName: 'Invalid',
                conversionQty: 0,
                unitPrice: 1000,
              ),
            ),
        throwsA(isA<SqliteException>()),
      );
    });
  });

  group('FTS5 Search & Trigger Synchronization', () {
    test('searches products by name prefix, multi-word, barcode, and category',
        () async {
      final byPrefix =
          await db.productDao.searchProductsFts(seed.storeId, 'indo');
      expect(byPrefix.map((p) => p.name), ['Indomie Goreng']);

      final byMultiWord =
          await db.productDao.searchProductsFts(seed.storeId, 'minyak gor');
      expect(byMultiWord.map((p) => p.name), ['Minyak Goreng 2L']);

      final byBarcode =
          await db.productDao.searchProductsFts(seed.storeId, '8992761136017');
      expect(byBarcode.map((p) => p.name), ['Minyak Goreng 2L']);

      final byCategory =
          await db.productDao.searchProductsFts(seed.storeId, 'Minuman');
      expect(
        byCategory.map((p) => p.name),
        containsAll(<String>[
          'Teh Pucuk Harum 350ml',
          'Kopi Kapal Api Mix',
          'Aqua Gelas 220ml',
        ]),
      );

      // Input dengan karakter spesial FTS5 harus tetap aman (tanpa syntax error)
      final specialChars = await db.productDao.searchProductsFts(
        seed.storeId,
        'teh-pucuk (350ml) *"',
      );
      expect(specialChars.map((p) => p.name), ['Teh Pucuk Harum 350ml']);
    });

    test('triggers sync insert, update, soft-delete archive, and restore',
        () async {
      // 1. Insert produk baru -> otomatis masuk products_fts
      const newBarcode = '8999999000123';
      await db.into(db.products).insert(
            ProductsCompanion.insert(
              storeId: seed.storeId,
              barcode: const Value(newBarcode),
              name: 'Kecap Bango 520ml',
              category: const Value('Sembako'),
              baseUnit: const Value('Pouch'),
              costPrice: 18000,
              sellPrice: 21500,
              stockQty: const Value(10),
            ),
          );

      final afterInsert =
          await db.productDao.searchProductsFts(seed.storeId, 'bango');
      expect(afterInsert, hasLength(1));
      final insertedId = afterInsert.first.productId;

      // 2. Update nama -> nama lama hilang, nama baru muncul di FTS5
      await (db.update(db.products)
            ..where((t) => t.productId.equals(insertedId)))
          .write(const ProductsCompanion(name: Value('Kecap ABC Manis 520ml')));

      expect(
        await db.productDao.searchProductsFts(seed.storeId, 'bango'),
        isEmpty,
      );
      final afterUpdate =
          await db.productDao.searchProductsFts(seed.storeId, 'abc manis');
      expect(afterUpdate.map((p) => p.productId), [insertedId]);

      // 3. Soft-delete (is_archived = true) -> hilang dari FTS5 & katalog aktif,
      //    namun record tetap ada di tabel products (no hard-delete)
      await db.productDao.archiveProduct(insertedId);

      expect(
        await db.productDao.searchProductsFts(seed.storeId, 'abc'),
        isEmpty,
      );
      final archivedRow = await (db.select(db.products)
            ..where((t) => t.productId.equals(insertedId)))
          .getSingle();
      expect(archivedRow.isArchived, isTrue);
      expect(archivedRow.archivedAt, isNotNull);

      // Partial unique index: barcode produk terarsip boleh dipakai produk baru
      await db.into(db.products).insert(
            ProductsCompanion.insert(
              storeId: seed.storeId,
              barcode: const Value(newBarcode),
              name: 'Kecap Pengganti Baru',
              costPrice: 17000,
              sellPrice: 20000,
            ),
          );
      final reusedBarcode =
          await db.productDao.findByBarcode(seed.storeId, newBarcode);
      expect(reusedBarcode?.name, 'Kecap Pengganti Baru');

      // 4. Restore produk lain (tanpa konflik barcode) -> kembali muncul di FTS5
      final beras = (await db.productDao.searchProductsFts(
        seed.storeId,
        'pandan',
      ))
          .single;
      await db.productDao.archiveProduct(beras.productId);
      expect(
        await db.productDao.searchProductsFts(seed.storeId, 'pandan'),
        isEmpty,
      );

      await db.productDao.restoreProduct(beras.productId);
      final restored =
          await db.productDao.searchProductsFts(seed.storeId, 'pandan');
      expect(restored.map((p) => p.productId), [beras.productId]);
    });
  });

  group('Multi-Unit Conversion & ACID Stock Deduction', () {
    test('deducts base stock accurately for Paket (6) and Dus (12) + logs SALE',
        () async {
      final minyakMatches = await db.productDao
          .searchProductsWithUnitsFts(seed.storeId, 'Minyak Goreng');
      expect(minyakMatches, hasLength(1));

      final minyak = minyakMatches.first;
      expect(minyak.product.stockQty, 24);
      expect(minyak.units.map((u) => u.unitName), ['Botol', 'Paket', 'Dus']);
      expect(minyak.formattedStockBreakdown, '24 Botol (2 Dus)');

      final paketUnit = minyak.units.firstWhere((u) => u.unitName == 'Paket');
      final dusUnit = minyak.units.firstWhere((u) => u.unitName == 'Dus');

      // Jual 1 Paket (6 Botol) oleh Kasir
      final deductedPaket = await db.productDao.deductStockByUnit(
        storeId: seed.storeId,
        productId: minyak.product.productId,
        unitId: paketUnit.unitId,
        qty: 1,
        actorUserId: seed.cashierUserId,
        actorRole: UserRole.kasir,
      );
      expect(deductedPaket, 6);

      // Jual 1 Dus (12 Botol) oleh Master
      final deductedDus = await db.productDao.deductStockByUnit(
        storeId: seed.storeId,
        productId: minyak.product.productId,
        unitId: dusUnit.unitId,
        qty: 1,
        actorUserId: seed.masterUserId,
        actorRole: UserRole.master,
      );
      expect(deductedDus, 12);

      // Stok tersisa: 24 - 6 - 12 = 6 Botol
      final updated =
          await db.productDao.getProductWithUnits(minyak.product.productId);
      expect(updated!.product.stockQty, 6);

      // Verifikasi audit log `stock_price_logs`
      final saleLogs = await (db.select(db.stockPriceLogs)
            ..where(
              (t) =>
                  t.productId.equals(minyak.product.productId) &
                  t.actionType.equals(StockActionType.sale),
            ))
          .get();
      expect(saleLogs, hasLength(2));
      expect(saleLogs[0].stockDelta, -6);
      expect(saleLogs[0].oldValue, 24);
      expect(saleLogs[0].newValue, 18);
      expect(saleLogs[0].actorRole, UserRole.kasir);

      expect(saleLogs[1].stockDelta, -12);
      expect(saleLogs[1].oldValue, 18);
      expect(saleLogs[1].newValue, 6);
      expect(saleLogs[1].actorRole, UserRole.master);
    });

    test('converts Indomie Goreng Dus (40 Pcs) and Renceng (5 Pcs) accurately',
        () async {
      final indomie = (await db.productDao
              .searchProductsWithUnitsFts(seed.storeId, 'Indomie'))
          .single;
      expect(indomie.product.stockQty, 120);

      final dusUnit = indomie.units.firstWhere((u) => u.unitName == 'Dus');
      final rencengUnit =
          indomie.units.firstWhere((u) => u.unitName == 'Renceng');

      // 2 Dus = 80 Pcs
      final d1 = await db.productDao.deductStockByUnit(
        storeId: seed.storeId,
        productId: indomie.product.productId,
        unitId: dusUnit.unitId,
        qty: 2,
        actorUserId: seed.cashierUserId,
        actorRole: UserRole.kasir,
      );
      // 3 Renceng = 15 Pcs
      final d2 = await db.productDao.deductStockByUnit(
        storeId: seed.storeId,
        productId: indomie.product.productId,
        unitId: rencengUnit.unitId,
        qty: 3,
        actorUserId: seed.cashierUserId,
        actorRole: UserRole.kasir,
      );

      expect(d1, 80);
      expect(d2, 15);

      final remaining =
          await db.productDao.getProductWithUnits(indomie.product.productId);
      expect(remaining!.product.stockQty, 25);
    });
  });
}
