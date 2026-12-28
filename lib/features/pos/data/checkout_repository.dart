import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/unit_converter.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../../data/local/tables/pos_tables.dart';
import '../domain/cart_models.dart';

/// Pengecualian validasi bisnis saat checkout (stok kurang, diskon invalid, dll).
class CheckoutValidationException implements Exception {
  const CheckoutValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Payload permintaan proses checkout POS.
class CheckoutRequest {
  const CheckoutRequest({
    required this.storeId,
    required this.cashierId,
    required this.cashierRole,
    required this.items,
    required this.paymentMethod,
    this.orderDiscount = 0,
    this.paidAmount = 0,
    this.customerName,
    this.customerPhone,
    this.customerAddress,
  });

  final String storeId;
  final String cashierId;
  final String cashierRole;
  final List<CartItem> items;
  final String paymentMethod;
  final int orderDiscount;
  final int paidAmount;
  final String? customerName;
  final String? customerPhone;
  final String? customerAddress;
}

/// Bukti hasil checkout ACID yang siap dicetak ke printer Bluetooth / Share WA.
class CheckoutReceipt {
  const CheckoutReceipt({
    required this.transaction,
    required this.items,
    required this.store,
    required this.cashierName,
    this.kasbon,
  });

  final PosTransaction transaction;
  final List<TransactionItem> items;
  final Store store;
  final String cashierName;
  final KasbonRecord? kasbon;
}

/// Ringkasan laba historis satu transaksi berdasarkan HPP snapshot (`TC-04`).
class TransactionProfitSummary {
  const TransactionProfitSummary({
    required this.trxId,
    required this.grossRevenue,
    required this.totalDiscount,
    required this.totalHpp,
    required this.netProfit,
  });

  final String trxId;
  final int grossRevenue;
  final int totalDiscount;
  final int totalHpp;
  final int netProfit;
}

/// Repository Checkout ACID (`db.transaction()`) dan Quick Add Produk.
class CheckoutRepository {
  CheckoutRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  DateTime _nowUtc() => _clock().toUtc();

