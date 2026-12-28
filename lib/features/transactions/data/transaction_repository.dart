import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/chunked_query.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/unit_converter.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/tables/pos_tables.dart';
import '../../auth/domain/rbac_guard.dart';
import '../../pos/data/checkout_repository.dart';

/// Filter periode / status untuk Sub-tab Riwayat Transaksi.
enum TransactionHistoryFilter {
  today('Hari Ini'),
  sevenDays('7 Hari'),
  month('Bulan'),
  voided('Void'),
  retur('Retur');

  const TransactionHistoryFilter(this.label);
  final String label;
}

/// Satu catatan Retur Barang (dari `stock_price_logs` bertipe `RETUR`) yang
/// ditampilkan pada Riwayat Transaksi.
class StockReturnEntry {
  const StockReturnEntry({
    required this.log,
    required this.productName,
    required this.baseUnit,
    required this.actorName,
  });

  final StockPriceLog log;
  final String productName;
  final String baseUnit;
  final String actorName;

  /// Jumlah barang yang diretur (satuan dasar, selalu positif).
  int get returnedBaseQty => log.stockDelta.abs();
}

/// Pengecualian validasi aksi pada Riwayat Transaksi, Void, & Kasbon.
class TransactionActionException implements Exception {
  const TransactionActionException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Ringkasan satu transaksi untuk daftar Riwayat Transaksi.
class TransactionSummary {
  const TransactionSummary({
    required this.transaction,
    required this.cashierName,
    required this.itemCount,
    this.kasbon,
  });

  final PosTransaction transaction;
  final String cashierName;
  final int itemCount;
  final KasbonRecord? kasbon;
}

/// Detail lengkap satu transaksi untuk modal Detail, Cetak Ulang, & Void Master.
class TransactionDetail {
  const TransactionDetail({
    required this.transaction,
    required this.items,
    required this.store,
    required this.cashierName,
    this.voidByUserName,
    this.kasbon,
  });

  final PosTransaction transaction;
  final List<TransactionItem> items;
  final Store store;
  final String cashierName;
  final String? voidByUserName;
  final KasbonRecord? kasbon;

  CheckoutReceipt toCheckoutReceipt() {
    return CheckoutReceipt(
      transaction: transaction,
      items: items,
      store: store,
      cashierName: cashierName,
      kasbon: kasbon,
    );
  }
}

/// Detail satu pembayaran cicilan kasbon beserta nama penerima.
class KasbonPaymentDetail {
  const KasbonPaymentDetail({
    required this.payment,
    required this.receivedByUserName,
  });

  final KasbonPayment payment;
  final String receivedByUserName;
}

/// Detail lengkap satu catatan piutang Kasbon beserta riwayat cicilannya.
class KasbonWithDetails {
  const KasbonWithDetails({
    required this.record,
    required this.transaction,
    required this.payments,
  });

  final KasbonRecord record;
  final PosTransaction transaction;
  final List<KasbonPaymentDetail> payments;

  int get remainingDebt {
    final rem = record.totalDebt - record.paidDebt;
    return rem > 0 ? rem : 0;
  }
}

/// Ringkasan Laporan Laba/Rugi berbasis Akrual + baris Piutang Belum Tertagih (**TC-06**).
class AccrualProfitSnapshot {
  const AccrualProfitSnapshot({
    required this.grossRevenue,
    required this.totalDiscount,
    required this.totalHpp,
    required this.netProfit,
    required this.uncollectedReceivables,
  });

  final int grossRevenue;
  final int totalDiscount;
  final int totalHpp;
  final int netProfit;
  final int uncollectedReceivables;
}

/// Repository Riwayat Transaksi, Void ACID (khusus Master, anti-double-void),
/// Buku Kasbon, Cicilan Kasbon ACID, dan kalkulasi Laba Akrual.
class TransactionRepository {
  TransactionRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  DateTime _nowUtc() => _clock().toUtc();

