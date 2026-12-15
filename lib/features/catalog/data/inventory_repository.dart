import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/unit_converter.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../../data/local/tables/pos_tables.dart';
import '../services/bulk_product_import_service.dart';

/// Pengecualian validasi input pada modul Stok & Harga.
class InventoryValidationException implements Exception {
  const InventoryValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Jenis alasan Retur Barang (mengurangi stok & tercatat di `stock_price_logs`).
enum ReturnReason {
  damaged('Barang Rusak'),
  expired('Kedaluwarsa'),
  supplier('Ke Supplier');

  const ReturnReason(this.label);
  final String label;
}

/// Status kedaluwarsa produk berdasarkan `products.expired_date` (`YYYY-MM-DD`).
enum ExpiryStatus { none, safe, nearExpiry, expired }

/// Draf baris multi-satuan untuk Form Tambah / Edit Barang.
class ProductUnitDraft {
  const ProductUnitDraft({
    this.unitId,
    required this.unitName,
    required this.conversionQty,
    required this.unitPrice,
    this.isBase = false,
  });

  final String? unitId;
  final String unitName;
  final int conversionQty;
  final int unitPrice;
  final bool isBase;
}

/// Input penyimpanan (Tambah / Edit) barang lengkap dengan multi-satuan.
class SaveProductInput {
  const SaveProductInput({
    required this.storeId,
    required this.actorUserId,
    required this.actorRole,
    this.productId,
    required this.name,
    this.barcode,
    this.category = 'Umum',
    required this.baseUnit,
    required this.costPrice,
    required this.sellPrice,
    required this.stockQty,
    this.minStock = NataConstants.defaultMinStock,
    this.expiredDate,
    this.extraUnits = const [],
  });

  final String storeId;
  final String actorUserId;
  final String actorRole;
  final String? productId;
  final String name;
  final String? barcode;
  final String category;
  final String baseUnit;
  final int costPrice;
  final int sellPrice;
  final int stockQty;
  final int minStock;
  final String? expiredDate;
  final List<ProductUnitDraft> extraUnits;
}

/// Item baris restock massal dari Daftar Kulakan.
class KulakanRestockItem {
  const KulakanRestockItem({required this.productId, required this.qtyToAdd});

  final String productId;
  final int qtyToAdd;
}

/// Hasil akhir penyimpanan massal impor barang Excel/CSV dalam 1 transaksi ACID.
class BulkImportCommitResult {
  const BulkImportCommitResult({
    required this.importedCount,
    required this.skippedDuplicateCount,
  });

  final int importedCount;
  final int skippedDuplicateCount;
}

/// Repository Manajemen Barang, Multi-Satuan, Stok Masuk, Retur, Daftar Kulakan,
/// Soft-Delete (`is_archived`), dan Audit Log Penuh (`stock_price_logs` — BR-02).
///
/// WAJIB: Seluruh perubahan harga dan stok oleh **Master maupun Kasir** selalu
/// terekam ke `stock_price_logs` dengan `actor_user_id`, `actor_role`, & `stock_delta`.
class InventoryRepository {
  InventoryRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  DateTime _nowUtc() => _clock().toUtc();

  /// Mengevaluasi status kedaluwarsa suatu produk (`expired` <= hari ini,
  /// `nearExpiry` <= 30 hari dari sekarang).
  static ExpiryStatus evaluateExpiry(
    String? expiredDateIso, {
    DateTime? referenceDate,
    int warningDays = 30,
  }) {
    if (expiredDateIso == null || expiredDateIso.trim().isEmpty) {
      return ExpiryStatus.none;
    }
    final parsed = DateTime.tryParse(expiredDateIso.trim());
    if (parsed == null) return ExpiryStatus.none;

    final now = referenceDate ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final expDay = DateTime(parsed.year, parsed.month, parsed.day);
    final diffDays = expDay.difference(today).inDays;

    if (diffDays <= 0) return ExpiryStatus.expired;
    if (diffDays <= warningDays) return ExpiryStatus.nearExpiry;
    return ExpiryStatus.safe;
  }

  /// Saran jumlah kulakan otomatis untuk produk dengan stok menipis.
  static int suggestKulakanQty(Product product) {
    final target = product.minStock > 0 ? product.minStock * 2 : 10;
    final needed = target - product.stockQty;
    if (needed >= 5) return needed;
    return needed > 0 ? needed : 5;
  }

