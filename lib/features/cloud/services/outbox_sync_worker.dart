import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/constants/app_constants.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/daos/auth_dao.dart';
import 'cloud_sync_gateway.dart';

/// Hasil satu siklus eksekusi [OutboxSyncWorker].
class SyncRunResult {
  const SyncRunResult({
    required this.processedCount,
    required this.failedCount,
    required this.remainingPendingCount,
    this.skippedByBackoffCount = 0,
    this.nextRetryDelay,
    this.lastError,
  });

  final int processedCount;
  final int failedCount;
  final int remainingPendingCount;
  final int skippedByBackoffCount;
  final Duration? nextRetryDelay;
  final String? lastError;

  bool get isFullySynced => remainingPendingCount == 0 && failedCount == 0;
}

/// Outbox Sync Worker Plan Pro:
/// - Membaca tabel lokal `sync_queue` secara **FIFO** (`created_at ASC` + urutan
///   dependensi FK bila timestamp sama).
/// - Menerapkan **exponential backoff**: `5 detik`, `15 detik`, `60 detik`, `5 menit`.
/// - Memanggil RPC atomik & idempoten `apply_stock_delta` di Supabase untuk semua
///   mutasi stok (`operation == 'DELTA'`) agar 2+ perangkat offline tidak saling
///   menimpa stok.
class OutboxSyncWorker {
  OutboxSyncWorker(
    this._db,
    this._gateway, {
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final CloudSyncGateway _gateway;
  final DateTime Function() _clock;

  /// Jadwal exponential backoff standar NATA POS: 5s -> 15s -> 60s -> 5m.
  static const List<Duration> backoffSchedule = [
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 60),
    Duration(minutes: 5),
  ];

  /// Menghitung jeda backoff untuk percobaan gagal ke-[retryCount] (1-based).
  static Duration computeBackoff(int retryCount) {
    if (retryCount <= 1) return backoffSchedule[0];
    final idx = (retryCount - 1).clamp(0, backoffSchedule.length - 1);
    return backoffSchedule[idx];
  }

  final Map<String, DateTime> _nextRetryAtByQueueId = {};

  DateTime? nextRetryAtFor(String queueId) => _nextRetryAtByQueueId[queueId];

  void clearBackoffTimers() => _nextRetryAtByQueueId.clear();

  /// Urutan prioritas FK untuk entri yang dibuat pada timestamp ISO yang identik.
  static int _entityDependencyOrder(String entityType) {
    return switch (entityType) {
      'stores' => 0,
      'users' => 1,
      'products' => 2,
      'product_units' => 3,
      'transactions' => 4,
      'transaction_items' => 5,
      'kasbon_records' => 6,
      'kasbon_payments' => 7,
      'stock_price_logs' => 8,
      _ => 9,
    };
  }

  /// Menghitung jumlah antrean `sync_queue` aktif saat ini.
  Future<({int pendingCount, int failedCount})> getQueueCounts() async {
    final rows = await _db.select(_db.syncQueue).get();
    final failed = rows.where((r) => r.status == SyncQueueStatus.failed).length;
    return (pendingCount: rows.length, failedCount: failed);
  }

  /// Memproses seluruh antrean `sync_queue` secara FIFO.
  ///
  /// Bila [ignoreBackoff] bernilai `false`, entri yang masih berada dalam jeda
  /// exponential backoff dilewati (dan FIFO dihentikan sementara agar urutan
  /// dependensi tidak melompat).
  Future<SyncRunResult> processPendingQueue({
    bool ignoreBackoff = false,
  }) async {
    final entries = await (_db.select(_db.syncQueue)
          ..orderBy([
            (t) => OrderingTerm.asc(t.createdAt),
            (t) => OrderingTerm.asc(t.queueId),
          ]))
        .get();

    if (entries.isEmpty) {
      return const SyncRunResult(
        processedCount: 0,
        failedCount: 0,
        remainingPendingCount: 0,
      );
    }

    // Urutkan FIFO: createdAt ASC, lalu prioritas dependensi FK bila timestamp sama
    entries.sort((a, b) {
      final tsCmp = a.createdAt.compareTo(b.createdAt);
      if (tsCmp != 0) return tsCmp;
      final depCmp = _entityDependencyOrder(a.entityType)
          .compareTo(_entityDependencyOrder(b.entityType));
      if (depCmp != 0) return depCmp;
      return a.queueId.compareTo(b.queueId);
    });

    var processedCount = 0;
    var failedCount = 0;
    var skippedByBackoff = 0;
    Duration? nextDelay;
    String? lastError;

    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      final now = _clock().toUtc();

      if (!ignoreBackoff) {
        final eligibleAt = _nextRetryAtByQueueId[entry.queueId];
        if (eligibleAt != null && now.isBefore(eligibleAt)) {
          skippedByBackoff++;
          nextDelay = eligibleAt.difference(now);
          lastError = entry.lastError;
          // Pertahankan urutan FIFO ketat: hentikan pass sampai entri depan siap
          break;
        }
      }

      // Tandai sedang SYNCING
      await (_db.update(_db.syncQueue)
            ..where((t) => t.queueId.equals(entry.queueId)))
          .write(
        const SyncQueueCompanion(status: Value(SyncQueueStatus.syncing)),
      );

      try {
        final remainingEntries = entries.sublist(i + 1);
        await _dispatchEntry(entry, remainingEntries: remainingEntries);

        // Sukses -> hapus dari outbox & tandai entitas lokal SYNCED
        await (_db.delete(_db.syncQueue)
              ..where((t) => t.queueId.equals(entry.queueId)))
            .go();
        await _markLocalEntitySynced(entry.entityType, entry.entityId);
        _nextRetryAtByQueueId.remove(entry.queueId);
        processedCount++;
      } catch (e) {
        final nextRetry = entry.retryCount + 1;
        final delay = computeBackoff(nextRetry);
        final errText = e.toString();

        await (_db.update(_db.syncQueue)
              ..where((t) => t.queueId.equals(entry.queueId)))
            .write(
          SyncQueueCompanion(
            retryCount: Value(nextRetry),
            lastError: Value(errText),
            status: const Value(SyncQueueStatus.failed),
          ),
        );

        _nextRetryAtByQueueId[entry.queueId] = now.add(delay);
        failedCount++;
        nextDelay = delay;
        lastError = errText;
        // Stop pass FIFO agar dependensi berikutnya tidak gagal beruntun
        break;
      }
    }

    if (processedCount > 0) {
      await _db.authDao.setSetting(
        LocalSettingKeys.lastSyncAt,
        _clock().toUtc().toIso8601String(),
      );
    }

    final remainingCount = (await _db.select(_db.syncQueue).get()).length;
    return SyncRunResult(
      processedCount: processedCount,
      failedCount: failedCount,
      remainingPendingCount: remainingCount,
      skippedByBackoffCount: skippedByBackoff,
      nextRetryDelay: nextDelay,
      lastError: lastError,
    );
  }