  /// Menjalankan seluruh proses checkout dalam **1 blok ACID `db.transaction()`**:
  /// 1. Validasi stok terbaru, diskon non-negatif, & aturan metode bayar.
  /// 2. Generate `invoice_no` (`NATA-[device_code]-[YYMMDD]-[4digit]`).
  /// 3. Simpan `transactions` (`COMPLETED`) & `transaction_items` (HPP & Price Snapshot).
  /// 4. Potong `products.stock_qty` (`qty * conversion_qty`).
  /// 5. Catat `stock_price_logs` (`SALE`, `actor_user_id`, `actor_role`, `stock_delta`).
  /// 6. Buat `kasbon_records` jika metode `KASBON`.
  /// 7. Tambahkan antrean outbox `sync_queue` jika `stores.plan_type == 'PRO'`.
  Future<CheckoutReceipt> processCheckout(CheckoutRequest request) async {
    if (request.items.isEmpty) {
      throw const CheckoutValidationException(
        'Keranjang belanja masih kosong.',
      );
    }
    if (!PaymentMethod.allValues.contains(request.paymentMethod)) {
      throw CheckoutValidationException(
        'Metode pembayaran tidak valid: ${request.paymentMethod}.',
      );
    }

    var subtotal = 0;
    for (final item in request.items) {
      if (item.qty < 1) {
        throw const CheckoutValidationException('Jumlah item minimal 1.');
      }
      if (item.unit.conversionQty < 1 || item.unit.unitPrice < 0) {
        throw const CheckoutValidationException(
          'Konfigurasi satuan atau harga item tidak valid.',
        );
      }
      final gross = item.qty * item.unit.unitPrice;
      if (item.itemDiscount < 0 || item.itemDiscount > gross) {
        throw CheckoutValidationException(
          'Diskon item ${item.product.name} tidak valid (maksimal ${formatRupiah(gross)}).',
        );
      }
      subtotal += gross - item.itemDiscount;
    }

    if (request.orderDiscount < 0) {
      throw const CheckoutValidationException(
        'Diskon total nota tidak boleh negatif.',
      );
    }
    if (request.orderDiscount > subtotal) {
      throw CheckoutValidationException(
        'Diskon nota (${formatRupiah(request.orderDiscount)}) melebihi subtotal (${formatRupiah(subtotal)}).',
      );
    }

    final totalAmount = subtotal - request.orderDiscount;
    late final int finalPaidAmount;
    late final int changeAmount;

    if (request.paymentMethod == PaymentMethod.tunai) {
      if (request.paidAmount < totalAmount) {
        throw CheckoutValidationException(
          'Uang diterima (${formatRupiah(request.paidAmount)}) kurang dari total bayar (${formatRupiah(totalAmount)}).',
        );
      }
      finalPaidAmount = request.paidAmount;
      changeAmount = finalPaidAmount - totalAmount;
    } else if (request.paymentMethod == PaymentMethod.kasbon) {
      if (totalAmount <= 0) {
        throw const CheckoutValidationException(
          'Metode Kasbon memerlukan total tagihan lebih dari Rp0. Gunakan Tunai untuk transaksi Rp0.',
        );
      }
      final cleanName = request.customerName?.trim() ?? '';
      if (cleanName.length < 2) {
        throw const CheckoutValidationException(
          'Nama pelanggan wajib diisi untuk pembayaran Kasbon (min. 2 karakter).',
        );
      }
      finalPaidAmount = 0;
      changeAmount = 0;
    } else {
      // TRANSFER atau QRIS Statis (konfirmasi manual lunas)
      finalPaidAmount = totalAmount;
      changeAmount = 0;
    }

    return _db.transaction(() async {
      final store = await (_db.select(
        _db.stores,
      )..where((t) => t.storeId.equals(request.storeId))).getSingle();
      final cashier = await (_db.select(
        _db.users,
      )..where((t) => t.userId.equals(request.cashierId))).getSingle();

      // 1. Verifikasi stok aktual di DB (akumulasi per product_id lintas satuan)
      final requestedBaseByProduct = <String, int>{};
      for (final item in request.items) {
        final baseUnits = UnitConverter.toBaseUnits(
          qty: item.qty,
          conversionQty: item.unit.conversionQty,
        );
        requestedBaseByProduct[item.product.productId] =
            (requestedBaseByProduct[item.product.productId] ?? 0) + baseUnits;
      }

      final dbProductsById = <String, Product>{};
      for (final entry in requestedBaseByProduct.entries) {
        final dbProduct =
            await (_db.select(_db.products)..where(
                  (t) =>
                      t.productId.equals(entry.key) &
                      t.storeId.equals(request.storeId),
                ))
                .getSingleOrNull();
        if (dbProduct == null || dbProduct.isArchived) {
          throw const CheckoutValidationException(
            'Salah satu produk tidak ditemukan atau sudah diarsipkan.',
          );
        }
        if (entry.value > dbProduct.stockQty) {
          throw CheckoutValidationException(
            'Stok ${dbProduct.name} tidak mencukupi (butuh ${entry.value} ${dbProduct.baseUnit}, tersedia ${dbProduct.stockQty} ${dbProduct.baseUnit}).',
          );
        }
        dbProductsById[entry.key] = dbProduct;
      }

      // 2. Generate nomor struk anti-bentrok NATA-[device_code]-[YYMMDD]-[4digit]
      final nowUtc = _nowUtc();
      final nowIso = nowUtc.toIso8601String();
      final invoiceNo = await _generateNextInvoiceNo(
        storeId: store.storeId,
        deviceCode: store.deviceCode,
        dateUtc: nowUtc,
      );

      final isPro = store.planType == PlanType.pro;
      final syncStatus = isPro ? SyncStatus.pending : SyncStatus.synced;
      final trxId = generateUuidV4();

      // 3. Insert header transactions (COMPLETED)
      await _db
          .into(_db.transactions)
          .insert(
            TransactionsCompanion.insert(
              trxId: Value(trxId),
              storeId: store.storeId,
              invoiceNo: invoiceNo,
              cashierId: cashier.userId,
              trxDate: nowIso,
              subtotal: subtotal,
              discountAmount: Value(request.orderDiscount),
              totalAmount: totalAmount,
              paidAmount: finalPaidAmount,
              changeAmount: Value(changeAmount),
              paymentMethod: request.paymentMethod,
              status: const Value(TransactionStatus.completed),
              syncStatus: Value(syncStatus),
              updatedAt: Value(nowIso),
            ),
          );

      // 4. Insert transaction_items (HPP Snapshot), potong stok, & catat stock_price_logs
      final savedItems = <TransactionItem>[];
      final stockTracker = <String, int>{
        for (final entry in dbProductsById.entries)
          entry.key: entry.value.stockQty,
      };

      for (final item in request.items) {
        final dbProduct = dbProductsById[item.product.productId]!;
        final baseDeducted = UnitConverter.toBaseUnits(
          qty: item.qty,
          conversionQty: item.unit.conversionQty,
        );
        final unitCostSnapshot = UnitConverter.calculateUnitHpp(
          baseCostPrice: dbProduct.costPrice,
          conversionQty: item.unit.conversionQty,
        );
        final lineSubtotal = UnitConverter.calculateLineSubtotal(
          qty: item.qty,
          unitPrice: item.unit.unitPrice,
          itemDiscount: item.itemDiscount,
        );
        final itemId = generateUuidV4();

        await _db
            .into(_db.transactionItems)
            .insert(
              TransactionItemsCompanion.insert(
                itemId: Value(itemId),
                trxId: trxId,
                productId: dbProduct.productId,
                productNameSnapshot: dbProduct.name,
                unitNameSnapshot: item.unit.unitName,
                conversionQtySnapshot: item.unit.conversionQty,
                qty: item.qty,
                sellPriceSnapshot: item.unit.unitPrice,
                costPriceSnapshot: unitCostSnapshot,
                itemDiscount: Value(item.itemDiscount),
                lineSubtotal: lineSubtotal,
              ),
            );

        savedItems.add(
          TransactionItem(
            itemId: itemId,
            trxId: trxId,
            productId: dbProduct.productId,
            productNameSnapshot: dbProduct.name,
            unitNameSnapshot: item.unit.unitName,
            conversionQtySnapshot: item.unit.conversionQty,
            qty: item.qty,
            sellPriceSnapshot: item.unit.unitPrice,
            costPriceSnapshot: unitCostSnapshot,
            itemDiscount: item.itemDiscount,
            lineSubtotal: lineSubtotal,
          ),
        );

        final oldStock = stockTracker[dbProduct.productId]!;
        final newStock = oldStock - baseDeducted;
        stockTracker[dbProduct.productId] = newStock;

        await (_db.update(
          _db.products,
        )..where((t) => t.productId.equals(dbProduct.productId))).write(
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
                storeId: store.storeId,
                productId: dbProduct.productId,
                actorUserId: cashier.userId,
                actorRole: request.cashierRole,
                actionType: StockActionType.sale,
                stockDelta: Value(-baseDeducted),
                oldValue: Value(oldStock),
                newValue: Value(newStock),
                note: Value(
                  'Penjualan $invoiceNo (${item.qty} ${item.unit.unitName})',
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
                    'store_id': store.storeId,
                    'product_id': dbProduct.productId,
                    'actor_user_id': cashier.userId,
                    'actor_role': request.cashierRole,
                    'action_type': StockActionType.sale,
                    'stock_delta': -baseDeducted,
                    'old_value': oldStock,
                    'new_value': newStock,
                    'created_at': nowIso,
                  }),
                  createdAt: Value(nowIso),
                ),
              );
        }
      }