  /// Menyimpan barang baru atau memperbarui barang yang ada beserta tabel
  /// multi-satuannya, serta mencatat audit log (`BR-02`) untuk Master & Kasir.
  Future<ProductWithUnits> saveProduct(SaveProductInput input) async {
    final cleanName = input.name.trim();
    final cleanBaseUnit = input.baseUnit.trim();
    final cleanCategory = input.category.trim().isEmpty
        ? 'Umum'
        : input.category.trim();
    final rawBarcode = input.barcode?.trim();
    final cleanBarcode = (rawBarcode == null || rawBarcode.isEmpty)
        ? null
        : rawBarcode;
    final rawExpired = input.expiredDate?.trim();
    final cleanExpired = (rawExpired == null || rawExpired.isEmpty)
        ? null
        : rawExpired;

    if (cleanName.length < 2) {
      throw const InventoryValidationException(
        'Nama barang minimal 2 karakter.',
      );
    }
    if (cleanBaseUnit.isEmpty) {
      throw const InventoryValidationException('Satuan dasar wajib diisi.');
    }
    if (input.costPrice < 0 || input.sellPrice < 0) {
      throw const InventoryValidationException(
        'Harga beli (HPP) dan harga jual tidak boleh negatif.',
      );
    }
    if (input.stockQty < 0 || input.minStock < 0) {
      throw const InventoryValidationException(
        'Stok dan batas minimal stok tidak boleh negatif.',
      );
    }
    if (cleanExpired != null && DateTime.tryParse(cleanExpired) == null) {
      throw const InventoryValidationException(
        'Format tanggal kedaluwarsa tidak valid (gunakan YYYY-MM-DD).',
      );
    }

    // Validasi satuan tambahan
    for (final unit in input.extraUnits) {
      if (unit.unitName.trim().isEmpty) {
        throw const InventoryValidationException(
          'Nama satuan tambahan tidak boleh kosong.',
        );
      }
      if (unit.conversionQty < 2) {
        throw InventoryValidationException(
          'Isi konversi untuk satuan "${unit.unitName}" minimal 2 $cleanBaseUnit.',
        );
      }
      if (unit.unitPrice < 0) {
        throw InventoryValidationException(
          'Harga jual satuan "${unit.unitName}" tidak boleh negatif.',
        );
      }
    }

    return _db.transaction(() async {
      final store = await (_db.select(
        _db.stores,
      )..where((t) => t.storeId.equals(input.storeId))).getSingle();
      final isPro = store.planType == PlanType.pro;
      final syncStatus = isPro ? SyncStatus.pending : SyncStatus.synced;
      final nowIso = _nowUtc().toIso8601String();

      // Cek duplikasi barcode aktif pada produk lain
      if (cleanBarcode != null) {
        final existingByBarcode = await _db.productDao.findByBarcode(
          input.storeId,
          cleanBarcode,
        );
        if (existingByBarcode != null &&
            existingByBarcode.productId != input.productId) {
          throw InventoryValidationException(
            'Barcode "$cleanBarcode" sudah dipakai oleh "${existingByBarcode.name}".',
          );
        }
      }

      if (input.productId == null) {
        // MODE TAMBAH BARANG BARU
        final productId = generateUuidV4();
        await _db
            .into(_db.products)
            .insert(
              ProductsCompanion.insert(
                productId: Value(productId),
                storeId: input.storeId,
                barcode: Value(cleanBarcode),
                name: cleanName,
                category: Value(cleanCategory),
                baseUnit: Value(cleanBaseUnit),
                costPrice: input.costPrice,
                sellPrice: input.sellPrice,
                stockQty: Value(input.stockQty),
                minStock: Value(input.minStock),
                expiredDate: Value(cleanExpired),
                syncStatus: Value(syncStatus),
                updatedAt: Value(nowIso),
              ),
            );

        await _replaceUnits(
          productId: productId,
          baseUnitName: cleanBaseUnit,
          baseSellPrice: input.sellPrice,
          extraUnits: input.extraUnits,
          nowIso: nowIso,
        );

        if (input.stockQty > 0) {
          await _insertAuditLog(
            storeId: input.storeId,
            productId: productId,
            actorUserId: input.actorUserId,
            actorRole: input.actorRole,
            actionType: StockActionType.restock,
            stockDelta: input.stockQty,
            oldValue: 0,
            newValue: input.stockQty,
            note: 'Stok awal tambah barang "$cleanName"',
            nowIso: nowIso,
            syncStatus: syncStatus,
            enqueueDelta: isPro,
          );
        }

        if (isPro) {
          await _enqueueProductUpsert(productId, input.storeId, nowIso);
        }

        return (await _db.productDao.getProductWithUnits(productId))!;
      }

      // MODE EDIT BARANG
      final existing =
          await (_db.select(_db.products)..where(
                (t) =>
                    t.productId.equals(input.productId!) &
                    t.storeId.equals(input.storeId),
              ))
              .getSingleOrNull();
      if (existing == null) {
        throw const InventoryValidationException('Produk tidak ditemukan.');
      }

      await (_db.update(
        _db.products,
      )..where((t) => t.productId.equals(existing.productId))).write(
        ProductsCompanion(
          barcode: Value(cleanBarcode),
          name: Value(cleanName),
          category: Value(cleanCategory),
          baseUnit: Value(cleanBaseUnit),
          costPrice: Value(input.costPrice),
          sellPrice: Value(input.sellPrice),
          stockQty: Value(input.stockQty),
          minStock: Value(input.minStock),
          expiredDate: Value(cleanExpired),
          syncStatus: Value(syncStatus),
          updatedAt: Value(nowIso),
        ),
      );

      await _replaceUnits(
        productId: existing.productId,
        baseUnitName: cleanBaseUnit,
        baseSellPrice: input.sellPrice,
        extraUnits: input.extraUnits,
        nowIso: nowIso,
      );

      // WAJIB BR-02: Catat seluruh perubahan harga & stok oleh Master maupun Kasir
      if (existing.sellPrice != input.sellPrice) {
        await _insertAuditLog(
          storeId: input.storeId,
          productId: existing.productId,
          actorUserId: input.actorUserId,
          actorRole: input.actorRole,
          actionType: StockActionType.priceUpdate,
          stockDelta: 0,
          oldValue: existing.sellPrice,
          newValue: input.sellPrice,
          note:
              'Ubah harga jual: ${formatRupiah(existing.sellPrice)} -> ${formatRupiah(input.sellPrice)}',
          nowIso: nowIso,
          syncStatus: syncStatus,
          enqueueDelta: isPro,
        );
      }

      if (existing.costPrice != input.costPrice) {
        await _insertAuditLog(
          storeId: input.storeId,
          productId: existing.productId,
          actorUserId: input.actorUserId,
          actorRole: input.actorRole,
          actionType: StockActionType.priceUpdate,
          stockDelta: 0,
          oldValue: existing.costPrice,
          newValue: input.costPrice,
          note:
              'Ubah harga modal/HPP: ${formatRupiah(existing.costPrice)} -> ${formatRupiah(input.costPrice)}',
          nowIso: nowIso,
          syncStatus: syncStatus,
          enqueueDelta: isPro,
        );
      }

      if (existing.stockQty != input.stockQty) {
        final delta = input.stockQty - existing.stockQty;
        await _insertAuditLog(
          storeId: input.storeId,
          productId: existing.productId,
          actorUserId: input.actorUserId,
          actorRole: input.actorRole,
          actionType: delta >= 0
              ? StockActionType.restock
              : StockActionType.retur,
          stockDelta: delta,
          oldValue: existing.stockQty,
          newValue: input.stockQty,
          note: 'Penyesuaian stok manual ($delta $cleanBaseUnit)',
          nowIso: nowIso,
          syncStatus: syncStatus,
          enqueueDelta: isPro,
        );
      }

      if (isPro) {
        await _enqueueProductUpsert(existing.productId, input.storeId, nowIso);
      }

      return (await _db.productDao.getProductWithUnits(existing.productId))!;
    });
  }