  /// Menarik stok terkini dari Cloud untuk produk tertentu (rekonsiliasi multi-perangkat).
  Future<int?> reconcileProductStockFromCloud({
    required String storeId,
    required String productId,
  }) async {
    final cloudQty = await _gateway.fetchProductStock(
      storeId: storeId,
      productId: productId,
    );
    if (cloudQty == null) return null;

    await (_db.update(_db.products)
          ..where(
            (t) => t.productId.equals(productId) & t.storeId.equals(storeId),
          ))
        .write(
      ProductsCompanion(
        stockQty: Value(cloudQty),
        syncStatus: const Value(SyncStatus.synced),
      ),
    );
    return cloudQty;
  }

  Future<void> _dispatchEntry(
    SyncQueueEntry entry, {
    required List<SyncQueueEntry> remainingEntries,
  }) async {
    final payload = jsonDecode(entry.payloadJson) as Map<String, dynamic>;

    if (entry.operation == SyncOperation.delta &&
        entry.entityType == 'stock_price_logs') {
      final productId = payload['product_id'] as String;
      final storeId = payload['store_id'] as String;

      final cloudStock = await _gateway.applyStockDelta(
        logId: payload['log_id'] as String? ?? entry.entityId,
        storeId: storeId,
        productId: productId,
        actorUserId: payload['actor_user_id'] as String,
        actorRole: payload['actor_role'] as String,
        actionType: payload['action_type'] as String,
        stockDelta: (payload['stock_delta'] as num?)?.toInt() ?? 0,
        oldValue: (payload['old_value'] as num?)?.toInt() ?? 0,
        newValue: (payload['new_value'] as num?)?.toInt() ?? 0,
        note: payload['note'] as String? ?? '',
        createdAt: payload['created_at'] as String? ?? entry.createdAt,
      );

      // Rekonsiliasi stok lokal ke stok Cloud hanya jika tidak ada lagi delta
      // pending lain untuk product_id yang sama di outbox lokal.
      final hasMoreDeltaForProduct = remainingEntries.any((other) {
        if (other.operation != SyncOperation.delta ||
            other.entityType != 'stock_price_logs') {
          return false;
        }
        try {
          final p = jsonDecode(other.payloadJson) as Map<String, dynamic>;
          return p['product_id'] == productId;
        } catch (_) {
          return false;
        }
      });

      if (cloudStock != null && !hasMoreDeltaForProduct) {
        await (_db.update(_db.products)
              ..where((t) => t.productId.equals(productId)))
            .write(
          ProductsCompanion(
            stockQty: Value(cloudStock),
            syncStatus: const Value(SyncStatus.synced),
          ),
        );
      }
      return;
    }

    // Operasi UPSERT: lengkapi dari tabel lokal agar kolom NOT NULL PostgreSQL selalu utuh
    switch (entry.entityType) {
      case 'transactions':
        await _upsertTransactionAndItems(entry.entityId, payload);
        return;
      case 'products':
        await _upsertProductAndUnits(entry.entityId, payload);
        return;
      case 'kasbon_records':
        await _upsertKasbonRecord(entry.entityId, payload);
        return;
      case 'kasbon_payments':
        await _gateway.upsertRows(
          table: 'kasbon_payments',
          rows: [
            {...payload, 'sync_status': SyncStatus.synced},
          ],
          onConflict: 'payment_id',
        );
        return;
      default:
        await _gateway.upsertRows(
          table: entry.entityType,
          rows: [payload],
        );
    }
  }