  /// Mengambil daftar riwayat transaksi terfilter (`Hari Ini`, `7 Hari`, `Bulan`, `Void`).
  Future<List<TransactionSummary>> getTransactions(
    String storeId, {
    TransactionHistoryFilter filter = TransactionHistoryFilter.today,
  }) async {
    // Filter "Retur" hanya menampilkan catatan retur barang (lihat getStockReturns).
    if (filter == TransactionHistoryFilter.retur) return const [];

    final nowLocal = _clock().toLocal();
    final startOfTodayLocal = DateTime(
      nowLocal.year,
      nowLocal.month,
      nowLocal.day,
    );

    final query = _db.select(_db.transactions)
      ..where((t) {
        final byStore = t.storeId.equals(storeId);
        return switch (filter) {
          TransactionHistoryFilter.retur => byStore,
          TransactionHistoryFilter.voided =>
            byStore & t.status.equals(TransactionStatus.voided),
          TransactionHistoryFilter.today =>
            byStore &
                t.trxDate.isBiggerOrEqualValue(
                  startOfTodayLocal.toUtc().toIso8601String(),
                ),
          TransactionHistoryFilter.sevenDays =>
            byStore &
                t.trxDate.isBiggerOrEqualValue(
                  startOfTodayLocal
                      .subtract(const Duration(days: 6))
                      .toUtc()
                      .toIso8601String(),
                ),
          TransactionHistoryFilter.month =>
            byStore &
                t.trxDate.isBiggerOrEqualValue(
                  DateTime(
                    nowLocal.year,
                    nowLocal.month,
                    1,
                  ).toUtc().toIso8601String(),
                ),
        };
      })
      ..orderBy([(t) => OrderingTerm.desc(t.trxDate)]);

    final rows = await query.get();
    if (rows.isEmpty) return const [];

    final userMap = await _loadUserNamesMap(storeId);
    final trxIds = rows.map((r) => r.trxId).toList();

    final allItems = await fetchInChunks<String, TransactionItem>(
      trxIds,
      (chunk) => (_db.select(
        _db.transactionItems,
      )..where((t) => t.trxId.isIn(chunk))).get(),
    );
    final itemCountByTrx = <String, int>{};
    for (final item in allItems) {
      itemCountByTrx[item.trxId] = (itemCountByTrx[item.trxId] ?? 0) + item.qty;
    }

    final allKasbons = await fetchInChunks<String, KasbonRecord>(
      trxIds,
      (chunk) => (_db.select(
        _db.kasbonRecords,
      )..where((t) => t.trxId.isIn(chunk))).get(),
    );
    final kasbonByTrx = <String, KasbonRecord>{
      for (final k in allKasbons) k.trxId: k,
    };

    return rows
        .map(
          (trx) => TransactionSummary(
            transaction: trx,
            cashierName: userMap[trx.cashierId] ?? 'Kasir',
            itemCount: itemCountByTrx[trx.trxId] ?? 0,
            kasbon: kasbonByTrx[trx.trxId],
          ),
        )
        .toList();
  }

  /// Mengambil catatan Retur Barang (`stock_price_logs.action_type = RETUR`)
  /// pada periode filter yang sama dengan Riwayat Transaksi agar retur ikut
  /// tercatat di riwayat. Filter `Void` tidak menampilkan retur; filter `Retur`
  /// menampilkan seluruh retur (maksimal [limit] terbaru).
  Future<List<StockReturnEntry>> getStockReturns(
    String storeId, {
    TransactionHistoryFilter filter = TransactionHistoryFilter.today,
    int limit = 300,
  }) async {
    if (filter == TransactionHistoryFilter.voided) return const [];

    final nowLocal = _clock().toLocal();
    final startOfTodayLocal = DateTime(
      nowLocal.year,
      nowLocal.month,
      nowLocal.day,
    );
    final String? fromIso = switch (filter) {
      TransactionHistoryFilter.today =>
        startOfTodayLocal.toUtc().toIso8601String(),
      TransactionHistoryFilter.sevenDays =>
        startOfTodayLocal
            .subtract(const Duration(days: 6))
            .toUtc()
            .toIso8601String(),
      TransactionHistoryFilter.month => DateTime(
        nowLocal.year,
        nowLocal.month,
        1,
      ).toUtc().toIso8601String(),
      _ => null,
    };

    final logs =
        await (_db.select(_db.stockPriceLogs)
              ..where((t) {
                final base =
                    t.storeId.equals(storeId) &
                    t.actionType.equals(StockActionType.retur);
                return fromIso == null
                    ? base
                    : base & t.createdAt.isBiggerOrEqualValue(fromIso);
              })
              ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
              ..limit(limit))
            .get();
    if (logs.isEmpty) return const [];

    final userMap = await _loadUserNamesMap(storeId);
    final productIds = logs.map((l) => l.productId).toSet().toList();
    final products = await fetchInChunks<String, Product>(
      productIds,
      (chunk) => (_db.select(
        _db.products,
      )..where((t) => t.productId.isIn(chunk))).get(),
    );
    final productById = {for (final p in products) p.productId: p};

    return logs
        .map(
          (l) => StockReturnEntry(
            log: l,
            productName: productById[l.productId]?.name ?? 'Barang',
            baseUnit: productById[l.productId]?.baseUnit ?? '',
            actorName: userMap[l.actorUserId] ?? 'Pengguna',
          ),
        )
        .toList();
  }

