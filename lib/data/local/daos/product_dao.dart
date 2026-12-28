import 'package:drift/drift.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/chunked_query.dart';
import '../../../core/utils/unit_converter.dart';
import '../app_database.dart';
import '../tables/pos_tables.dart';

part 'product_dao.g.dart';

/// Gabungan entitas [Product] beserta daftar multi-satuan [ProductUnit].
class ProductWithUnits {
  const ProductWithUnits({
    required this.product,
    required this.units,
  });

  final Product product;
  final List<ProductUnit> units;

  ProductUnit? get baseUnitEntry {
    for (final unit in units) {
      if (unit.isBase) return unit;
    }
    return units.isNotEmpty ? units.first : null;
  }

  String get formattedStockBreakdown => UnitConverter.formatStockBreakdown(
        baseStockQty: product.stockQty,
        baseUnitName: product.baseUnit,
        units: units
            .map(
              (u) => UnitConversionSpec(
                unitName: u.unitName,
                conversionQty: u.conversionQty,
                unitPrice: u.unitPrice,
                isBase: u.isBase,
              ),
            )
            .toList(),
      );
}

/// DAO katalog produk, pencarian FTS5 (< 100ms), soft-delete, dan multi-satuan.
@DriftAccessor(tables: [Products, ProductUnits, StockPriceLogs])
class ProductDao extends DatabaseAccessor<AppDatabase> with _$ProductDaoMixin {
  ProductDao(super.db);