      // 5. Jika metode KASBON -> buat catatan piutang di kasbon_records
      KasbonRecord? savedKasbon;
      if (request.paymentMethod == PaymentMethod.kasbon) {
        final kasbonId = generateUuidV4();
        final cleanCustomer = request.customerName!.trim();
        final cleanPhone = request.customerPhone?.trim();
        final phoneVal = (cleanPhone == null || cleanPhone.isEmpty)
            ? null
            : cleanPhone;
        final cleanAddress = request.customerAddress?.trim();
        final addressVal = (cleanAddress == null || cleanAddress.isEmpty)
            ? null
            : cleanAddress;

        await _db
            .into(_db.kasbonRecords)
            .insert(
              KasbonRecordsCompanion.insert(
                kasbonId: Value(kasbonId),
                storeId: store.storeId,
                trxId: trxId,
                customerName: cleanCustomer,
                customerPhone: Value(phoneVal),
                customerAddress: Value(addressVal),
                totalDebt: totalAmount,
                paidDebt: const Value(0),
                status: const Value(KasbonStatus.belumLunas),
                syncStatus: Value(syncStatus),
                updatedAt: Value(nowIso),
              ),
            );

        savedKasbon = KasbonRecord(
          kasbonId: kasbonId,
          storeId: store.storeId,
          trxId: trxId,
          customerName: cleanCustomer,
          customerPhone: phoneVal,
          customerAddress: addressVal,
          totalDebt: totalAmount,
          paidDebt: 0,
          status: KasbonStatus.belumLunas,
          syncStatus: syncStatus,
          updatedAt: nowIso,
        );

        if (isPro) {
          await _db
              .into(_db.syncQueue)
              .insert(
                SyncQueueCompanion.insert(
                  entityType: 'kasbon_records',
                  entityId: kasbonId,
                  operation: SyncOperation.upsert,
                  payloadJson: jsonEncode({
                    'kasbon_id': kasbonId,
                    'store_id': store.storeId,
                    'trx_id': trxId,
                    'customer_name': cleanCustomer,
                    'customer_phone': phoneVal,
                    'customer_address': addressVal,
                    'total_debt': totalAmount,
                    'paid_debt': 0,
                    'status': KasbonStatus.belumLunas,
                    'updated_at': nowIso,
                  }),
                  createdAt: Value(nowIso),
                ),
              );
        }
      }

