import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nata_pos/core/constants/app_constants.dart';
import 'package:nata_pos/core/services/app_error_logger.dart';
import 'package:nata_pos/core/theme/app_theme.dart';
import 'package:nata_pos/data/local/app_database.dart';
import 'package:nata_pos/data/local/daos/product_dao.dart';
import 'package:nata_pos/data/local/database_provider.dart';
import 'package:nata_pos/data/local/seed/toko_ayuk_seeder.dart';
import 'package:nata_pos/features/auth/data/auth_repository.dart';
import 'package:nata_pos/features/auth/providers/session_provider.dart';
import 'package:nata_pos/features/catalog/data/inventory_repository.dart';
import 'package:nata_pos/features/catalog/presentation/barang_tab_screen.dart';
import 'package:nata_pos/features/catalog/services/bulk_product_import_service.dart';
import 'package:nata_pos/features/pos/data/checkout_repository.dart';
import 'package:nata_pos/features/pos/domain/barcode_debouncer.dart';
import 'package:nata_pos/features/pos/domain/cart_models.dart';
import 'package:nata_pos/features/pos/presentation/kasir_tab_screen.dart';
import 'package:nata_pos/features/profile/services/local_backup_service.dart';
import 'package:nata_pos/features/profile/services/profit_loss_report_service.dart';
import 'package:nata_pos/features/transactions/data/transaction_repository.dart';
import 'package:nata_pos/features/transactions/presentation/transaksi_tab_screen.dart';

/// Helper untuk menghitung statistik latensi (avg, p95, max) dalam milidetik.
class _LatencyStats {
  const _LatencyStats({
    required this.count,
    required this.avgMs,
    required this.p95Ms,
    required this.maxMs,
    required this.totalMs,
  });

  final int count;
  final double avgMs;
  final double p95Ms;
  final double maxMs;
  final double totalMs;

  static _LatencyStats fromMicros(List<int> micros) {
    final sorted = List<int>.from(micros)..sort();
    final totalUs = sorted.fold<int>(0, (a, b) => a + b);
    final p95Idx = ((sorted.length * 0.95).ceil() - 1).clamp(
      0,
      sorted.length - 1,
    );
    return _LatencyStats(
      count: sorted.length,
      avgMs: (totalUs / sorted.length) / 1000.0,
      p95Ms: sorted[p95Idx] / 1000.0,
      maxMs: sorted.last / 1000.0,
      totalMs: totalUs / 1000.0,
    );
  }

  @override
  String toString() =>
      'n=$count | avg=${avgMs.toStringAsFixed(2)}ms | '
      'p95=${p95Ms.toStringAsFixed(2)}ms | max=${maxMs.toStringAsFixed(2)}ms | '
      'total=${totalMs.toStringAsFixed(1)}ms';
}