  /// Mengambil detail lengkap satu transaksi beserta item snapshot & kasbon terkait.
  Future<TransactionDetail?> getTransactionDetail(String trxId) async {
    final trx = await (_db.select(
      _db.transactions,
    )..where((t) => t.trxId.equals(trxId))).getSingleOrNull();
    if (trx == null) return null;

    final store = await (_db.select(
      _db.stores,
    )..where((t) => t.storeId.equals(trx.storeId))).getSingle();
    final items = await (_db.select(
      _db.transactionItems,
    )..where((t) => t.trxId.equals(trxId))).get();
    final kasbon = await (_db.select(
      _db.kasbonRecords,
    )..where((t) => t.trxId.equals(trxId))).getSingleOrNull();

    final userMap = await _loadUserNamesMap(trx.storeId);

    return TransactionDetail(
      transaction: trx,
      items: items,
      store: store,
      cashierName: userMap[trx.cashierId] ?? 'Kasir',
      voidByUserName: trx.voidByUserId != null
          ? userMap[trx.voidByUserId!]
          : null,
      kasbon: kasbon,
    );
  }

  /// Membatalkan (VOID) transaksi **khusus Role Master** dalam 1 blok ACID (**TC-07**):
  /// - Proteksi RBAC keras (`UnauthorizedRoleException` jika Kasir)
  /// - Alasan wajib minimal 5 karakter
  /// - Cek anti-double-void (hanya status `COMPLETED` yang boleh di-Void)
  /// - Ubah `transactions.status = 'VOID'` (larangan hard-delete)
  /// - Kembalikan stok `qty * conversion_qty_snapshot` ke `products.stock_qty`
  /// - Catat `stock_price_logs` (`VOID_RESTORE`, `stock_delta` positif)
  /// - Ubah `kasbon_records` terkait (jika ada) ke status `VOID`
  /// - Antrekan `sync_queue` jika Plan Pro
  Future<TransactionDetail> voidTransaction({
    required String trxId,
    required String actorUserId,
    required String actorRole,
    required String reason,
  }) async {
    RbacGuard.assertMasterAccess(
      actorRole,
      action: 'membatalkan (Void) transaksi',
    );

    final cleanReason = reason.trim();
    if (cleanReason.length < NataConstants.minVoidReasonLength) {
      throw const TransactionActionException(
        'Alasan pembatalan (Void) wajib diisi minimal 5 karakter.',
      );
    }

    await _db.transaction(() async {
      final trx = await (_db.select(
        _db.transactions,
      )..where((t) => t.trxId.equals(trxId))).getSingleOrNull();
      if (trx == null) {
        throw const TransactionActionException('Transaksi tidak ditemukan.');
      }
      if (trx.status != TransactionStatus.completed) {
        throw const TransactionActionException(
          'Transaksi ini sudah dibatalkan (VOID) sebelumnya.',
        );
      }

      final store = await (_db.select(
        _db.stores,
      )..where((t) => t.storeId.equals(trx.storeId))).getSingle();
      final isPro = store.planType == PlanType.pro;
      final syncStatus = isPro ? SyncStatus.pending : SyncStatus.synced;
      final nowIso = _nowUtc().toIso8601String();

      // 1. Update status transaksi menjadi VOID (tidak pernah hard-delete)
      await (_db.update(
        _db.transactions,
      )..where((t) => t.trxId.equals(trx.trxId))).write(
        TransactionsCompanion(
          status: const Value(TransactionStatus.voided),
          voidReason: Value(cleanReason),
          voidByUserId: Value(actorUserId),
          voidAt: Value(nowIso),
          syncStatus: Value(syncStatus),
          updatedAt: Value(nowIso),
        ),
      );

      // 2. Kembalikan stok semua item & catat stock_price_logs (VOID_RESTORE)
      final items = await (_db.select(
        _db.transactionItems,
      )..where((t) => t.trxId.equals(trx.trxId))).get();

      for (final item in items) {
        final product = await (_db.select(
          _db.products,
        )..where((t) => t.productId.equals(item.productId))).getSingleOrNull();
        if (product == null) continue;

        final restoredBase = UnitConverter.toBaseUnits(
          qty: item.qty,
          conversionQty: item.conversionQtySnapshot,
        );
        final oldStock = product.stockQty;
        final newStock = oldStock + restoredBase;

        await (_db.update(
          _db.products,
        )..where((t) => t.productId.equals(product.productId))).write(
          ProductsCompanion(
            stockQty: Value(newStock),
            syncStatus: Value(syncStatus),
            updatedAt: Value(nowIso),
          ),
        );

        final logId = generateUuidV4();
        await _db
            .into(_db.stockPriceLogs)
            .insert(
              StockPriceLogsCompanion.insert(
                logId: Value(logId),
                storeId: trx.storeId,
                productId: product.productId,
                actorUserId: actorUserId,
                actorRole: actorRole,
                actionType: StockActionType.voidRestore,
                stockDelta: Value(restoredBase),
                oldValue: Value(oldStock),
                newValue: Value(newStock),
                note: Value(
                  'Void ${trx.invoiceNo} (+$restoredBase ${product.baseUnit}): $cleanReason',
                ),
                createdAt: Value(nowIso),
                syncStatus: Value(syncStatus),
              ),
            );

        if (isPro) {
          await _db
              .into(_db.syncQueue)
              .insert(
                SyncQueueCompanion.insert(
                  entityType: 'stock_price_logs',
                  entityId: logId,
                  operation: SyncOperation.delta,
                  payloadJson: jsonEncode({
                    'log_id': logId,
                    'store_id': trx.storeId,
                    'product_id': product.productId,
                    'actor_user_id': actorUserId,
                    'actor_role': actorRole,
                    'action_type': StockActionType.voidRestore,
                    'stock_delta': restoredBase,
                    'old_value': oldStock,
                    'new_value': newStock,
                    'note': cleanReason,
                    'created_at': nowIso,
                  }),
                  createdAt: Value(nowIso),
                ),
              );
        }
      }

      // 3. Jika ada kasbon terkait -> ubah status menjadi VOID
      final kasbon = await (_db.select(
        _db.kasbonRecords,
      )..where((t) => t.trxId.equals(trx.trxId))).getSingleOrNull();
      if (kasbon != null) {
        await (_db.update(
          _db.kasbonRecords,
        )..where((t) => t.kasbonId.equals(kasbon.kasbonId))).write(
          KasbonRecordsCompanion(
            status: const Value(KasbonStatus.voided),
            syncStatus: Value(syncStatus),
            updatedAt: Value(nowIso),
          ),
        );

        if (isPro) {
          await _db
              .into(_db.syncQueue)
              .insert(
                SyncQueueCompanion.insert(
                  entityType: 'kasbon_records',
                  entityId: kasbon.kasbonId,
                  operation: SyncOperation.upsert,
                  payloadJson: jsonEncode({
                    'kasbon_id': kasbon.kasbonId,
                    'store_id': kasbon.storeId,
                    'trx_id': kasbon.trxId,
                    'status': KasbonStatus.voided,
                    'updated_at': nowIso,
                  }),
                  createdAt: Value(nowIso),
                ),
              );
        }
      }

      if (isPro) {
        await _db
            .into(_db.syncQueue)
            .insert(
              SyncQueueCompanion.insert(
                entityType: 'transactions',
                entityId: trx.trxId,
                operation: SyncOperation.upsert,
                payloadJson: jsonEncode({
                  'trx_id': trx.trxId,
                  'store_id': trx.storeId,
                  'status': TransactionStatus.voided,
                  'void_reason': cleanReason,
                  'void_by_user_id': actorUserId,
                  'void_at': nowIso,
                  'updated_at': nowIso,
                }),
                createdAt: Value(nowIso),
              ),
            );
      }
    });

    return (await getTransactionDetail(trxId))!;
  }