      // 6. Jika Plan Pro -> masukkan transaksi ke outbox sync_queue
      if (isPro) {
        await _db
            .into(_db.syncQueue)
            .insert(
              SyncQueueCompanion.insert(
                entityType: 'transactions',
                entityId: trxId,
                operation: SyncOperation.upsert,
                payloadJson: jsonEncode({
                  'trx_id': trxId,
                  'store_id': store.storeId,
                  'invoice_no': invoiceNo,
                  'cashier_id': cashier.userId,
                  'trx_date': nowIso,
                  'subtotal': subtotal,
                  'discount_amount': request.orderDiscount,
                  'total_amount': totalAmount,
                  'paid_amount': finalPaidAmount,
                  'change_amount': changeAmount,
                  'payment_method': request.paymentMethod,
                  'status': TransactionStatus.completed,
                  'items': savedItems
                      .map(
                        (i) => {
                          'item_id': i.itemId,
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
                }),
                createdAt: Value(nowIso),
              ),
            );
      }

      final savedTrx = await (_db.select(
        _db.transactions,
      )..where((t) => t.trxId.equals(trxId))).getSingle();

      return CheckoutReceipt(
        transaction: savedTrx,
        items: savedItems,
        store: store,
        cashierName: cashier.fullName,
        kasbon: savedKasbon,
      );
    });
  }