  /// Mencatat Stok Masuk (kulakan / restock satuan tunggal maupun grosir) +
  /// audit log `RESTOCK` (`BR-02`) untuk Master & Kasir.
  Future<Product> recordStockIn({
    required String storeId,
    required String productId,
    required int qty,
    int conversionQty = 1,
    String? unitName,
    required String actorUserId,
    required String actorRole,
    String note = '',
  }) async {
    if (qty < 1) {
      throw const InventoryValidationException('Jumlah stok masuk minimal 1.');
    }
    if (conversionQty < 1) {
      throw const InventoryValidationException('Konversi satuan minimal 1.');
    }

    return _db.transaction(() async {
      final store = await (_db.select(
        _db.stores,
      )..where((t) => t.storeId.equals(storeId))).getSingle();
      final product =
          await (_db.select(_db.products)..where(
                (t) =>
                    t.productId.equals(productId) &
                    t.storeId.equals(storeId) &
                    t.isArchived.equals(false),
              ))
              .getSingleOrNull();
      if (product == null) {
        throw const InventoryValidationException(
          'Produk aktif tidak ditemukan.',
        );
      }

      final addedBase = UnitConverter.toBaseUnits(
        qty: qty,
        conversionQty: conversionQty,
      );
      final oldStock = product.stockQty;
      final newStock = oldStock + addedBase;
      final isPro = store.planType == PlanType.pro;
      final syncStatus = isPro ? SyncStatus.pending : SyncStatus.synced;
      final nowIso = _nowUtc().toIso8601String();
      final labelUnit = unitName ?? product.baseUnit;
      final cleanNote = note.trim().isEmpty
          ? 'Stok masuk +$qty $labelUnit (+$addedBase ${product.baseUnit})'
          : 'Stok masuk +$qty $labelUnit · ${note.trim()}';

      await (_db.update(
        _db.products,
      )..where((t) => t.productId.equals(product.productId))).write(
        ProductsCompanion(
          stockQty: Value(newStock),
          syncStatus: Value(syncStatus),
          updatedAt: Value(nowIso),
        ),
      );

      await _insertAuditLog(
        storeId: storeId,
        productId: product.productId,
        actorUserId: actorUserId,
        actorRole: actorRole,
        actionType: StockActionType.restock,
        stockDelta: addedBase,
        oldValue: oldStock,
        newValue: newStock,
        note: cleanNote,
        nowIso: nowIso,
        syncStatus: syncStatus,
        enqueueDelta: isPro,
      );

      return (_db.select(
        _db.products,
      )..where((t) => t.productId.equals(product.productId))).getSingle();
    });
  }

