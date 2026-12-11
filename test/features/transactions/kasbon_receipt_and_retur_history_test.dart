import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nata_pos/core/constants/app_constants.dart';
import 'package:nata_pos/core/theme/app_theme.dart';
import 'package:nata_pos/data/local/app_database.dart';
import 'package:nata_pos/data/local/database_provider.dart';
import 'package:nata_pos/data/local/seed/toko_ayuk_seeder.dart';
import 'package:nata_pos/features/auth/providers/session_provider.dart';
import 'package:nata_pos/features/catalog/data/inventory_repository.dart';
import 'package:nata_pos/features/pos/data/checkout_repository.dart';
import 'package:nata_pos/features/pos/domain/cart_models.dart';
import 'package:nata_pos/features/pos/services/receipt_output_service.dart';
import 'package:nata_pos/features/transactions/data/transaction_repository.dart';
import 'package:nata_pos/features/transactions/presentation/transaksi_tab_screen.dart';
import 'package:nata_pos/features/transactions/services/kasbon_receipt_formatter.dart';

class _FakePrinter implements BluetoothPrinterAdapter {
  int writes = 0;
  List<int> lastBytes = const [];

  @override
  Future<bool> isBluetoothEnabled() async => true;

  @override
  Future<bool> isConnected() async => true;

  @override
  Future<bool> connect(String macAddress) async => true;

  @override
  Future<bool> writeBytes(List<int> bytes) async {
    writes++;
    lastBytes = bytes;
    return true;
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  final fixedNow = DateTime.utc(2026, 11, 29, 10, 0, 0);

  Future<({Store store, User user, CheckoutReceipt receipt, SeedResult seed})>
  prepareKasbon(AppDatabase db) async {
    final seed = await TokoAyukSeeder.seedIfEmpty(db);
    final checkoutRepo = CheckoutRepository(db, clock: () => fixedNow);
    final beras = (await db.productDao.searchProductsWithUnitsFts(
      seed.storeId,
      'Beras Pandan',
    )).single;
    final receipt = await checkoutRepo.processCheckout(
      CheckoutRequest(
        storeId: seed.storeId,
        cashierId: seed.cashierUserId,
        cashierRole: UserRole.kasir,
        items: [
          CartItem(product: beras.product, unit: beras.units.first, qty: 1),
        ],
        paymentMethod: PaymentMethod.kasbon,
        paidAmount: 0,
        customerName: 'Dexter',
      ),
    );
    final store = await (db.select(
      db.stores,
    )..where((t) => t.storeId.equals(seed.storeId))).getSingle();
    final cashier = await (db.select(
      db.users,
    )..where((t) => t.userId.equals(seed.cashierUserId))).getSingle();
    return (store: store, user: cashier, receipt: receipt, seed: seed);
  }

  group('Kasbon — setelah bayar langsung tampil detail + opsi cetak/WA', () {
    testWidgets(
      'cicilan lalu pelunasan: sheet beralih ke detail pembayaran dengan Cetak Struk, Kirim WA, & Selesai',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final ctx = await prepareKasbon(db);
        final fakePrinter = _FakePrinter();

        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => fixedNow),
            receiptOutputServiceProvider.overrideWithValue(
              ReceiptOutputService(printerAdapter: fakePrinter),
            ),
          ],
        );
        addTearDown(container.dispose);
        container
            .read(sessionProvider.notifier)
            .setAuthenticatedSession(store: ctx.store, user: ctx.user);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const TransaksiTabScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Buku Kasbon'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(Key('kasbon_pay_btn_${ctx.receipt.kasbon!.kasbonId}')),
        );
        await tester.pumpAndSettle();

        // Cicil sebagian
        await tester.enterText(
          find.byKey(const Key('kasbon_payment_amount_field')),
          '4000',
        );
        await tester.pumpAndSettle();
        final submit = find.byKey(const Key('kasbon_payment_submit_button'));
        await tester.ensureVisible(submit);
        await tester.tap(submit);
        await tester.pumpAndSettle();

        // Tampilan beralih ke detail pembayaran: form hilang, opsi struk muncul
        expect(find.text('Pembayaran Berhasil'), findsOneWidget);
        expect(
          find.byKey(const Key('kasbon_latest_payment_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('kasbon_payment_amount_field')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('kasbon_payment_submit_button')),
          findsNothing,
        );
        expect(find.byKey(const Key('kasbon_print_button')), findsOneWidget);
        expect(find.byKey(const Key('kasbon_share_wa_button')), findsOneWidget);
        expect(
          find.byKey(const Key('kasbon_receipt_done_button')),
          findsOneWidget,
        );

        // Cetak struk fisik -> bytes ESC/POS terkirim ke printer
        final printBtn = find.byKey(const Key('kasbon_print_button'));
        await tester.ensureVisible(printBtn);
        await tester.tap(printBtn);
        await tester.pumpAndSettle();
        expect(fakePrinter.writes, 1);
        final printed = latin1.decode(
          fakePrinter.lastBytes,
          allowInvalid: true,
        );
        expect(printed, contains('BUKTI BAYAR KASBON'));
        expect(printed, contains('Dexter'));
        expect(printed, contains('Rp4.000'));
        expect(
          find.byKey(const Key('kasbon_print_success_banner')),
          findsOneWidget,
        );

        // Lanjut "Catat Cicilan Lagi" -> lunasi sisa
        final again = find.byKey(const Key('kasbon_receipt_pay_again_button'));
        await tester.ensureVisible(again);
        await tester.tap(again);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('kasbon_payment_amount_field')),
          findsOneWidget,
        );