  /// Mengambil daftar Buku Kasbon pelanggan (`BELUM_LUNAS` di atas, lalu `LUNAS`).
  Future<List<KasbonWithDetails>> getKasbonRecords(
    String storeId, {
    bool includeVoid = false,
  }) async {
    final query = _db.select(_db.kasbonRecords)
      ..where((t) {
        final base = t.storeId.equals(storeId);
        if (!includeVoid) {
          return base & t.status.isNotValue(KasbonStatus.voided);
        }
        return base;
      })
      ..orderBy([
        (t) => OrderingTerm.asc(t.status),
        (t) => OrderingTerm.desc(t.updatedAt),
      ]);

    final records = await query.get();
    if (records.isEmpty) return const [];

    final userMap = await _loadUserNamesMap(storeId);
    final trxIds = records.map((r) => r.trxId).toList();
    final kasbonIds = records.map((r) => r.kasbonId).toList();

    final trxs = await fetchInChunks<String, PosTransaction>(
      trxIds,
      (chunk) => (_db.select(
        _db.transactions,
      )..where((t) => t.trxId.isIn(chunk))).get(),
    );
    final trxById = {for (final t in trxs) t.trxId: t};

    final allPayments = await fetchInChunks<String, KasbonPayment>(
      kasbonIds,
      (chunk) =>
          (_db.select(_db.kasbonPayments)
                ..where((t) => t.kasbonId.isIn(chunk))
                ..orderBy([(t) => OrderingTerm.desc(t.paidAt)]))
              .get(),
    );
    final paymentsByKasbon = <String, List<KasbonPaymentDetail>>{};
    for (final p in allPayments) {
      paymentsByKasbon
          .putIfAbsent(p.kasbonId, () => [])
          .add(
            KasbonPaymentDetail(
              payment: p,
              receivedByUserName: userMap[p.receivedByUserId] ?? 'Kasir',
            ),
          );
    }

    return records
        .where((r) => trxById.containsKey(r.trxId))
        .map(
          (r) => KasbonWithDetails(
            record: r,
            transaction: trxById[r.trxId]!,
            payments: paymentsByKasbon[r.kasbonId] ?? const [],
          ),
        )
        .toList();
  }