  /// Mencatat Retur Barang (Rusak / Kedaluwarsa / Ke Supplier) dengan validasi
  /// stok cukup + audit log `RETUR` (`stock_delta` negatif) untuk Master & Kasir.
  Future<Product> recordStockReturn({
    required String storeId,
    required String productId,
    required int qty,
    int conversionQty = 1,
    String? unitName,
    required ReturnReason reason,
    required String actorUserId,
    required String actorRole,
    String note = '',
  }) async {
    if (qty < 1) {
      throw const InventoryValidationException('Jumlah retur minimal 1.');
    }
    if (conversionQty < 1) {
      throw const InventoryValidationException('Konversi satuan minimal 1.');
    }

    return _db.transaction(() async {
      final store = await (_db.select(
        _db.stores,
      )..where((t) => t.storeId.equals(storeId))).getSingle();
      final product =
          await (_db.select(_db.products)..where(
                (t) =>
                    t.productId.equals(productId) &
                    t.storeId.equals(storeId) &
                    t.isArchived.equals(false),
              ))
              .getSingleOrNull();
      if (product == null) {
        throw const InventoryValidationException(
          'Produk aktif tidak ditemukan.',
        );
      }

      final deductedBase = UnitConverter.toBaseUnits(
        qty: qty,
        conversionQty: conversionQty,
      );
      if (deductedBase > product.stockQty) {
        throw InventoryValidationException(
          'Jumlah retur ($deductedBase ${product.baseUnit}) melebihi stok tersedia (${product.stockQty} ${product.baseUnit}).',
        );
      }

      final oldStock = product.stockQty;
      final newStock = oldStock - deductedBase;
      final isPro = store.planType == PlanType.pro;
      final syncStatus = isPro ? SyncStatus.pending : SyncStatus.synced;
      final nowIso = _nowUtc().toIso8601String();
      final labelUnit = unitName ?? product.baseUnit;
      final detail = note.trim();
      final fullNote = detail.isEmpty
          ? '[${reason.label}] Retur $qty $labelUnit (-$deductedBase ${product.baseUnit})'
          : '[${reason.label}] $detail ($qty $labelUnit)';

      await (_db.update(
        _db.products,
      )..where((t) => t.productId.equals(product.productId))).write(
        ProductsCompanion(
          stockQty: Value(newStock),
          syncStatus: Value(syncStatus),
          updatedAt: Value(nowIso),
        ),
      );

      await _insertAuditLog(
        storeId: storeId,
        productId: product.productId,
        actorUserId: actorUserId,
        actorRole: actorRole,
        actionType: StockActionType.retur,
        stockDelta: -deductedBase,
        oldValue: oldStock,
        newValue: newStock,
        note: fullNote,
        nowIso: nowIso,
        syncStatus: syncStatus,
        enqueueDelta: isPro,
      );

      return (_db.select(
        _db.products,
      )..where((t) => t.productId.equals(product.productId))).getSingle();
    });
  }