        final submit2 = find.byKey(const Key('kasbon_payment_submit_button'));
        await tester.ensureVisible(submit2);
        await tester.tap(submit2); // nominal default = sisa piutang
        await tester.pumpAndSettle();

        expect(find.text('Pembayaran Berhasil'), findsOneWidget);
        expect(find.byKey(const Key('kasbon_print_button')), findsOneWidget);
        expect(
          find.byKey(const Key('kasbon_receipt_pay_again_button')),
          findsNothing,
        );

        final record = await db.select(db.kasbonRecords).getSingle();
        expect(record.status, KasbonStatus.lunas);

        // Selesai menutup sheet
        final done = find.byKey(const Key('kasbon_receipt_done_button'));
        await tester.ensureVisible(done);
        await tester.tap(done);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('kasbon_latest_payment_card')),
          findsNothing,
        );
      },
    );

    test('KasbonReceiptFormatter.buildEscPosBytes memuat bayar, total, & status LUNAS', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final ctx = await prepareKasbon(db);
      final trxRepo = TransactionRepository(db, clock: () => fixedNow);
      final total = ctx.receipt.kasbon!.totalDebt;
      final paid = await trxRepo.recordKasbonPayment(
        storeId: ctx.seed.storeId,
        kasbonId: ctx.receipt.kasbon!.kasbonId,
        amount: total,
        paymentMethod: PaymentMethod.tunai,
        receivedByUserId: ctx.seed.masterUserId,
      );

      final bytes = KasbonReceiptFormatter.buildEscPosBytes(
        store: ctx.store,
        kasbon: paid,
      );
      final text = latin1.decode(bytes, allowInvalid: true);
      expect(text, contains('BUKTI BAYAR KASBON'));
      expect(text, contains('Dexter'));
      expect(text, contains('LUNAS'));
      expect(bytes.take(2), [0x1B, 0x40]);
    });
  });

  group('Retur Barang tercatat di Riwayat Transaksi', () {
    test(
      'getStockReturns mengikuti filter periode, Void kosong, Retur semua',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final beras = (await db.productDao.searchProductsWithUnitsFts(
          seed.storeId,
          'Beras Pandan',
        )).single;

        await InventoryRepository(db, clock: () => fixedNow).recordStockReturn(
          storeId: seed.storeId,
          productId: beras.product.productId,
          qty: 2,
          reason: ReturnReason.damaged,
          actorUserId: seed.cashierUserId,
          actorRole: UserRole.kasir,
        );

        final trxRepo = TransactionRepository(db, clock: () => fixedNow);
        final today = await trxRepo.getStockReturns(seed.storeId);
        expect(today, hasLength(1));
        expect(today.single.productName, beras.product.name);
        expect(today.single.returnedBaseQty, 2);
        expect(today.single.log.note, contains('[Barang Rusak]'));

        expect(
          await trxRepo.getStockReturns(
            seed.storeId,
            filter: TransactionHistoryFilter.voided,
          ),
          isEmpty,
        );
        expect(
          await trxRepo.getStockReturns(
            seed.storeId,
            filter: TransactionHistoryFilter.retur,
          ),
          hasLength(1),
        );

        // Hari berikutnya: filter "Hari Ini" kosong, tetapi "Retur" tetap ada
        final tomorrowRepo = TransactionRepository(
          db,
          clock: () => fixedNow.add(const Duration(days: 2)),
        );
        expect(await tomorrowRepo.getStockReturns(seed.storeId), isEmpty);
        expect(
          await tomorrowRepo.getStockReturns(
            seed.storeId,
            filter: TransactionHistoryFilter.retur,
          ),
          hasLength(1),
        );
        // Filter "Retur" tidak menampilkan transaksi penjualan
        expect(
          await trxRepo.getTransactions(
            seed.storeId,
            filter: TransactionHistoryFilter.retur,
          ),
          isEmpty,
        );
      },
    );

    testWidgets(
      'kartu RETUR tampil di Riwayat (Hari Ini) dan di filter Retur',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final ctx = await prepareKasbon(db);
        final beras = (await db.productDao.searchProductsWithUnitsFts(
          ctx.seed.storeId,
          'Beras Pandan',
        )).single;
        await InventoryRepository(db, clock: () => fixedNow).recordStockReturn(
          storeId: ctx.seed.storeId,
          productId: beras.product.productId,
          qty: 1,
          reason: ReturnReason.expired,
          actorUserId: ctx.seed.cashierUserId,
          actorRole: UserRole.kasir,
        );
        final log =
            await (db.select(db.stockPriceLogs)
                  ..where((t) => t.actionType.equals(StockActionType.retur)))
                .getSingle();

        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => fixedNow),
          ],
        );
        addTearDown(container.dispose);
        container
            .read(sessionProvider.notifier)
            .setAuthenticatedSession(store: ctx.store, user: ctx.user);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const TransaksiTabScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Hari Ini: transaksi + retur tampil berdampingan
        expect(
          find.byKey(Key('trx_card_${ctx.receipt.transaction.invoiceNo}')),
          findsOneWidget,
        );
        expect(find.byKey(Key('retur_card_${log.logId}')), findsOneWidget);
        expect(find.text('RETUR'), findsWidgets);

        // Filter Retur: hanya retur
        await tester.tap(find.byKey(const Key('trx_filter_retur')));
        await tester.pumpAndSettle();
        expect(find.byKey(Key('retur_card_${log.logId}')), findsOneWidget);
        expect(
          find.byKey(Key('trx_card_${ctx.receipt.transaction.invoiceNo}')),
          findsNothing,
        );
      },
    );
  });
}