  /// Mencatat pembayaran cicilan Kasbon dalam 1 blok ACID `db.transaction()` (**TC-06**):
  /// - Validasi `amount > 0` dan `amount <= (total_debt - paid_debt)`
  /// - Simpan ke `kasbon_payments`
  /// - Update `kasbon_records.paid_debt` & ubah status otomatis ke `LUNAS` bila pas
  Future<KasbonWithDetails> recordKasbonPayment({
    required String storeId,
    required String kasbonId,
    required int amount,
    required String paymentMethod,
    required String receivedByUserId,
    String? note,
  }) async {
    if (!PaymentMethod.kasbonPaymentValues.contains(paymentMethod)) {
      throw TransactionActionException(
        'Metode bayar cicilan tidak valid: $paymentMethod.',
      );
    }
    if (amount <= 0) {
      throw const TransactionActionException(
        'Nominal cicilan harus lebih besar dari Rp0.',
      );
    }

    await _db.transaction(() async {
      final record =
          await (_db.select(_db.kasbonRecords)..where(
                (t) => t.kasbonId.equals(kasbonId) & t.storeId.equals(storeId),
              ))
              .getSingleOrNull();
      if (record == null) {
        throw const TransactionActionException(
          'Catatan kasbon tidak ditemukan.',
        );
      }
      if (record.status == KasbonStatus.voided) {
        throw const TransactionActionException(
          'Kasbon ini sudah berstatus VOID dan tidak dapat dicicil.',
        );
      }
      if (record.status == KasbonStatus.lunas) {
        throw const TransactionActionException(
          'Kasbon pelanggan ini sudah lunas.',
        );
      }

      final remaining = record.totalDebt - record.paidDebt;
      if (amount > remaining) {
        throw TransactionActionException(
          'Nominal cicilan (${formatRupiah(amount)}) melebihi sisa piutang (${formatRupiah(remaining)}).',
        );
      }

      final store = await (_db.select(
        _db.stores,
      )..where((t) => t.storeId.equals(storeId))).getSingle();
      final isPro = store.planType == PlanType.pro;
      final syncStatus = isPro ? SyncStatus.pending : SyncStatus.synced;
      final nowIso = _nowUtc().toIso8601String();
      final cleanNote = note?.trim();
      final noteVal = (cleanNote == null || cleanNote.isEmpty)
          ? null
          : cleanNote;

      final paymentId = generateUuidV4();
      await _db
          .into(_db.kasbonPayments)
          .insert(
            KasbonPaymentsCompanion.insert(
              paymentId: Value(paymentId),
              kasbonId: kasbonId,
              storeId: storeId,
              amount: amount,
              paymentMethod: paymentMethod,
              receivedByUserId: receivedByUserId,
              paidAt: Value(nowIso),
              note: Value(noteVal),
              syncStatus: Value(syncStatus),
            ),
          );

      final newPaidDebt = record.paidDebt + amount;
      final newStatus = newPaidDebt >= record.totalDebt
          ? KasbonStatus.lunas
          : KasbonStatus.belumLunas;

      await (_db.update(
        _db.kasbonRecords,
      )..where((t) => t.kasbonId.equals(kasbonId))).write(
        KasbonRecordsCompanion(
          paidDebt: Value(newPaidDebt),
          status: Value(newStatus),
          syncStatus: Value(syncStatus),
          updatedAt: Value(nowIso),
        ),
      );

      if (isPro) {
        await _db
            .into(_db.syncQueue)
            .insert(
              SyncQueueCompanion.insert(
                entityType: 'kasbon_payments',
                entityId: paymentId,
                operation: SyncOperation.upsert,
                payloadJson: jsonEncode({
                  'payment_id': paymentId,
                  'kasbon_id': kasbonId,
                  'store_id': storeId,
                  'amount': amount,
                  'payment_method': paymentMethod,
                  'received_by_user_id': receivedByUserId,
                  'paid_at': nowIso,
                  'note': noteVal,
                }),
                createdAt: Value(nowIso),
              ),
            );
        await _db
            .into(_db.syncQueue)
            .insert(
              SyncQueueCompanion.insert(
                entityType: 'kasbon_records',
                entityId: kasbonId,
                operation: SyncOperation.upsert,
                payloadJson: jsonEncode({
                  'kasbon_id': kasbonId,
                  'store_id': storeId,
                  'paid_debt': newPaidDebt,
                  'status': newStatus,
                  'updated_at': nowIso,
                }),
                createdAt: Value(nowIso),
              ),
            );
      }
    });

    final all = await getKasbonRecords(storeId, includeVoid: true);
    return all.firstWhere((k) => k.record.kasbonId == kasbonId);
  }