  /// Mencatat Stok Masuk massal dari Daftar Kulakan dalam 1 transaksi atomik.
  Future<int> recordBulkRestockFromKulakan({
    required String storeId,
    required List<KulakanRestockItem> items,
    required String actorUserId,
    required String actorRole,
  }) async {
    final validItems = items.where((i) => i.qtyToAdd > 0).toList();
    if (validItems.isEmpty) {
      throw const InventoryValidationException(
        'Pilih minimal 1 barang kulakan dengan jumlah >= 1.',
      );
    }

    return _db.transaction(() async {
      final store = await (_db.select(
        _db.stores,
      )..where((t) => t.storeId.equals(storeId))).getSingle();
      final isPro = store.planType == PlanType.pro;
      final syncStatus = isPro ? SyncStatus.pending : SyncStatus.synced;
      final nowIso = _nowUtc().toIso8601String();
      var updatedCount = 0;

      for (final entry in validItems) {
        final product =
            await (_db.select(_db.products)..where(
                  (t) =>
                      t.productId.equals(entry.productId) &
                      t.storeId.equals(storeId) &
                      t.isArchived.equals(false),
                ))
                .getSingleOrNull();
        if (product == null) continue;

        final oldStock = product.stockQty;
        final newStock = oldStock + entry.qtyToAdd;

        await (_db.update(
          _db.products,
        )..where((t) => t.productId.equals(product.productId))).write(
          ProductsCompanion(
            stockQty: Value(newStock),
            syncStatus: Value(syncStatus),
            updatedAt: Value(nowIso),
          ),
        );

        await _insertAuditLog(
          storeId: storeId,
          productId: product.productId,
          actorUserId: actorUserId,
          actorRole: actorRole,
          actionType: StockActionType.restock,
          stockDelta: entry.qtyToAdd,
          oldValue: oldStock,
          newValue: newStock,
          note:
              'Stok masuk massal dari Daftar Kulakan (+${entry.qtyToAdd} ${product.baseUnit})',
          nowIso: nowIso,
          syncStatus: syncStatus,
          enqueueDelta: isPro,
        );
        updatedCount++;
      }

      return updatedCount;
    });
  }