/// Membuat dataset CSV massal berisi [validCount] produk valid,
/// [duplicateCount] baris duplikat, dan [invalidCount] baris tidak valid.
Uint8List _generateBulkCsv({
  required int validCount,
  int duplicateCount = 100,
  int invalidCount = 100,
}) {
  const categories = ['Sembako', 'Minuman', 'Makanan', 'Kebersihan', 'Umum'];
  const units = ['Pcs', 'Botol', 'Kg', 'Sachet', 'Pack'];
  final sb = StringBuffer()
    ..writeln(
      'Nama*,Harga Beli*,Harga Jual*,Stok Awal*,Satuan Dasar,Kategori,Barcode,Min. Stok,Expired (YYYY-MM-DD)',
    );

  for (var i = 1; i <= validCount; i++) {
    final cat = categories[i % categories.length];
    final unit = units[i % units.length];
    final cost = 1000 + ((i % 50) * 500);
    final sell = cost + 500 + ((i % 10) * 250);
    final stock = 50 + (i % 200);
    final barcode = '89988${i.toString().padLeft(8, '0')}';
    final exp = i % 7 == 0 ? '2027-06-30' : '';
    sb.writeln(
      'Produk Stress $cat $i,$cost,$sell,$stock,$unit,$cat,$barcode,10,$exp',
    );
  }

  for (var i = 1; i <= duplicateCount; i++) {
    final barcode = '89988${i.toString().padLeft(8, '0')}';
    sb.writeln('Duplikat Produk $i,2000,3000,10,Pcs,Umum,$barcode,5,');
  }

  for (var i = 1; i <= invalidCount; i++) {
    sb.writeln('X,-500,abc,-1,Pcs,Umum,,5,99/99/2026');
  }

  return Uint8List.fromList(utf8.encode(sb.toString()));
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('STRESS TEST NATA POS — Volume, Latensi, Konkurensi & Integritas', () {
    test(
      'ST-01 & ST-02: Bulk Import 2.000 Produk + FTS5 Search (<100ms SLA) + Archive/Restore Stress',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final inventoryRepo = InventoryRepository(db);

        // 1. Parse CSV 2.200 baris (2.000 valid + 100 duplikat + 100 invalid)
        final csvBytes = _generateBulkCsv(
          validCount: 2000,
          duplicateCount: 100,
          invalidCount: 100,
        );
        final existingBefore = await db.productDao.getActiveProducts(
          seed.storeId,
        );

        final parseSw = Stopwatch()..start();
        final parsed = BulkProductImportService.parseBytes(
          bytes: csvBytes,
          fileName: 'stress_2200.csv',
          existingActiveProducts: existingBefore,
        );
        parseSw.stop();

        expect(parsed.fatalError, isNull);
        expect(parsed.validCount, 2000);
        expect(parsed.duplicateCount, 100);
        expect(parsed.invalidCount, 100);

        // 2. Commit 2.000 produk secara ACID ke SQLite (+ FTS5 triggers + audit log)
        final commitSw = Stopwatch()..start();
        final commitRes = await inventoryRepo.importProductsBatch(
          storeId: seed.storeId,
          actorUserId: seed.masterUserId,
          actorRole: UserRole.master,
          drafts: parsed.validDrafts,
        );
        commitSw.stop();

        expect(commitRes.importedCount, 2000);
        expect(commitRes.skippedDuplicateCount, 0);

        final allActive = await db.productDao.getActiveProducts(seed.storeId);
        expect(allActive.length, 2008); // 8 Toko Ayuk + 2.000 stress

        // 3. FTS5 Search Stress (200 query beragam + adversarial input)
        final queries = <String>[
          'Sembako',
          'Produk Stress Minuman',
          '8998800001999',
          'Kebersihan 1500',
          'Indomie',
          'Minyak Goreng',
          'Produk 500',
          'Makanan 99',
          '""*+-()^; DROP TABLE products;--',
          'teh-pucuk (350ml) *"',
        ];
        final ftsMicros = <int>[];
        for (var i = 0; i < 200; i++) {
          final q = queries[i % queries.length];
          final sw = Stopwatch()..start();
          final res = await db.productDao.searchProductsWithUnitsFts(
            seed.storeId,
            q,
            limit: 20,
          );
          sw.stop();
          ftsMicros.add(sw.elapsedMicroseconds);
          if (q == '8998800001999') {
            expect(res.length, 1);
            expect(res.first.product.barcode, '8998800001999');
          }
        }
        final ftsStats = _LatencyStats.fromMicros(ftsMicros);

        // 4. Exact Barcode Lookup Stress (200 lookup)
        final bcMicros = <int>[];
        for (var i = 1; i <= 200; i++) {
          final code = '89988${(i * 10).toString().padLeft(8, '0')}';
          final sw = Stopwatch()..start();
          final found = await db.productDao.findByBarcode(seed.storeId, code);
          sw.stop();
          bcMicros.add(sw.elapsedMicroseconds);
          expect(found, isNotNull);
        }
        final bcStats = _LatencyStats.fromMicros(bcMicros);

        // 5. 100 Rapid Archive -> Search -> Restore FTS5 Trigger Sync Stress
        final archSw = Stopwatch()..start();
        for (var i = 0; i < 50; i++) {
          final target = allActive[10 + i];
          await db.productDao.archiveProduct(target.productId);
          final afterArch = await db.productDao.searchProductsFts(
            seed.storeId,
            target.barcode!,
          );
          expect(afterArch, isEmpty);
          await db.productDao.restoreProduct(target.productId);
          final afterRest = await db.productDao.searchProductsFts(
            seed.storeId,
            target.barcode!,
          );
          expect(afterRest.map((p) => p.productId), [target.productId]);
        }
        archSw.stop();

        // SLA: FTS5 P95 harus di bawah 100ms
        expect(
          ftsStats.p95Ms,
          lessThan(100.0),
          reason: 'FTS5 P95 melampaui SLA 100ms: $ftsStats',
        );

        // ignore: avoid_print
        print(
          '[STRESS ST-01/02] Parse 2200 CSV: ${parseSw.elapsedMilliseconds}ms | '
          'ACID Import 2000 produk: ${commitSw.elapsedMilliseconds}ms '
          '(${(2000 / (commitSw.elapsedMilliseconds / 1000)).toStringAsFixed(0)} prod/s)\n'
          '  FTS5 Search (200x over 2008 prod): $ftsStats\n'
          '  Exact Barcode (200x): $bcStats\n'
          '  50x Archive+Verify+Restore FTS5 cycle: ${archSw.elapsedMilliseconds}ms',
        );
      },
    );

    test(
      'ST-03, ST-06 & ST-07: 1.200 Checkout ACID (>999 SQLite IN boundary) + Laba/Rugi + PDF/Excel + Backup/Restore',
      () async {
        final fixedNow = DateTime(2026, 12, 25, 10, 0, 0);
        var tick = 0;
        DateTime nextClock() => fixedNow.add(Duration(seconds: tick++));

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final inventoryRepo = InventoryRepository(db, clock: nextClock);
        final checkoutRepo = CheckoutRepository(db, clock: nextClock);
        final trxRepo = TransactionRepository(db, clock: nextClock);
        final reportService = ProfitLossReportService(db);
        final backupService = LocalBackupService(db, clock: nextClock);

        // Siapkan 1.100 produk tambahan (>999) + stok tinggi pada 5 produk utama untuk 1.200 checkout
        final csvBytes = _generateBulkCsv(
          validCount: 1100,
          duplicateCount: 0,
          invalidCount: 0,
        );
        final parsed = BulkProductImportService.parseBytes(
          bytes: csvBytes,
          fileName: 'stress_1100.csv',
          existingActiveProducts: await db.productDao.getActiveProducts(
            seed.storeId,
          ),
        );
        await inventoryRepo.importProductsBatch(
          storeId: seed.storeId,
          actorUserId: seed.masterUserId,
          actorRole: UserRole.master,
          drafts: parsed.validDrafts,
        );

        // Ambil 5 produk untuk transaksi berulang & set stok awal 100.000
        final testProducts = await db.productDao.searchProductsWithUnitsFts(
          seed.storeId,
          'Produk Stress Sembako',
          limit: 5,
        );
        expect(testProducts.length, 5);
        final initialStockById = <String, int>{};
        for (final pw in testProducts) {
          await (db.update(db.products)
                ..where((t) => t.productId.equals(pw.product.productId)))
              .write(const ProductsCompanion(stockQty: Value(100000)));
          initialStockById[pw.product.productId] = 100000;
        }
        final refreshedProducts = <ProductWithUnits>[];
        for (final pw in testProducts) {
          refreshedProducts.add(
            (await db.productDao.getProductWithUnits(pw.product.productId))!,
          );
        }

        // Jalankan 1.200 checkout ACID (melewati batas klasik SQLite 999 parameter!)
        const totalCheckouts = 1200;
        final soldByProductId = <String, int>{};
        var expectedGross = 0;
        var expectedDiscount = 0;
        var expectedHpp = 0;
        var expectedUnpaidKasbon = 0;
        final invoiceSet = <String>{};
        final checkoutMicros = <int>[];
        final rng = Random(42);
        const methods = [
          PaymentMethod.tunai,
          PaymentMethod.transfer,
          PaymentMethod.qris,
          PaymentMethod.kasbon,
        ];

        final allCheckoutSw = Stopwatch()..start();
        for (var i = 0; i < totalCheckouts; i++) {
          final p1 = refreshedProducts[i % refreshedProducts.length];
          final p2 = refreshedProducts[(i + 1) % refreshedProducts.length];
          final qty1 = 1 + (i % 3);
          final qty2 = 1 + ((i + 1) % 2);
          final u1 = p1.baseUnitEntry!;
          final u2 = p2.baseUnitEntry!;
          final itemDisc = i % 5 == 0 ? 500 : 0;
          final orderDisc = i % 10 == 0 ? 1000 : 0;
          final method = methods[i % methods.length];

          final line1Gross = qty1 * u1.unitPrice;
          final line2Gross = qty2 * u2.unitPrice;
          final subtotal = (line1Gross - itemDisc) + line2Gross;
          final total = subtotal - orderDisc;

          final sw = Stopwatch()..start();
          final receipt = await checkoutRepo.processCheckout(
            CheckoutRequest(
              storeId: seed.storeId,
              cashierId: i.isEven ? seed.cashierUserId : seed.masterUserId,
              cashierRole: i.isEven ? UserRole.kasir : UserRole.master,
              items: [
                CartItem(
                  product: p1.product,
                  unit: u1,
                  qty: qty1,
                  itemDiscount: itemDisc,
                ),
                CartItem(product: p2.product, unit: u2, qty: qty2),
              ],
              paymentMethod: method,
              orderDiscount: orderDisc,
              paidAmount: method == PaymentMethod.tunai
                  ? total + (rng.nextInt(5) * 1000)
                  : total,
              customerName: method == PaymentMethod.kasbon
                  ? 'Pelanggan Stress ${i + 1}'
                  : null,
              customerPhone: method == PaymentMethod.kasbon
                  ? '0812${(10000000 + i)}'
                  : null,
            ),
          );
          sw.stop();
          checkoutMicros.add(sw.elapsedMicroseconds);

          expect(invoiceSet.add(receipt.transaction.invoiceNo), isTrue);
          soldByProductId[p1.product.productId] =
              (soldByProductId[p1.product.productId] ?? 0) + qty1;
          soldByProductId[p2.product.productId] =
              (soldByProductId[p2.product.productId] ?? 0) + qty2;
          expectedGross += line1Gross + line2Gross;
          expectedDiscount += itemDisc + orderDisc;
          expectedHpp +=
              (qty1 * p1.product.costPrice) + (qty2 * p2.product.costPrice);
          if (method == PaymentMethod.kasbon) {
            expectedUnpaidKasbon += total;
          }
        }
        allCheckoutSw.stop();
        final checkoutStats = _LatencyStats.fromMicros(checkoutMicros);

        // Verifikasi Konservasi Stok Eksak (0 drift setelah 1.200 transaksi!)
        for (final entry in initialStockById.entries) {
          final current = await (db.select(
            db.products,
          )..where((t) => t.productId.equals(entry.key))).getSingle();
          final expectedStock = entry.value - (soldByProductId[entry.key] ?? 0);
          expect(current.stockQty, expectedStock);
        }

        // Uji Query Riwayat > 999 transaksi (memicu `isIn(trxIds)` 1.200 elemen!)
        final histSw = Stopwatch()..start();
        final history = await trxRepo.getTransactions(
          seed.storeId,
          filter: TransactionHistoryFilter.month,
        );
        histSw.stop();
        expect(history.length, totalCheckouts);

        // Uji Query Buku Kasbon (300 kasbon belum lunas)
        final kasbonSw = Stopwatch()..start();
        final kasbons = await trxRepo.getKasbonRecords(seed.storeId);
        kasbonSw.stop();
        expect(kasbons.length, totalCheckouts ~/ 4);

        // Uji Kalkulasi Laba Akrual (memicu `isIn(trxIds)` 1.200 elemen!)
        final accrualSw = Stopwatch()..start();
        final accrual = await trxRepo.calculateAccrualProfit(seed.storeId);
        accrualSw.stop();
        expect(accrual.grossRevenue, expectedGross);
        expect(accrual.totalDiscount, expectedDiscount);
        expect(accrual.totalHpp, expectedHpp);
        expect(accrual.netProfit, expectedGross - expectedDiscount - expectedHpp);
        expect(accrual.uncollectedReceivables, expectedUnpaidKasbon);

        // ST-06: Laporan Laba/Rugi Bulanan + Ekspor Excel 3 Sheet + Ekspor PDF
        final reportSw = Stopwatch()..start();
        final report = await reportService.generateMonthlyReport(
          storeId: seed.storeId,
          actorRole: UserRole.master,
          year: 2026,
          month: 12,
        );
        reportSw.stop();
        expect(report.completedCount, totalCheckouts);
        expect(report.netProfit, accrual.netProfit);
        expect(report.uncollectedReceivables, expectedUnpaidKasbon);
        expect(report.stocks.length, 1108);

        final excelSw = Stopwatch()..start();
        final excelBytes = reportService.buildExcelBytes(report);
        excelSw.stop();
        expect(excelBytes.length, greaterThan(10000));

        final pdfSw = Stopwatch()..start();
        final pdfBytes = await reportService.buildPdfBytes(report);
        pdfSw.stop();
        expect(pdfBytes.length, greaterThan(10000));

        // ST-07: Ekspor Backup JSON Lokal + Validasi + Restore ACID (>1.100 produk & 1.200 transaksi)
        final expSw = Stopwatch()..start();
        final backupJson = await backupService.exportBackupJson(
          storeId: seed.storeId,
          actorRole: UserRole.master,
        );
        expSw.stop();

        final valSummary = backupService.validateBackupJson(backupJson);
        expect(valSummary.productCount, 1108);
        expect(valSummary.transactionCount, totalCheckouts);
        expect(valSummary.kasbonCount, totalCheckouts ~/ 4);

        final restSw = Stopwatch()..start();
        final restored = await backupService.restoreBackupJson(
          rawJson: backupJson,
          actorUserId: seed.masterUserId,
          actorRole: UserRole.master,
          masterPin: TokoAyukSeeder.defaultMasterPin,
        );
        restSw.stop();
        expect(restored.store.storeId, seed.storeId);

        // Pastikan integritas pasca-restore: jumlah baris + FTS5 tetap 100% utuh
        final afterRestoreAccrual = await trxRepo.calculateAccrualProfit(
          seed.storeId,
        );
        expect(afterRestoreAccrual.netProfit, accrual.netProfit);
        final afterRestoreFts = await db.productDao.searchProductsFts(
          seed.storeId,
          '8998800001050',
        );
        expect(afterRestoreFts.length, 1);

        // ignore: avoid_print
        print(
          '[STRESS ST-03/06/07] 1.200 Checkout ACID: ${allCheckoutSw.elapsedMilliseconds}ms '
          '(${(totalCheckouts / (allCheckoutSw.elapsedMilliseconds / 1000)).toStringAsFixed(1)} trx/s) | $checkoutStats\n'
          '  getTransactions(1200): ${histSw.elapsedMilliseconds}ms | getKasbon(300): ${kasbonSw.elapsedMilliseconds}ms | calculateAccrualProfit: ${accrualSw.elapsedMilliseconds}ms\n'
          '  generateMonthlyReport: ${reportSw.elapsedMilliseconds}ms | '
          'Excel (${(excelBytes.length / 1024).toStringAsFixed(1)} KB): ${excelSw.elapsedMilliseconds}ms | '
          'PDF (${(pdfBytes.length / 1024).toStringAsFixed(1)} KB): ${pdfSw.elapsedMilliseconds}ms\n'
          '  Backup Export (${(backupJson.length / 1024 / 1024).toStringAsFixed(2)} MB): ${expSw.elapsedMilliseconds}ms | '
          'Backup Restore ACID: ${restSw.elapsedMilliseconds}ms',
        );
      },
    );

    test(
      'ST-04: Concurrency & Race Condition Stress (Oversell, Anti-Double-Void, Kasbon Overpay, Stock Race)',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final checkoutRepo = CheckoutRepository(db);
        final trxRepo = TransactionRepository(db);
        final inventoryRepo = InventoryRepository(db);

        // 4a. Oversell Race: Stok hanya 5, tembak 20 checkout bersamaan (Future.wait)
        final minyak = (await db.productDao.searchProductsWithUnitsFts(
          seed.storeId,
          'Minyak Goreng',
        )).first;
        await (db.update(db.products)
              ..where((t) => t.productId.equals(minyak.product.productId)))
            .write(const ProductsCompanion(stockQty: Value(5)));
        final minyakFresh = (await db.productDao.getProductWithUnits(
          minyak.product.productId,
        ))!;
        final baseUnit = minyakFresh.baseUnitEntry!;

        var oversellSuccess = 0;
        var oversellRejected = 0;
        final succeededReceipts = <CheckoutReceipt>[];

        await Future.wait(
          List.generate(20, (_) async {
            try {
              final r = await checkoutRepo.processCheckout(
                CheckoutRequest(
                  storeId: seed.storeId,
                  cashierId: seed.cashierUserId,
                  cashierRole: UserRole.kasir,
                  items: [
                    CartItem(
                      product: minyakFresh.product,
                      unit: baseUnit,
                      qty: 1,
                    ),
                  ],
                  paymentMethod: PaymentMethod.tunai,
                  paidAmount: baseUnit.unitPrice,
                ),
              );
              oversellSuccess++;
              succeededReceipts.add(r);
            } on CheckoutValidationException {
              oversellRejected++;
            }
          }),
        );

        final afterOversell = await (db.select(
          db.products,
        )..where((t) => t.productId.equals(minyak.product.productId))).getSingle();
        expect(oversellSuccess, 5, reason: 'Tepat 5 checkout boleh sukses');
        expect(oversellRejected, 15, reason: '15 checkout sisanya wajib ditolak');
        expect(afterOversell.stockQty, 0, reason: 'Stok tidak boleh negatif');

        // 4b. Anti-Double-Void Race: Tembak 10 voidTransaction bersamaan pada 1 transaksi
        final targetTrxId = succeededReceipts.first.transaction.trxId;
        var voidSuccess = 0;
        var voidRejected = 0;

        await Future.wait(
          List.generate(10, (_) async {
            try {
              await trxRepo.voidTransaction(
                trxId: targetTrxId,
                actorUserId: seed.masterUserId,
                actorRole: UserRole.master,
                reason: 'Uji konkurensi anti double void',
              );
              voidSuccess++;
            } on TransactionActionException {
              voidRejected++;
            }
          }),
        );

        final afterVoid = await (db.select(
          db.products,
        )..where((t) => t.productId.equals(minyak.product.productId))).getSingle();
        expect(voidSuccess, 1, reason: 'Tepat 1 Void boleh sukses');
        expect(voidRejected, 9, reason: '9 Void ganda wajib ditolak');
        expect(
          afterVoid.stockQty,
          1,
          reason: 'Stok hanya boleh kembali 1x (+1), tidak boleh terinflasi',
        );

        // 4c. Concurrent Kasbon Payment Race: Utang 100.000, tembak 10 cicilan @25.000
        final beras = (await db.productDao.searchProductsWithUnitsFts(
          seed.storeId,
          'Beras',
        )).first;
        await (db.update(db.products)
              ..where((t) => t.productId.equals(beras.product.productId)))
            .write(const ProductsCompanion(stockQty: Value(500)));
        final berasFresh = (await db.productDao.getProductWithUnits(
          beras.product.productId,
        ))!;
        final berasUnit = berasFresh.baseUnitEntry!;
        // Buat 1 kasbon pas 4x unitPrice agar bisa dicicil 4x tepat
        final kasbonReceipt = await checkoutRepo.processCheckout(
          CheckoutRequest(
            storeId: seed.storeId,
            cashierId: seed.cashierUserId,
            cashierRole: UserRole.kasir,
            items: [
              CartItem(product: berasFresh.product, unit: berasUnit, qty: 4),
            ],
            paymentMethod: PaymentMethod.kasbon,
            customerName: 'Bu Sari Stress',
          ),
        );
        final kasbonId = kasbonReceipt.kasbon!.kasbonId;
        final installment = berasUnit.unitPrice; // tepat 1/4 totalDebt

        var paySuccess = 0;
        var payRejected = 0;
        await Future.wait(
          List.generate(10, (_) async {
            try {
              await trxRepo.recordKasbonPayment(
                storeId: seed.storeId,
                kasbonId: kasbonId,
                amount: installment,
                paymentMethod: PaymentMethod.tunai,
                receivedByUserId: seed.cashierUserId,
              );
              paySuccess++;
            } on TransactionActionException {
              payRejected++;
            }
          }),
        );

        final kasbonAfter = await (db.select(
          db.kasbonRecords,
        )..where((t) => t.kasbonId.equals(kasbonId))).getSingle();
        expect(paySuccess, 4);
        expect(payRejected, 6);
        expect(kasbonAfter.paidDebt, kasbonAfter.totalDebt);
        expect(kasbonAfter.status, KasbonStatus.lunas);

        // 4d. Concurrent Mixed Stock-In (+10) & Stock-Return (-4) -> 15x masing-masing = net +90
        final beforeMix = (await (db.select(
          db.products,
        )..where((t) => t.productId.equals(beras.product.productId))).getSingle())
            .stockQty;
        await Future.wait([
          ...List.generate(
            15,
            (_) => inventoryRepo.recordStockIn(
              storeId: seed.storeId,
              productId: beras.product.productId,
              qty: 10,
              actorUserId: seed.masterUserId,
              actorRole: UserRole.master,
            ),
          ),
          ...List.generate(
            15,
            (_) => inventoryRepo.recordStockReturn(
              storeId: seed.storeId,
              productId: beras.product.productId,
              qty: 4,
              reason: ReturnReason.damaged,
              actorUserId: seed.cashierUserId,
              actorRole: UserRole.kasir,
            ),
          ),
        ]);
        final afterMix = (await (db.select(
          db.products,
        )..where((t) => t.productId.equals(beras.product.productId))).getSingle())
            .stockQty;
        expect(afterMix, beforeMix + (15 * 10) - (15 * 4));

        // ignore: avoid_print
        print(
          '[STRESS ST-04] Oversell Race (20->5): $oversellSuccess ok / $oversellRejected ditolak | '
          'Double-Void Race (10->1): $voidSuccess ok / $voidRejected ditolak | '
          'Kasbon Pay Race (10->4): $paySuccess ok / $payRejected ditolak | '
          '30x Mixed Stock Race: delta=${afterMix - beforeMix} (eksak +90)',
        );
      },
    );

    test(
      'ST-05: Edge Case Invoice Sequence Overflow (>9.999 transaksi dalam 1 hari)',
      () async {
        final fixedDay = DateTime(2026, 12, 25, 15, 0, 0);
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final checkoutRepo = CheckoutRepository(db, clock: () => fixedDay);

        // Tanam transaksi ke-9999 pada hari yang sama
        await db.into(db.transactions).insert(
              TransactionsCompanion.insert(
                storeId: seed.storeId,
                invoiceNo: 'NATA-D1-261225-9999',
                cashierId: seed.masterUserId,
                trxDate: fixedDay.toUtc().toIso8601String(),
                subtotal: 10000,
                totalAmount: 10000,
                paidAmount: 10000,
                paymentMethod: PaymentMethod.tunai,
              ),
            );

        final minyak = (await db.productDao.searchProductsWithUnitsFts(
          seed.storeId,
          'Minyak Goreng',
        )).first;
        final unit = minyak.baseUnitEntry!;

        // Lakukan 3 checkout beruntun: 10000, 10001, 10002 (tidak boleh bentrok UNIQUE!)
        final invoices = <String>[];
        for (var i = 0; i < 3; i++) {
          final r = await checkoutRepo.processCheckout(
            CheckoutRequest(
              storeId: seed.storeId,
              cashierId: seed.masterUserId,
              cashierRole: UserRole.master,
              items: [CartItem(product: minyak.product, unit: unit, qty: 1)],
              paymentMethod: PaymentMethod.tunai,
              paidAmount: unit.unitPrice,
            ),
          );
          invoices.add(r.transaction.invoiceNo);
        }

        expect(invoices, [
          'NATA-D1-261225-10000',
          'NATA-D1-261225-10001',
          'NATA-D1-261225-10002',
        ]);

        // ignore: avoid_print
        print('[STRESS ST-05] Invoice overflow >9999: $invoices');
      },
    );

    test(
      'ST-08: Security PIN Brute-Force Lockout + 10.000x Scanner Burst + 1.000x Error Logger Flood',
      () async {
        var now = DateTime.utc(2026, 12, 25, 12, 0, 0);
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final authRepo = AuthRepository(db, clock: () => now);

        // 8a. 50x Brute-Force PIN salah -> terkunci tepat di percobaan ke-5
        final results = <PinLoginResult>[];
        for (var i = 0; i < 50; i++) {
          results.add(
            await authRepo.verifyPinLogin(
              userId: seed.masterUserId,
              pin: '0000',
            ),
          );
        }
        expect(
          results.take(4).every(
            (r) => r.failureReason == PinLoginFailureReason.wrongPin,
          ),
          isTrue,
        );
        expect(
          results.skip(4).every(
            (r) => r.failureReason == PinLoginFailureReason.lockedOut,
          ),
          isTrue,
        );

        // PIN BENAR tetap ditolak saat masih masa lockout 30 detik
        final blockedEvenValid = await authRepo.verifyPinLogin(
          userId: seed.masterUserId,
          pin: TokoAyukSeeder.defaultMasterPin,
        );
        expect(blockedEvenValid.isSuccess, isFalse);
        expect(blockedEvenValid.failureReason, PinLoginFailureReason.lockedOut);

        // Setelah 31 detik, PIN benar langsung berhasil
        now = now.add(const Duration(seconds: 31));
        final unlocked = await authRepo.verifyPinLogin(
          userId: seed.masterUserId,
          pin: TokoAyukSeeder.defaultMasterPin,
        );
        expect(unlocked.isSuccess, isTrue);

        // 8b. 10.000x Barcode Scanner Burst
        var scanClock = DateTime(2026, 12, 25, 12, 0, 0);
        final debouncer = BarcodeDebouncer(clock: () => scanClock);
        var accepted = 0;
        final scanSw = Stopwatch()..start();
        for (var i = 0; i < 10000; i++) {
          // 10 frame jitter pada barcode sama (setiap 100ms = 1 detik < 2 detik debounce)
          final code = '899000${(i ~/ 10).toString().padLeft(6, '0')}';
          if (debouncer.shouldAccept(code)) accepted++;
          scanClock = scanClock.add(const Duration(milliseconds: 100));
        }
        scanSw.stop();
        expect(accepted, 1000, reason: 'Harus menerima tepat 1.000 barcode unik');

        // 8c. 1.000x AppErrorLogger Flood + 500 Breadcrumbs + JSONL Disk Persistence
        final tempDir = await Directory.systemTemp.createTemp('nata_stress_');
        addTearDown(() => tempDir.delete(recursive: true));
        final logFile = File('${tempDir.path}${Platform.pathSeparator}err.jsonl');
        final logger = AppErrorLogger.forTesting(
          storageFile: logFile,
          maxEntries: 200,
          maxBreadcrumbs: 10,
        );
        await logger.initialize();

        final logSw = Stopwatch()..start();
        for (var i = 0; i < 500; i++) {
          logger.recordBreadcrumb('Nav step #$i');
        }
        for (var i = 0; i < 1000; i++) {
          logger.recordError(
            error: StateError('Stress error #$i'),
            stackTrace: StackTrace.current,
            context: 'StressBurst',
          );
        }
        await logger.flush();
        logSw.stop();

        expect(logger.entries.length, 200);
        expect(logger.recentBreadcrumbs.length, 10);

        // Reload di instance baru untuk pastikan JSONL tidak korup
        final reloaded = AppErrorLogger.forTesting(
          storageFile: logFile,
          maxEntries: 200,
        );
        await reloaded.initialize();
        expect(reloaded.entries.length, 200);
        expect(reloaded.entries.first.message, contains('#999'));

        // ignore: avoid_print
        print(
          '[STRESS ST-08] 50x PIN Brute-Force: terkunci di attempt #5 | '
          '10.000x Scanner Burst: ${scanSw.elapsedMilliseconds}ms ($accepted/1000 diterima) | '
          '1.000x ErrorLog + Flush + Reload: ${logSw.elapsedMilliseconds}ms (capped ${reloaded.entries.length})',
        );
      },
    );

    testWidgets(
      'ST-09: UI Render, Scroll & Rapid Interaction Stress (500 Produk + 200 Transaksi di 360x640)',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final store = await (db.select(
          db.stores,
        )..where((t) => t.storeId.equals(seed.storeId))).getSingle();
        final master = (await db.authDao.getUserById(seed.masterUserId))!;

        // Isi 500 produk + 150 transaksi + kasbon
        final inventoryRepo = InventoryRepository(db);
        final csvBytes = _generateBulkCsv(
          validCount: 500,
          duplicateCount: 0,
          invalidCount: 0,
        );
        final parsed = BulkProductImportService.parseBytes(
          bytes: csvBytes,
          fileName: 'ui_stress_500.csv',
          existingActiveProducts: await db.productDao.getActiveProducts(
            seed.storeId,
          ),
        );
        await inventoryRepo.importProductsBatch(
          storeId: seed.storeId,
          actorUserId: seed.masterUserId,
          actorRole: UserRole.master,
          drafts: parsed.validDrafts,
        );

        final checkoutRepo = CheckoutRepository(db);
        final sample = (await db.productDao.searchProductsWithUnitsFts(
          seed.storeId,
          'Produk Stress Sembako',
          limit: 1,
        )).first;
        await (db.update(db.products)
              ..where((t) => t.productId.equals(sample.product.productId)))
            .write(const ProductsCompanion(stockQty: Value(5000)));
        final sampleFresh = (await db.productDao.getProductWithUnits(
          sample.product.productId,
        ))!;
        for (var i = 0; i < 150; i++) {
          await checkoutRepo.processCheckout(
            CheckoutRequest(
              storeId: seed.storeId,
              cashierId: seed.masterUserId,
              cashierRole: UserRole.master,
              items: [
                CartItem(
                  product: sampleFresh.product,
                  unit: sampleFresh.baseUnitEntry!,
                  qty: 1,
                ),
              ],
              paymentMethod:
                  i % 3 == 0 ? PaymentMethod.kasbon : PaymentMethod.tunai,
              paidAmount: sampleFresh.baseUnitEntry!.unitPrice,
              customerName: i % 3 == 0 ? 'Kasbon UI $i' : null,
            ),
          );
        }

        final container = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);
        container
            .read(sessionProvider.notifier)
            .setAuthenticatedSession(store: store, user: master);

        // 9a. Stress KasirTabScreen (500 produk): render, rapid fling scroll, 10x rapid search
        final kasirSw = Stopwatch()..start();
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const Scaffold(body: KasirTabScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        kasirSw.stop();
        expect(tester.takeException(), isNull);

        for (var i = 0; i < 5; i++) {
          await tester.fling(
            find.byType(Scrollable).last,
            const Offset(0, -1200),
            2000,
          );
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);

        final searchField = find.byKey(const Key('kasir_search_field'));
        for (final q in ['Sembako', 'Minuman', '450', '8998800000123', '']) {
          await tester.enterText(searchField, q);
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // 9b. Stress BarangTabScreen (508 produk): render & heavy fling scroll
        final barangSw = Stopwatch()..start();
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const Scaffold(body: BarangTabScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        barangSw.stop();
        expect(tester.takeException(), isNull);

        for (var i = 0; i < 5; i++) {
          await tester.fling(
            find.byType(Scrollable).last,
            const Offset(0, -1500),
            2500,
          );
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);

        // 9c. Stress TransaksiTabScreen (150 transaksi + 50 kasbon): render, fling, switch sub-tab
        final trxSw = Stopwatch()..start();
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const Scaffold(body: TransaksiTabScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        trxSw.stop();
        expect(tester.takeException(), isNull);

        for (var i = 0; i < 4; i++) {
          await tester.fling(
            find.byType(Scrollable).last,
            const Offset(0, -1200),
            2000,
          );
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('Buku Kasbon'));
        await tester.pumpAndSettle();
        for (var i = 0; i < 3; i++) {
          await tester.fling(
            find.byType(Scrollable).last,
            const Offset(0, -1200),
            2000,
          );
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);

        // ignore: avoid_print
        print(
          '[STRESS ST-09 UI 360x640] Kasir(500 prod): ${kasirSw.elapsedMilliseconds}ms | '
          'Barang(508 prod): ${barangSw.elapsedMilliseconds}ms | '
          'Transaksi(150 trx+50 kasbon): ${trxSw.elapsedMilliseconds}ms | 0 layout/overflow exception',
        );
      },
    );
  });
}