  /// Menghitung ringkasan Laba/Rugi berbasis Akrual (**TC-06**):
  /// - Hanya transaksi `COMPLETED` (termasuk Kasbon)
  /// - `Laba Bersih = Omzet Kotor - Total Diskon - Total HPP`
  /// - Baris terpisah `Piutang Belum Tertagih = SUM(total_debt - paid_debt)`
  ///   dari `kasbon_records` berstatus `BELUM_LUNAS`.
  Future<AccrualProfitSnapshot> calculateAccrualProfit(String storeId) async {
    final completedTrxs =
        await (_db.select(_db.transactions)..where(
              (t) =>
                  t.storeId.equals(storeId) &
                  t.status.equals(TransactionStatus.completed),
            ))
            .get();

    var grossRevenue = 0;
    var totalDiscount = 0;
    var totalHpp = 0;

    if (completedTrxs.isNotEmpty) {
      final trxIds = completedTrxs.map((t) => t.trxId).toList();
      final orderDiscounts = completedTrxs.fold<int>(
        0,
        (sum, t) => sum + t.discountAmount,
      );

      final items = await fetchInChunks<String, TransactionItem>(
        trxIds,
        (chunk) => (_db.select(
          _db.transactionItems,
        )..where((t) => t.trxId.isIn(chunk))).get(),
      );

      var itemDiscounts = 0;
      for (final item in items) {
        grossRevenue += item.qty * item.sellPriceSnapshot;
        itemDiscounts += item.itemDiscount;
        totalHpp += item.qty * item.costPriceSnapshot;
      }
      totalDiscount = orderDiscounts + itemDiscounts;
    }

    final unpaidKasbons =
        await (_db.select(_db.kasbonRecords)..where(
              (t) =>
                  t.storeId.equals(storeId) &
                  t.status.equals(KasbonStatus.belumLunas),
            ))
            .get();
    final uncollected = unpaidKasbons.fold<int>(
      0,
      (sum, k) => sum + (k.totalDebt - k.paidDebt),
    );

    return AccrualProfitSnapshot(
      grossRevenue: grossRevenue,
      totalDiscount: totalDiscount,
      totalHpp: totalHpp,
      netProfit: grossRevenue - totalDiscount - totalHpp,
      uncollectedReceivables: uncollected,
    );
  }

  Future<Map<String, String>> _loadUserNamesMap(String storeId) async {
    final storeUsers = await (_db.select(
      _db.users,
    )..where((t) => t.storeId.equals(storeId))).get();
    return {for (final u in storeUsers) u.userId: u.fullName};
  }
}