  /// Menyimpan daftar barang baru hasil impor massal Excel/CSV dalam **1 transaksi ACID**.
  ///
  /// - Memverifikasi ulang duplikasi barcode & nama aktif di dalam transaksi
  ///   (selalu lewati duplikat tanpa menimpa data lama).
  /// - Mencatat audit log `RESTOCK` (`BR-02`) atas nama Master maupun Kasir
  ///   untuk setiap barang dengan `stockQty > 0`.
  /// - Mengantrekan `sync_queue` bila toko berada pada Plan Pro.
  Future<BulkImportCommitResult> importProductsBatch({
    required String storeId,
    required String actorUserId,
    required String actorRole,
    required List<BulkImportProductDraft> drafts,
  }) async {
    if (drafts.isEmpty) {
      throw const InventoryValidationException(
        'Tidak ada baris barang valid untuk diimpor.',
      );
    }

    return _db.transaction(() async {
      final store = await (_db.select(
        _db.stores,
      )..where((t) => t.storeId.equals(storeId))).getSingle();
      final isPro = store.planType == PlanType.pro;
      final syncStatus = isPro ? SyncStatus.pending : SyncStatus.synced;
      final nowIso = _nowUtc().toIso8601String();

      final activeProducts = await _db.productDao.getActiveProducts(storeId);
      final existingNames = <String>{
        for (final p in activeProducts)
          p.name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase(),
      };
      final existingBarcodes = <String>{
        for (final p in activeProducts)
          if (p.barcode != null && p.barcode!.trim().isNotEmpty)
            p.barcode!.trim(),
      };

      var importedCount = 0;
      var skippedDuplicateCount = 0;

      for (final draft in drafts) {
        final cleanName = draft.name.trim().replaceAll(RegExp(r'\s+'), ' ');
        final normalizedName = cleanName.toLowerCase();
        final rawBarcode = draft.barcode?.trim();
        final cleanBarcode = (rawBarcode == null || rawBarcode.isEmpty)
            ? null
            : rawBarcode;
        final cleanBaseUnit = draft.baseUnit.trim().isEmpty
            ? 'Pcs'
            : draft.baseUnit.trim();
        final cleanCategory = draft.category.trim().isEmpty
            ? 'Umum'
            : draft.category.trim();
        final rawExpired = draft.expiredDate?.trim();
        final cleanExpired = (rawExpired == null || rawExpired.isEmpty)
            ? null
            : rawExpired;

        if (cleanName.length < 2 ||
            draft.costPrice < 0 ||
            draft.sellPrice < 0 ||
            draft.stockQty < 0 ||
            draft.minStock < 0) {
          throw InventoryValidationException(
            'Baris #${draft.rowNumber} ("$cleanName") tidak valid.',
          );
        }

        if (existingNames.contains(normalizedName) ||
            (cleanBarcode != null && existingBarcodes.contains(cleanBarcode))) {
          skippedDuplicateCount++;
          continue;
        }

        final productId = generateUuidV4();
        await _db
            .into(_db.products)
            .insert(
              ProductsCompanion.insert(
                productId: Value(productId),
                storeId: storeId,
                barcode: Value(cleanBarcode),
                name: cleanName,
                category: Value(cleanCategory),
                baseUnit: Value(cleanBaseUnit),
                costPrice: draft.costPrice,
                sellPrice: draft.sellPrice,
                stockQty: Value(draft.stockQty),
                minStock: Value(draft.minStock),
                expiredDate: Value(cleanExpired),
                syncStatus: Value(syncStatus),
                updatedAt: Value(nowIso),
              ),
            );

        await _replaceUnits(
          productId: productId,
          baseUnitName: cleanBaseUnit,
          baseSellPrice: draft.sellPrice,
          extraUnits: const [],
          nowIso: nowIso,
        );

        if (draft.stockQty > 0) {
          await _insertAuditLog(
            storeId: storeId,
            productId: productId,
            actorUserId: actorUserId,
            actorRole: actorRole,
            actionType: StockActionType.restock,
            stockDelta: draft.stockQty,
            oldValue: 0,
            newValue: draft.stockQty,
            note: 'Impor massal barang "$cleanName"',
            nowIso: nowIso,
            syncStatus: syncStatus,
            enqueueDelta: isPro,
          );
        }

        if (isPro) {
          await _enqueueProductUpsert(productId, storeId, nowIso);
        }

        existingNames.add(normalizedName);
        if (cleanBarcode != null) {
          existingBarcodes.add(cleanBarcode);
        }
        importedCount++;
      }

      return BulkImportCommitResult(
        importedCount: importedCount,
        skippedDuplicateCount: skippedDuplicateCount,
      );
    });
  }

  /// Soft-delete produk (`is_archived = true`, `archived_at = UTC`).
  /// Otomatis terhapus dari `products_fts` via trigger, namun tetap utuh di
  /// riwayat transaksi lama (`TC-08`).
  Future<void> archiveProduct({
    required String storeId,
    required String productId,
  }) async {
    await _db.transaction(() async {
      final store = await (_db.select(
        _db.stores,
      )..where((t) => t.storeId.equals(storeId))).getSingle();
      final isPro = store.planType == PlanType.pro;
      final nowIso = _nowUtc().toIso8601String();

      await (_db.update(_db.products)..where(
            (t) => t.productId.equals(productId) & t.storeId.equals(storeId),
          ))
          .write(
            ProductsCompanion(
              isArchived: const Value(true),
              archivedAt: Value(nowIso),
              syncStatus: Value(isPro ? SyncStatus.pending : SyncStatus.synced),
              updatedAt: Value(nowIso),
            ),
          );

      if (isPro) {
        await _enqueueProductUpsert(productId, storeId, nowIso);
      }
    });
  }