  /// Mengonversi input pengguna menjadi ekspresi `MATCH` FTS5 yang aman dari
  /// karakter spesial dan mendukung pencarian awalan (*prefix wildcard*).
  static String buildFtsMatchQuery(String rawQuery) {
    final tokens = rawQuery
        .trim()
        .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
        .where((token) => token.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return '';
    return tokens.map((token) => '"$token"*').join(' ');
  }

  /// Pencarian cepat menggunakan virtual table `products_fts` (FTS5 unicode61).
  /// Hanya mengembalikan produk aktif (`is_archived = 0`) pada [storeId].
  Future<List<Product>> searchProductsFts(
    String storeId,
    String query, {
    int limit = 20,
  }) async {
    final ftsQuery = buildFtsMatchQuery(query);
    if (ftsQuery.isEmpty) {
      return getActiveProducts(storeId, limit: limit);
    }

    final rows = await customSelect(
      '''
      SELECT p.*
      FROM products_fts
      INNER JOIN products p ON p.product_id = products_fts.product_id
      WHERE products_fts MATCH ?
        AND p.store_id = ?
        AND p.is_archived = 0
      ORDER BY bm25(products_fts), p.name ASC
      LIMIT ?
      ''',
      variables: [
        Variable.withString(ftsQuery),
        Variable.withString(storeId),
        Variable.withInt(limit),
      ],
      readsFrom: {products},
    ).get();

    return Future.wait(rows.map(products.mapFromRow));
  }

  /// Mencari produk aktif beserta daftar multi-satuannya menggunakan FTS5.
  Future<List<ProductWithUnits>> searchProductsWithUnitsFts(
    String storeId,
    String query, {
    int limit = 20,
  }) async {
    final matchedProducts = await searchProductsFts(
      storeId,
      query,
      limit: limit,
    );
    return _attachUnits(matchedProducts);
  }

  /// Mengambil daftar produk aktif (tidak diarsipkan) terurut alfabet.
  Future<List<Product>> getActiveProducts(
    String storeId, {
    String? category,
    int? limit,
  }) {
    final query = select(products)
      ..where((t) {
        final base = t.storeId.equals(storeId) & t.isArchived.equals(false);
        if (category != null && category.isNotEmpty && category != 'Semua') {
          return base & t.category.equals(category);
        }
        return base;
      })
      ..orderBy([(t) => OrderingTerm.asc(t.name)]);

    if (limit != null) {
      query.limit(limit);
    }
    return query.get();
  }

  /// Memantau perubahan daftar produk aktif secara reaktif.
  Stream<List<Product>> watchActiveProducts(
    String storeId, {
    String? category,
  }) {
    final query = select(products)
      ..where((t) {
        final base = t.storeId.equals(storeId) & t.isArchived.equals(false);
        if (category != null && category.isNotEmpty && category != 'Semua') {
          return base & t.category.equals(category);
        }
        return base;
      })
      ..orderBy([(t) => OrderingTerm.asc(t.name)]);

    return query.watch();
  }

  /// Mencari produk aktif berdasarkan barcode eksak.
  Future<Product?> findByBarcode(String storeId, String barcode) {
    final normalized = barcode.trim();
    if (normalized.isEmpty) return Future.value(null);
    return (select(products)
          ..where(
            (t) =>
                t.storeId.equals(storeId) &
                t.barcode.equals(normalized) &
                t.isArchived.equals(false),
          ))
        .getSingleOrNull();
  }

  /// Mengambil seluruh satuan (`product_units`) milik satu produk terurut
  /// dari satuan terkecil (`conversion_qty ASC`).
  Future<List<ProductUnit>> getUnitsForProduct(String productId) {
    return (select(productUnits)
          ..where((t) => t.productId.equals(productId))
          ..orderBy([(t) => OrderingTerm.asc(t.conversionQty)]))
        .get();
  }

  /// Mengambil satu produk beserta daftar multi-satuannya.
  Future<ProductWithUnits?> getProductWithUnits(String productId) async {
    final product = await (select(products)
          ..where((t) => t.productId.equals(productId)))
        .getSingleOrNull();
    if (product == null) return null;
    final units = await getUnitsForProduct(productId);
    return ProductWithUnits(product: product, units: units);
  }

  /// Soft-delete produk (`is_archived = true`, `archived_at = UTC`).
  /// Trigger `trg_products_fts_au_archived` otomatis menghapusnya dari FTS5.
  Future<int> archiveProduct(String productId) {
    final now = nowUtcIso8601();
    return (update(products)..where((t) => t.productId.equals(productId)))
        .write(
      ProductsCompanion(
        isArchived: const Value(true),
        archivedAt: Value(now),
        updatedAt: Value(now),
      ),
    );
  }

  /// Mengaktifkan kembali produk yang diarsipkan.
  /// Trigger `trg_products_fts_au_active` otomatis memasukkannya kembali ke FTS5.
  Future<int> restoreProduct(String productId) {
    final now = nowUtcIso8601();
    return (update(products)..where((t) => t.productId.equals(productId)))
        .write(
      ProductsCompanion(
        isArchived: const Value(false),
        archivedAt: const Value(null),
        updatedAt: Value(now),
      ),
    );
  }

  /// Memotong stok produk berdasarkan konversi multi-satuan (`qty * conversion_qty`)
  /// dan mencatat audit log di `stock_price_logs` secara atomik (ACID).
  ///
  /// Mengembalikan jumlah potongan pada satuan dasar (`baseUnitsDeducted`).
  Future<int> deductStockByUnit({
    required String storeId,
    required String productId,
    required String unitId,
    required int qty,
    required String actorUserId,
    required String actorRole,
    String note = '',
  }) async {
    return transaction(() async {
      final product = await (select(products)
            ..where(
              (t) =>
                  t.productId.equals(productId) &
                  t.storeId.equals(storeId) &
                  t.isArchived.equals(false),
            ))
          .getSingle();

      final unit = await (select(productUnits)
            ..where(
              (t) => t.unitId.equals(unitId) & t.productId.equals(productId),
            ))
          .getSingle();

      final baseUnitsDeducted = UnitConverter.toBaseUnits(
        qty: qty,
        conversionQty: unit.conversionQty,
      );
      final oldStock = product.stockQty;
      final newStock = oldStock - baseUnitsDeducted;
      final now = nowUtcIso8601();

      await (update(products)..where((t) => t.productId.equals(productId)))
          .write(
        ProductsCompanion(
          stockQty: Value(newStock),
          updatedAt: Value(now),
        ),
      );

      await into(stockPriceLogs).insert(
        StockPriceLogsCompanion.insert(
          storeId: storeId,
          productId: productId,
          actorUserId: actorUserId,
          actorRole: actorRole,
          actionType: StockActionType.sale,
          stockDelta: Value(-baseUnitsDeducted),
          oldValue: Value(oldStock),
          newValue: Value(newStock),
          note: Value(
            note.isEmpty
                ? 'Penjualan $qty ${unit.unitName} ($baseUnitsDeducted ${product.baseUnit})'
                : note,
          ),
          createdAt: Value(now),
        ),
      );

      return baseUnitsDeducted;
    });
  }

  Future<List<ProductWithUnits>> _attachUnits(List<Product> productList) async {
    if (productList.isEmpty) return const [];
    final productIds = productList.map((p) => p.productId).toList();
    final allUnits = await fetchInChunks<String, ProductUnit>(
      productIds,
      (chunk) => (select(productUnits)
            ..where((t) => t.productId.isIn(chunk))
            ..orderBy([(t) => OrderingTerm.asc(t.conversionQty)]))
          .get(),
    );

    final unitsByProduct = <String, List<ProductUnit>>{};
    for (final unit in allUnits) {
      unitsByProduct.putIfAbsent(unit.productId, () => []).add(unit);
    }

    return productList
        .map(
          (product) => ProductWithUnits(
            product: product,
            units: unitsByProduct[product.productId] ?? const [],
          ),
        )
        .toList();
  }
}