  /// Menghitung laba historis satu transaksi `COMPLETED` berdasarkan snapshot
  /// (`cost_price_snapshot`, `sell_price_snapshot`, diskon item & nota).
  Future<TransactionProfitSummary> calculateTransactionProfit(
    String trxId,
  ) async {
    final trx = await (_db.select(
      _db.transactions,
    )..where((t) => t.trxId.equals(trxId))).getSingle();
    if (trx.status != TransactionStatus.completed) {
      return TransactionProfitSummary(
        trxId: trxId,
        grossRevenue: 0,
        totalDiscount: 0,
        totalHpp: 0,
        netProfit: 0,
      );
    }

    final items = await (_db.select(
      _db.transactionItems,
    )..where((t) => t.trxId.equals(trxId))).get();

    var grossRevenue = 0;
    var itemDiscounts = 0;
    var totalHpp = 0;
    for (final item in items) {
      grossRevenue += item.qty * item.sellPriceSnapshot;
      itemDiscounts += item.itemDiscount;
      totalHpp += item.qty * item.costPriceSnapshot;
    }

    final totalDiscount = itemDiscounts + trx.discountAmount;
    final netProfit = grossRevenue - totalDiscount - totalHpp;
    return TransactionProfitSummary(
      trxId: trxId,
      grossRevenue: grossRevenue,
      totalDiscount: totalDiscount,
      totalHpp: totalHpp,
      netProfit: netProfit,
    );
  }