  Future<void> _upsertTransactionAndItems(
    String trxId,
    Map<String, dynamic> fallbackPayload,
  ) async {
    final localTrx = await (_db.select(_db.transactions)
          ..where((t) => t.trxId.equals(trxId)))
        .getSingleOrNull();

    if (localTrx != null) {
      await _gateway.upsertRows(
        table: 'transactions',
        rows: [
          {
            'trx_id': localTrx.trxId,
            'store_id': localTrx.storeId,
            'invoice_no': localTrx.invoiceNo,
            'cashier_id': localTrx.cashierId,
            'trx_date': localTrx.trxDate,
            'subtotal': localTrx.subtotal,
            'discount_amount': localTrx.discountAmount,
            'total_amount': localTrx.totalAmount,
            'paid_amount': localTrx.paidAmount,
            'change_amount': localTrx.changeAmount,
            'payment_method': localTrx.paymentMethod,
            'status': localTrx.status,
            'void_reason': localTrx.voidReason,
            'void_by_user_id': localTrx.voidByUserId,
            'void_at': localTrx.voidAt,
            'sync_status': SyncStatus.synced,
            'updated_at': localTrx.updatedAt,
          },
        ],
        onConflict: 'trx_id',
      );

      final localItems = await (_db.select(_db.transactionItems)
            ..where((t) => t.trxId.equals(trxId)))
          .get();
      if (localItems.isNotEmpty) {
        await _gateway.upsertRows(
          table: 'transaction_items',
          rows: localItems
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
          onConflict: 'item_id',
        );
      }
      return;
    }

    final header = Map<String, dynamic>.from(fallbackPayload)..remove('items');
    await _gateway.upsertRows(
      table: 'transactions',
      rows: [header],
      onConflict: 'trx_id',
    );
  }

