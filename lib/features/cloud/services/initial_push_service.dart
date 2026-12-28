import 'package:drift/drift.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/chunked_query.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/daos/auth_dao.dart';
import '../../auth/domain/rbac_guard.dart';
import 'cloud_sync_gateway.dart';

/// Progres migrasi Initial Push dari Plan Free (SQLite lokal) ke Plan Pro Cloud.
class InitialPushProgress {
  const InitialPushProgress({
    required this.stageLabel,
    required this.pushedRows,
    required this.totalRows,
    required this.currentBatch,
    required this.totalBatches,
    this.isCompleted = false,
  });

  final String stageLabel;
  final int pushedRows;
  final int totalRows;
  final int currentBatch;
  final int totalBatches;
  final bool isCompleted;

  double get fraction {
    if (totalRows <= 0) return isCompleted ? 1.0 : 0.0;
    return (pushedRows / totalRows).clamp(0.0, 1.0);
  }
}

/// Layanan Initial Push migrasi data lokal Plan Free ke Supabase Cloud dalam
/// potongan **batch 100 baris** beserta laporan progres untuk progress bar UI.
class InitialPushService {
  InitialPushService(
    this._db,
    this._gateway, {
    this.batchSize = defaultBatchSize,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static const int defaultBatchSize = 100;

  final AppDatabase _db;
  final CloudSyncGateway _gateway;
  final int batchSize;
  final DateTime Function() _clock;

  /// Meng-upgrade toko lokal ke Plan Pro dan mendorong seluruh 9 tabel Cloud
  /// dalam batch maksimal [batchSize] (default 100 baris per batch).
  Future<Store> upgradeAndPushStoreToCloud({
    required String storeId,
    required String actorRole,
    required String cloudEmail,
    String? ownerAuthId,
    void Function(InitialPushProgress progress)? onProgress,
  }) async {
    RbacGuard.assertMasterAccess(
      actorRole,
      action: 'melakukan migrasi Initial Push ke Plan Pro Cloud',
    );

    final cleanEmail = cloudEmail.trim();
    if (!cleanEmail.contains('@')) {
      throw const CloudSyncException('Alamat email akun Cloud tidak valid.');
    }

    final store = await (_db.select(
      _db.stores,
    )..where((t) => t.storeId.equals(storeId))).getSingleOrNull();
    if (store == null) {
      throw const CloudSyncException('Data toko lokal tidak ditemukan.');
    }

    final nowIso = _clock().toUtc().toIso8601String();

    final users = await (_db.select(
      _db.users,
    )..where((t) => t.storeId.equals(storeId))).get();
    final products = await (_db.select(
      _db.products,
    )..where((t) => t.storeId.equals(storeId))).get();
    final productIds = products.map((p) => p.productId).toList();
    final units = await fetchInChunks<String, ProductUnit>(
      productIds,
      (chunk) => (_db.select(
        _db.productUnits,
      )..where((t) => t.productId.isIn(chunk))).get(),
    );

    final trxs = await (_db.select(
      _db.transactions,
    )..where((t) => t.storeId.equals(storeId))).get();
    final trxIds = trxs.map((t) => t.trxId).toList();
    final trxItems = await fetchInChunks<String, TransactionItem>(
      trxIds,
      (chunk) => (_db.select(
        _db.transactionItems,
      )..where((t) => t.trxId.isIn(chunk))).get(),
    );

    final kasbons = await (_db.select(
      _db.kasbonRecords,
    )..where((t) => t.storeId.equals(storeId))).get();
    final payments = await (_db.select(
      _db.kasbonPayments,
    )..where((t) => t.storeId.equals(storeId))).get();
    final logs = await (_db.select(
      _db.stockPriceLogs,
    )..where((t) => t.storeId.equals(storeId))).get();

    final stages =
        <
          ({
            String label,
            String table,
            String onConflict,
            List<Map<String, dynamic>> rows,
          })
        >[
          (
            label: 'Profil Toko',
            table: 'stores',
            onConflict: 'store_id',
            rows: [
              {
                'store_id': store.storeId,
                if (ownerAuthId != null && ownerAuthId.isNotEmpty)
                  'owner_auth_id': ownerAuthId,
                'store_name': store.storeName,
                'address': store.address,
                'phone': store.phone,
                'logo_path': store.logoPath,
                'qris_image_path': store.qrisImagePath,
                'plan_type': PlanType.pro,
                'cloud_account_email': cleanEmail,
                'receipt_header': store.receiptHeader,
                'receipt_footer': store.receiptFooter,
                'paper_size': store.paperSize,
                'min_stock_default': store.minStockDefault,
                'device_code': store.deviceCode,
                'updated_at': nowIso,
              },
            ],
          ),
          (
            label: 'Akun Master & Kasir',
            table: 'users',
            onConflict: 'user_id',
            rows: users
                .map(
                  (u) => {
                    'user_id': u.userId,
                    'store_id': u.storeId,
                    'full_name': u.fullName,
                    'role': u.role,
                    'pin_hash': u.pinHash,
                    'pin_salt': u.pinSalt,
                    'is_active': u.isActive,
                    'failed_attempts': u.failedAttempts,
                    'locked_until': u.lockedUntil,
                    'device_id': u.deviceId,
                    'last_login_at': u.lastLoginAt,
                    'updated_at': u.updatedAt,
                  },
                )
                .toList(),
          ),
          (
            label: 'Katalog Barang',
            table: 'products',
            onConflict: 'product_id',
            rows: products
                .map(
                  (p) => {
                    'product_id': p.productId,
                    'store_id': p.storeId,
                    'barcode': p.barcode,
                    'name': p.name,
                    'category': p.category,
                    'base_unit': p.baseUnit,
                    'cost_price': p.costPrice,
                    'sell_price': p.sellPrice,
                    'stock_qty': p.stockQty,
                    'min_stock': p.minStock,
                    'expired_date': p.expiredDate,
                    'is_archived': p.isArchived,
                    'archived_at': p.archivedAt,
                    'sync_status': SyncStatus.synced,
                    'updated_at': p.updatedAt,
                  },
                )
                .toList(),
          ),
          (
            label: 'Multi-Satuan Produk',
            table: 'product_units',
            onConflict: 'unit_id',
            rows: units
                .map(
                  (u) => {
                    'unit_id': u.unitId,
                    'product_id': u.productId,
                    'unit_name': u.unitName,
                    'conversion_qty': u.conversionQty,
                    'unit_price': u.unitPrice,
                    'is_base': u.isBase,
                    'updated_at': u.updatedAt,
                  },
                )
                .toList(),
          ),
          (
            label: 'Riwayat Transaksi',
            table: 'transactions',
            onConflict: 'trx_id',
            rows: trxs
                .map(
                  (t) => {
                    'trx_id': t.trxId,
                    'store_id': t.storeId,
                    'invoice_no': t.invoiceNo,
                    'cashier_id': t.cashierId,
                    'trx_date': t.trxDate,
                    'subtotal': t.subtotal,
                    'discount_amount': t.discountAmount,
                    'total_amount': t.totalAmount,
                    'paid_amount': t.paidAmount,
                    'change_amount': t.changeAmount,
                    'payment_method': t.paymentMethod,
                    'status': t.status,
                    'void_reason': t.voidReason,
                    'void_by_user_id': t.voidByUserId,
                    'void_at': t.voidAt,
                    'sync_status': SyncStatus.synced,
                    'updated_at': t.updatedAt,
                  },
                )
                .toList(),
          ),
          (
            label: 'Rincian Item Nota',
            table: 'transaction_items',
            onConflict: 'item_id',
            rows: trxItems
                .map(
                  (i) => {
                    'item_id': i.itemId,
                    'trx_id': i.trxId,
                    'product_id': i.productId,
                    'product_name_snapshot': i.productNameSnapshot,
                    'unit_name_snapshot': i.unitNameSnapshot,
                    'conversion_qty_snapshot': i.conversionQtySnapshot,
                    'qty': i.qty,
                    'sell_price_snapshot': i.sellPriceSnapshot,
                    'cost_price_snapshot': i.costPriceSnapshot,
                    'item_discount': i.itemDiscount,
                    'line_subtotal': i.lineSubtotal,
                  },
                )
                .toList(),
          ),
          (
            label: 'Buku Kasbon',
            table: 'kasbon_records',
            onConflict: 'kasbon_id',
            rows: kasbons
                .map(
                  (k) => {
                    'kasbon_id': k.kasbonId,
                    'store_id': k.storeId,
                    'trx_id': k.trxId,
                    'customer_name': k.customerName,
                    'customer_phone': k.customerPhone,
                    'customer_address': k.customerAddress,
                    'total_debt': k.totalDebt,
                    'paid_debt': k.paidDebt,
                    'status': k.status,
                    'sync_status': SyncStatus.synced,
                    'updated_at': k.updatedAt,
                  },
                )
                .toList(),
          ),
          (
            label: 'Riwayat Cicilan Kasbon',
            table: 'kasbon_payments',
            onConflict: 'payment_id',
            rows: payments
                .map(
                  (p) => {
                    'payment_id': p.paymentId,
                    'kasbon_id': p.kasbonId,
                    'store_id': p.storeId,
                    'amount': p.amount,
                    'payment_method': p.paymentMethod,
                    'received_by_user_id': p.receivedByUserId,
                    'paid_at': p.paidAt,
                    'note': p.note,
                    'sync_status': SyncStatus.synced,
                  },
                )
                .toList(),
          ),
          (
            label: 'Log Audit Stok & Harga',
            table: 'stock_price_logs',
            onConflict: 'log_id',
            rows: logs
                .map(
                  (l) => {
                    'log_id': l.logId,
                    'store_id': l.storeId,
                    'product_id': l.productId,
                    'actor_user_id': l.actorUserId,
                    'actor_role': l.actorRole,
                    'action_type': l.actionType,
                    'stock_delta': l.stockDelta,
                    'old_value': l.oldValue,
                    'new_value': l.newValue,
                    'note': l.note,
                    'created_at': l.createdAt,
                    'sync_status': SyncStatus.synced,
                  },
                )
                .toList(),
          ),
        ];

    final totalRows = stages.fold<int>(0, (sum, s) => sum + s.rows.length);
    final totalBatches = stages.fold<int>(
      0,
      (sum, s) =>
          sum + (s.rows.isEmpty ? 0 : ((s.rows.length - 1) ~/ batchSize) + 1),
    );

    var pushedRows = 0;
    var currentBatch = 0;

    onProgress?.call(
      InitialPushProgress(
        stageLabel: 'Menyiapkan data toko...',
        pushedRows: 0,
        totalRows: totalRows,
        currentBatch: 0,
        totalBatches: totalBatches,
      ),
    );

    for (final stage in stages) {
      if (stage.rows.isEmpty) continue;
      for (var offset = 0; offset < stage.rows.length; offset += batchSize) {
        final end = (offset + batchSize < stage.rows.length)
            ? offset + batchSize
            : stage.rows.length;
        final chunk = stage.rows.sublist(offset, end);

        await _gateway.upsertRows(
          table: stage.table,
          rows: chunk,
          onConflict: stage.onConflict,
        );

        currentBatch++;
        pushedRows += chunk.length;

        onProgress?.call(
          InitialPushProgress(
            stageLabel: 'Mengunggah ${stage.label}...',
            pushedRows: pushedRows,
            totalRows: totalRows,
            currentBatch: currentBatch,
            totalBatches: totalBatches,
          ),
        );
      }
    }

    // Setelah seluruh batch berhasil ke Cloud -> aktifkan Plan Pro & tandai SYNCED secara lokal
    await _db.transaction(() async {
      await (_db.update(
        _db.stores,
      )..where((t) => t.storeId.equals(storeId))).write(
        StoresCompanion(
          planType: const Value(PlanType.pro),
          cloudAccountEmail: Value(cleanEmail),
          updatedAt: Value(nowIso),
        ),
      );
      await (_db.update(_db.products)..where((t) => t.storeId.equals(storeId)))
          .write(const ProductsCompanion(syncStatus: Value(SyncStatus.synced)));
      await (_db.update(
        _db.transactions,
      )..where((t) => t.storeId.equals(storeId))).write(
        const TransactionsCompanion(syncStatus: Value(SyncStatus.synced)),
      );
      await (_db.update(
        _db.kasbonRecords,
      )..where((t) => t.storeId.equals(storeId))).write(
        const KasbonRecordsCompanion(syncStatus: Value(SyncStatus.synced)),
      );
      await (_db.update(
        _db.kasbonPayments,
      )..where((t) => t.storeId.equals(storeId))).write(
        const KasbonPaymentsCompanion(syncStatus: Value(SyncStatus.synced)),
      );
      await (_db.update(
        _db.stockPriceLogs,
      )..where((t) => t.storeId.equals(storeId))).write(
        const StockPriceLogsCompanion(syncStatus: Value(SyncStatus.synced)),
      );
      await _db.delete(_db.syncQueue).go();
    });

    await _db.authDao.setSetting(LocalSettingKeys.lastSyncAt, nowIso);

    onProgress?.call(
      InitialPushProgress(
        stageLabel: 'Migrasi ke Plan Pro selesai!',
        pushedRows: totalRows,
        totalRows: totalRows,
        currentBatch: totalBatches,
        totalBatches: totalBatches,
        isCompleted: true,
      ),
    );

    return (_db.select(
      _db.stores,
    )..where((t) => t.storeId.equals(storeId))).getSingle();
  }
}