  /// Menambahkan produk baru secara cepat (mis. saat barcode belum terdaftar
  /// pada Mode Scan Berkelanjutan atau hasil pencarian nihil), lengkap dengan
  /// satuan dasar dan audit log `RESTOCK` (`BR-02`).
  Future<ProductWithUnits> createQuickProduct({
    required String storeId,
    required String actorUserId,
    required String actorRole,
    required String name,
    required int costPrice,
    required int sellPrice,
    required int stockQty,
    String? barcode,
    String category = 'Umum',
    String baseUnit = 'Pcs',
  }) async {
    final cleanName = name.trim();
    if (cleanName.length < 2) {
      throw const CheckoutValidationException(
        'Nama produk minimal 2 karakter.',
      );
    }
    if (costPrice < 0 || sellPrice < 0 || stockQty < 0) {
      throw const CheckoutValidationException(
        'Harga modal, harga jual, dan stok tidak boleh negatif.',
      );
    }

    final cleanBarcode = barcode?.trim();
    final barcodeVal = (cleanBarcode == null || cleanBarcode.isEmpty)
        ? null
        : cleanBarcode;
    final cleanCategory = category.trim().isEmpty ? 'Umum' : category.trim();
    final cleanBaseUnit = baseUnit.trim().isEmpty ? 'Pcs' : baseUnit.trim();
    final nowIso = _nowUtc().toIso8601String();

    return _db.transaction(() async {
      final store = await (_db.select(
        _db.stores,
      )..where((t) => t.storeId.equals(storeId))).getSingle();
      final isPro = store.planType == PlanType.pro;
      final syncStatus = isPro ? SyncStatus.pending : SyncStatus.synced;

      if (barcodeVal != null) {
        final existingByBarcode = await _db.productDao.findByBarcode(
          storeId,
          barcodeVal,
        );
        if (existingByBarcode != null) {
          throw CheckoutValidationException(
            'Barcode "$barcodeVal" sudah dipakai oleh "${existingByBarcode.name}".',
          );
        }
      }

      final productId = generateUuidV4();
      final unitId = generateUuidV4();
      final logId = generateUuidV4();

      await _db
          .into(_db.products)
          .insert(
            ProductsCompanion.insert(
              productId: Value(productId),
              storeId: storeId,
              barcode: Value(barcodeVal),
              name: cleanName,
              category: Value(cleanCategory),
              baseUnit: Value(cleanBaseUnit),
              costPrice: costPrice,
              sellPrice: sellPrice,
              stockQty: Value(stockQty),
              syncStatus: Value(syncStatus),
              updatedAt: Value(nowIso),
            ),
          );

      await _db
          .into(_db.productUnits)
          .insert(
            ProductUnitsCompanion.insert(
              unitId: Value(unitId),
              productId: productId,
              unitName: cleanBaseUnit,
              conversionQty: 1,
              unitPrice: sellPrice,
              isBase: const Value(true),
              updatedAt: Value(nowIso),
            ),
          );

      await _db
          .into(_db.stockPriceLogs)
          .insert(
            StockPriceLogsCompanion.insert(
              logId: Value(logId),
              storeId: storeId,
              productId: productId,
              actorUserId: actorUserId,
              actorRole: actorRole,
              actionType: StockActionType.restock,
              stockDelta: Value(stockQty),
              oldValue: const Value(0),
              newValue: Value(stockQty),
              note: const Value('Tambah produk cepat dari Kasir/Scan'),
              createdAt: Value(nowIso),
              syncStatus: Value(syncStatus),
            ),
          );

      if (isPro) {
        await _db
            .into(_db.syncQueue)
            .insert(
              SyncQueueCompanion.insert(
                entityType: 'products',
                entityId: productId,
                operation: SyncOperation.upsert,
                payloadJson: jsonEncode({
                  'product_id': productId,
                  'store_id': storeId,
                  'barcode': barcodeVal,
                  'name': cleanName,
                  'category': cleanCategory,
                  'base_unit': cleanBaseUnit,
                  'cost_price': costPrice,
                  'sell_price': sellPrice,
                  'stock_qty': stockQty,
                  'min_stock': NataConstants.defaultMinStock,
                  'expired_date': null,
                  'is_archived': false,
                  'archived_at': null,
                  'updated_at': nowIso,
                }),
                createdAt: Value(nowIso),
              ),
            );

        if (stockQty > 0) {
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
                    'action_type': StockActionType.restock,
                    'stock_delta': stockQty,
                    'old_value': 0,
                    'new_value': stockQty,
                    'note': 'Tambah produk cepat dari Kasir/Scan',
                    'created_at': nowIso,
                  }),
                  createdAt: Value(nowIso),
                ),
              );
        }
      }

      return (await _db.productDao.getProductWithUnits(productId))!;
    });
  }

  Future<String> _generateNextInvoiceNo({
    required String storeId,
    required String deviceCode,
    required DateTime dateUtc,
  }) async {
    final cleanCode = deviceCode.trim().toUpperCase();
    final yy = (dateUtc.year % 100).toString().padLeft(2, '0');
    final mm = dateUtc.month.toString().padLeft(2, '0');
    final dd = dateUtc.day.toString().padLeft(2, '0');
    final prefix = 'NATA-$cleanCode-$yy$mm$dd-';

    // Urutkan berdasarkan panjang string lalu leksikografis agar urutan >9999
    // (mis. 9999 -> 10000 -> 10001) tidak pernah bentrok UNIQUE constraint.
    final rows = await _db
        .customSelect(
          '''
          SELECT invoice_no
          FROM transactions
          WHERE store_id = ? AND invoice_no LIKE ?
          ORDER BY LENGTH(invoice_no) DESC, invoice_no DESC
          LIMIT 1
          ''',
          variables: [
            Variable.withString(storeId),
            Variable.withString('$prefix%'),
          ],
          readsFrom: {_db.transactions},
        )
        .get();

    var nextSeq = 1;
    if (rows.isNotEmpty) {
      final lastInvoice = rows.first.read<String>('invoice_no');
      final suffix = lastInvoice.substring(prefix.length);
      final parsed = int.tryParse(suffix);
      if (parsed != null && parsed >= 1) {
        nextSeq = parsed + 1;
      }
    }

    return generateInvoiceNo(
      deviceCode: cleanCode,
      date: dateUtc,
      sequence: nextSeq,
    );
  }
}