  /// Membaca log audit stok & harga terbaru (terurut dari terbaru).
  Future<List<StockPriceLog>> getAuditLogsForStore(
    String storeId, {
    String? productId,
    int limit = 100,
  }) {
    final query = _db.select(_db.stockPriceLogs)
      ..where((t) {
        final base = t.storeId.equals(storeId);
        if (productId != null) {
          return base & t.productId.equals(productId);
        }
        return base;
      })
      ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
      ..limit(limit);
    return query.get();
  }

  Future<void> _replaceUnits({
    required String productId,
    required String baseUnitName,
    required int baseSellPrice,
    required List<ProductUnitDraft> extraUnits,
    required String nowIso,
  }) async {
    await (_db.delete(
      _db.productUnits,
    )..where((t) => t.productId.equals(productId))).go();

    await _db
        .into(_db.productUnits)
        .insert(
          ProductUnitsCompanion.insert(
            unitId: Value(generateUuidV4()),
            productId: productId,
            unitName: baseUnitName,
            conversionQty: 1,
            unitPrice: baseSellPrice,
            isBase: const Value(true),
            updatedAt: Value(nowIso),
          ),
        );

    for (final unit in extraUnits) {
      await _db
          .into(_db.productUnits)
          .insert(
            ProductUnitsCompanion.insert(
              unitId: Value(unit.unitId ?? generateUuidV4()),
              productId: productId,
              unitName: unit.unitName.trim(),
              conversionQty: unit.conversionQty,
              unitPrice: unit.unitPrice,
              isBase: const Value(false),
              updatedAt: Value(nowIso),
            ),
          );
    }
  }

  Future<void> _insertAuditLog({
    required String storeId,
    required String productId,
    required String actorUserId,
    required String actorRole,
    required String actionType,
    required int stockDelta,
    required int oldValue,
    required int newValue,
    required String note,
    required String nowIso,
    required String syncStatus,
    required bool enqueueDelta,
  }) async {
    final logId = generateUuidV4();
    await _db
        .into(_db.stockPriceLogs)
        .insert(
          StockPriceLogsCompanion.insert(
            logId: Value(logId),
            storeId: storeId,
            productId: productId,
            actorUserId: actorUserId,
            actorRole: actorRole,
            actionType: actionType,
            stockDelta: Value(stockDelta),
            oldValue: Value(oldValue),
            newValue: Value(newValue),
            note: Value(note),
            createdAt: Value(nowIso),
            syncStatus: Value(syncStatus),
          ),
        );

    if (enqueueDelta) {
      await _db
          .into(_db.syncQueue)
          .insert(
            SyncQueueCompanion.insert(
              entityType: 'stock_price_logs',
              entityId: logId,
              operation: SyncOperation.delta,
              payloadJson: jsonEncode({
                'log_id': logId,
                'store_id': storeId,
                'product_id': productId,
                'actor_user_id': actorUserId,
                'actor_role': actorRole,
                'action_type': actionType,
                'stock_delta': stockDelta,
                'old_value': oldValue,
                'new_value': newValue,
                'note': note,
                'created_at': nowIso,
              }),
              createdAt: Value(nowIso),
            ),
          );
    }
  }

  Future<void> _enqueueProductUpsert(
    String productId,
    String storeId,
    String nowIso,
  ) async {
    final product = await (_db.select(
      _db.products,
    )..where((t) => t.productId.equals(productId))).getSingle();
    await _db
        .into(_db.syncQueue)
        .insert(
          SyncQueueCompanion.insert(
            entityType: 'products',
            entityId: productId,
            operation: SyncOperation.upsert,
            payloadJson: jsonEncode({
              'product_id': product.productId,
              'store_id': storeId,
              'barcode': product.barcode,
              'name': product.name,
              'category': product.category,
              'base_unit': product.baseUnit,
              'cost_price': product.costPrice,
              'sell_price': product.sellPrice,
              'stock_qty': product.stockQty,
              'min_stock': product.minStock,
              'expired_date': product.expiredDate,
              'is_archived': product.isArchived,
              'archived_at': product.archivedAt,
              'updated_at': product.updatedAt,
            }),
            createdAt: Value(nowIso),
          ),
        );
  }
}