  Future<void> _upsertProductAndUnits(
    String productId,
    Map<String, dynamic> fallbackPayload,
  ) async {
    final localProduct = await (_db.select(_db.products)
          ..where((t) => t.productId.equals(productId)))
        .getSingleOrNull();

    if (localProduct != null) {
      await _gateway.upsertRows(
        table: 'products',
        rows: [
          {
            'product_id': localProduct.productId,
            'store_id': localProduct.storeId,
            'barcode': localProduct.barcode,
            'name': localProduct.name,
            'category': localProduct.category,
            'base_unit': localProduct.baseUnit,
            'cost_price': localProduct.costPrice,
            'sell_price': localProduct.sellPrice,
            'stock_qty': localProduct.stockQty,
            'min_stock': localProduct.minStock,
            'expired_date': localProduct.expiredDate,
            'is_archived': localProduct.isArchived,
            'archived_at': localProduct.archivedAt,
            'sync_status': SyncStatus.synced,
            'updated_at': localProduct.updatedAt,
          },
        ],
        onConflict: 'product_id',
      );

      final localUnits = await (_db.select(_db.productUnits)
            ..where((t) => t.productId.equals(productId)))
          .get();
      if (localUnits.isNotEmpty) {
        await _gateway.upsertRows(
          table: 'product_units',
          rows: localUnits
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
          onConflict: 'unit_id',
        );
      }
      return;
    }

    await _gateway.upsertRows(
      table: 'products',
      rows: [fallbackPayload],
      onConflict: 'product_id',
    );
  }

  Future<void> _upsertKasbonRecord(
    String kasbonId,
    Map<String, dynamic> fallbackPayload,
  ) async {
    final local = await (_db.select(_db.kasbonRecords)
          ..where((t) => t.kasbonId.equals(kasbonId)))
        .getSingleOrNull();

    if (local != null) {
      await _gateway.upsertRows(
        table: 'kasbon_records',
        rows: [
          {
            'kasbon_id': local.kasbonId,
            'store_id': local.storeId,
            'trx_id': local.trxId,
            'customer_name': local.customerName,
            'customer_phone': local.customerPhone,
            'customer_address': local.customerAddress,
            'total_debt': local.totalDebt,
            'paid_debt': local.paidDebt,
            'status': local.status,
            'sync_status': SyncStatus.synced,
            'updated_at': local.updatedAt,
          },
        ],
        onConflict: 'kasbon_id',
      );
      return;
    }

    await _gateway.upsertRows(
      table: 'kasbon_records',
      rows: [fallbackPayload],
      onConflict: 'kasbon_id',
    );
  }

  Future<void> _markLocalEntitySynced(String entityType, String entityId) async {
    switch (entityType) {
      case 'products':
        await (_db.update(_db.products)
              ..where((t) => t.productId.equals(entityId)))
            .write(const ProductsCompanion(syncStatus: Value(SyncStatus.synced)));
        return;
      case 'transactions':
        await (_db.update(_db.transactions)
              ..where((t) => t.trxId.equals(entityId)))
            .write(
          const TransactionsCompanion(syncStatus: Value(SyncStatus.synced)),
        );
        return;
      case 'kasbon_records':
        await (_db.update(_db.kasbonRecords)
              ..where((t) => t.kasbonId.equals(entityId)))
            .write(
          const KasbonRecordsCompanion(syncStatus: Value(SyncStatus.synced)),
        );
        return;
      case 'kasbon_payments':
        await (_db.update(_db.kasbonPayments)
              ..where((t) => t.paymentId.equals(entityId)))
            .write(
          const KasbonPaymentsCompanion(syncStatus: Value(SyncStatus.synced)),
        );
        return;
      case 'stock_price_logs':
        await (_db.update(_db.stockPriceLogs)
              ..where((t) => t.logId.equals(entityId)))
            .write(
          const StockPriceLogsCompanion(syncStatus: Value(SyncStatus.synced)),
        );
        return;
    }
  }
}
