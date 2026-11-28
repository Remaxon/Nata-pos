import 'package:drift/drift.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/pin_hasher.dart';
import '../app_database.dart';
import '../tables/pos_tables.dart';

/// Hasil seeding awal Toko Ayuk (berguna untuk verifikasi & pengujian).
class SeedResult {
  const SeedResult({
    required this.seeded,
    required this.storeId,
    required this.masterUserId,
    required this.cashierUserId,
  });

  final bool seeded;
  final String storeId;
  final String masterUserId;
  final String cashierUserId;
}

/// Seeder data contoh **Toko Ayuk** (idempotent, 100% UUID v4 & INTEGER Rupiah).
abstract final class TokoAyukSeeder {
  static const String defaultStoreName = 'Toko Ayuk';
  static const String defaultMasterPin = '1234';
  static const String defaultCashierPin = '0000';

  /// Mengisi database dengan data contoh Toko Ayuk hanya jika tabel `stores`
  /// masih kosong. Aman dipanggil berulang kali saat startup aplikasi.
  static Future<SeedResult> seedIfEmpty(AppDatabase db) async {
    final existingStores = await db.select(db.stores).get();
    if (existingStores.isNotEmpty) {
      final store = existingStores.first;
      final storeUsers = await (db.select(db.users)
            ..where((t) => t.storeId.equals(store.storeId)))
          .get();
      final master = storeUsers.firstWhere(
        (u) => u.role == UserRole.master,
        orElse: () => storeUsers.first,
      );
      final cashier = storeUsers.firstWhere(
        (u) => u.role == UserRole.kasir,
        orElse: () => master,
      );
      return SeedResult(
        seeded: false,
        storeId: store.storeId,
        masterUserId: master.userId,
        cashierUserId: cashier.userId,
      );
    }

    return db.transaction(() async {
      final now = nowUtcIso8601();
      final storeId = generateUuidV4();
      final masterId = generateUuidV4();
      final cashierId = generateUuidV4();

      // 1. Toko Ayuk (Plan Free lokal)
      await db.into(db.stores).insert(
            StoresCompanion.insert(
              storeId: Value(storeId),
              storeName: defaultStoreName,
              address: const Value('Jl. Merdeka No. 12, Karanganyar'),
              phone: const Value('081234567890'),
              planType: const Value(PlanType.free),
              receiptHeader: const Value('TOKO AYUK — SEMBAKO & KEBUTUHAN HARIAN'),
              receiptFooter: const Value('Terima kasih telah berbelanja di Toko Ayuk!'),
              paperSize: const Value(NataConstants.paperSize58mm),
              minStockDefault: const Value(NataConstants.defaultMinStock),
              deviceCode: const Value('D1'),
              updatedAt: Value(now),
            ),
          );

      // 2. Pengguna Master & Kasir dengan PIN 4 digit salted SHA-256
      final masterSalt = PinHasher.generateSalt();
      final cashierSalt = PinHasher.generateSalt();

      await db.into(db.users).insert(
            UsersCompanion.insert(
              userId: Value(masterId),
              storeId: storeId,
              fullName: 'Ayuk (Pemilik)',
              role: UserRole.master,
              pinHash: PinHasher.hashPin(defaultMasterPin, masterSalt),
              pinSalt: masterSalt,
              deviceId: const Value('D1-LOCAL'),
              updatedAt: Value(now),
            ),
          );

      await db.into(db.users).insert(
            UsersCompanion.insert(
              userId: Value(cashierId),
              storeId: storeId,
              fullName: 'Siti (Kasir 1)',
              role: UserRole.kasir,
              pinHash: PinHasher.hashPin(defaultCashierPin, cashierSalt),
              pinSalt: cashierSalt,
              deviceId: const Value('D1-LOCAL'),
              updatedAt: Value(now),
            ),
          );

      // 3. Katalog produk khas warung Toko Ayuk + multi-satuan
      final seedCatalog = <_SeedProduct>[
        const _SeedProduct(
          name: 'Beras Pandan 5kg',
          barcode: '8991002100011',
          category: 'Sembako',
          baseUnit: 'Karung',
          costPrice: 62000,
          sellPrice: 68000,
          stockQty: 12,
          minStock: 5,
          units: [
            _SeedUnit('Karung', 1, 68000, true),
          ],
        ),
        const _SeedProduct(
          name: 'Minyak Goreng 2L',
          barcode: '8992761136017',
          category: 'Sembako',
          baseUnit: 'Botol',
          costPrice: 28000,
          sellPrice: 34000,
          stockQty: 24,
          minStock: 6,
          units: [
            _SeedUnit('Botol', 1, 34000, true),
            _SeedUnit('Paket', 6, 198000, false),
            _SeedUnit('Dus', 12, 390000, false),
          ],
        ),
        const _SeedProduct(
          name: 'Indomie Goreng',
          barcode: '089686010947',
          category: 'Sembako',
          baseUnit: 'Pcs',
          costPrice: 2800,
          sellPrice: 3500,
          stockQty: 120,
          minStock: 20,
          units: [
            _SeedUnit('Pcs', 1, 3500, true),
            _SeedUnit('Renceng', 5, 17000, false),
            _SeedUnit('Dus', 40, 128000, false),
          ],
        ),
        const _SeedProduct(
          name: 'Gas LPG 3kg',
          barcode: null,
          category: 'Kebutuhan',
          baseUnit: 'Tabung',
          costPrice: 15000,
          sellPrice: 18000,
          stockQty: 2,
          minStock: 5,
          units: [
            _SeedUnit('Tabung', 1, 18000, true),
          ],
        ),
        const _SeedProduct(
          name: 'Teh Pucuk Harum 350ml',
          barcode: '8996001600269',
          category: 'Minuman',
          baseUnit: 'Botol',
          costPrice: 3000,
          sellPrice: 4000,
          stockQty: 48,
          minStock: 12,
          units: [
            _SeedUnit('Botol', 1, 4000, true),
            _SeedUnit('Dus', 24, 88000, false),
          ],
        ),
        const _SeedProduct(
          name: 'Kopi Kapal Api Mix',
          barcode: '8991002101216',
          category: 'Minuman',
          baseUnit: 'Sachet',
          costPrice: 1500,
          sellPrice: 2000,
          stockQty: 50,
          minStock: 10,
          units: [
            _SeedUnit('Sachet', 1, 2000, true),
            _SeedUnit('Renceng', 10, 18500, false),
          ],
        ),
        const _SeedProduct(
          name: 'Gula Pasir Gulaku 1kg',
          barcode: '8993175530016',
          category: 'Sembako',
          baseUnit: 'Pack',
          costPrice: 15500,
          sellPrice: 17500,
          stockQty: 18,
          minStock: 5,
          units: [
            _SeedUnit('Pack', 1, 17500, true),
          ],
        ),
        const _SeedProduct(
          name: 'Aqua Gelas 220ml',
          barcode: '8886008101053',
          category: 'Minuman',
          baseUnit: 'Cup',
          costPrice: 450,
          sellPrice: 1000,
          stockQty: 96,
          minStock: 24,
          units: [
            _SeedUnit('Cup', 1, 1000, true),
            _SeedUnit('Dus', 48, 38000, false),
          ],
        ),
      ];

      for (final item in seedCatalog) {
        final productId = generateUuidV4();
        await db.into(db.products).insert(
              ProductsCompanion.insert(
                productId: Value(productId),
                storeId: storeId,
                barcode: Value(item.barcode),
                name: item.name,
                category: Value(item.category),
                baseUnit: Value(item.baseUnit),
                costPrice: item.costPrice,
                sellPrice: item.sellPrice,
                stockQty: Value(item.stockQty),
                minStock: Value(item.minStock),
                updatedAt: Value(now),
              ),
            );

        for (final unit in item.units) {
          await db.into(db.productUnits).insert(
                ProductUnitsCompanion.insert(
                  unitId: Value(generateUuidV4()),
                  productId: productId,
                  unitName: unit.unitName,
                  conversionQty: unit.conversionQty,
                  unitPrice: unit.unitPrice,
                  isBase: Value(unit.isBase),
                  updatedAt: Value(now),
                ),
              );
        }

        await db.into(db.stockPriceLogs).insert(
              StockPriceLogsCompanion.insert(
                logId: Value(generateUuidV4()),
                storeId: storeId,
                productId: productId,
                actorUserId: masterId,
                actorRole: UserRole.master,
                actionType: StockActionType.restock,
                stockDelta: Value(item.stockQty),
                oldValue: const Value(0),
                newValue: Value(item.stockQty),
                note: const Value('Stok awal seed Toko Ayuk'),
                createdAt: Value(now),
              ),
            );
      }

      return SeedResult(
        seeded: true,
        storeId: storeId,
        masterUserId: masterId,
        cashierUserId: cashierId,
      );
    });
  }
}

class _SeedProduct {
  const _SeedProduct({
    required this.name,
    required this.barcode,
    required this.category,
    required this.baseUnit,
    required this.costPrice,
    required this.sellPrice,
    required this.stockQty,
    required this.minStock,
    required this.units,
  });

  final String name;
  final String? barcode;
  final String category;
  final String baseUnit;
  final int costPrice;
  final int sellPrice;
  final int stockQty;
  final int minStock;
  final List<_SeedUnit> units;
}

class _SeedUnit {
  const _SeedUnit(
    this.unitName,
    this.conversionQty,
    this.unitPrice,
    this.isBase,
  );

  final String unitName;
  final int conversionQty;
  final int unitPrice;
  final bool isBase;
}
