import 'package:drift/drift.dart' hide isNotNull, isNull;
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
import 'package:nata_pos/features/auth/domain/rbac_guard.dart';
import 'package:nata_pos/features/auth/providers/session_provider.dart';
import 'package:nata_pos/features/pos/data/checkout_repository.dart';
import 'package:nata_pos/features/pos/domain/cart_models.dart';
import 'package:nata_pos/features/pos/presentation/widgets/checkout_sheet.dart';
import 'package:nata_pos/features/pos/providers/cart_provider.dart';
import 'package:nata_pos/features/transactions/data/transaction_repository.dart';
import 'package:nata_pos/features/transactions/presentation/transaksi_tab_screen.dart';
import 'package:nata_pos/features/transactions/services/kasbon_receipt_formatter.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('TC-06 — Buku Kasbon (Alamat Opsional), Cicilan ACID, & Laba Akrual', () {
    late AppDatabase db;
    late SeedResult seed;
    late DateTime fakeNow;
    late CheckoutRepository checkoutRepo;
    late TransactionRepository trxRepo;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      seed = await TokoAyukSeeder.seedIfEmpty(db);
      fakeNow = DateTime.utc(2026, 11, 29, 9, 30, 0);
      checkoutRepo = CheckoutRepository(db, clock: () => fakeNow);
      trxRepo = TransactionRepository(db, clock: () => fakeNow);
    });

    tearDown(() async {
      await db.close();
    });

    test('records Kasbon with address, validates installments, auto-marks LUNAS, and computes accrual profit', () async {
      // Buat produk khusus Rp100.000 dengan HPP Rp70.000 sesuai skenario TC-06
      final itemProduct = await checkoutRepo.createQuickProduct(
        storeId: seed.storeId,
        actorUserId: seed.masterUserId,
        actorRole: UserRole.master,
        name: 'Paket Sembako Hemat',
        category: 'Sembako',
        baseUnit: 'Paket',
        costPrice: 70000,
        sellPrice: 100000,
        stockQty: 10,
      );
      final unit = itemProduct.units.single;

      // 1. Checkout Kasbon Rp100.000 lengkap dengan No. WA & Alamat Opsional
      final receipt = await checkoutRepo.processCheckout(
        CheckoutRequest(
          storeId: seed.storeId,
          cashierId: seed.cashierUserId,
          cashierRole: UserRole.kasir,
          items: [CartItem(product: itemProduct.product, unit: unit, qty: 1)],
          paymentMethod: PaymentMethod.kasbon,
          paidAmount: 0,
          customerName: 'Bu Sari',
          customerPhone: '0812-3456-7890',
          customerAddress: 'Jl. Melati No. 5, RT 03',
        ),
      );

      expect(receipt.kasbon, isNotNull);
      final kasbonId = receipt.kasbon!.kasbonId;
      expect(receipt.kasbon!.customerName, 'Bu Sari');
      expect(receipt.kasbon!.customerPhone, '0812-3456-7890');
      expect(receipt.kasbon!.customerAddress, 'Jl. Melati No. 5, RT 03');
      expect(receipt.kasbon!.totalDebt, 100000);
      expect(receipt.kasbon!.paidDebt, 0);
      expect(receipt.kasbon!.status, KasbonStatus.belumLunas);

      // 2. Validasi nominal cicilan tidak boleh <= 0 atau melebihi sisa piutang
      await expectLater(
        () => trxRepo.recordKasbonPayment(
          storeId: seed.storeId,
          kasbonId: kasbonId,
          amount: 0,
          paymentMethod: PaymentMethod.tunai,
          receivedByUserId: seed.cashierUserId,
        ),
        throwsA(isA<TransactionActionException>()),
      );
      await expectLater(
        () => trxRepo.recordKasbonPayment(
          storeId: seed.storeId,
          kasbonId: kasbonId,
          amount: 120000,
          paymentMethod: PaymentMethod.tunai,
          receivedByUserId: seed.cashierUserId,
        ),
        throwsA(isA<TransactionActionException>()),
      );

      // 3. Cicilan ke-1: Rp40.000 (Tunai) -> sisa Rp60.000, status BELUM_LUNAS
      fakeNow = fakeNow.add(const Duration(hours: 1));
      final afterFirst = await trxRepo.recordKasbonPayment(
        storeId: seed.storeId,
        kasbonId: kasbonId,
        amount: 40000,
        paymentMethod: PaymentMethod.tunai,
        receivedByUserId: seed.cashierUserId,
        note: 'Cicilan 1',
      );

      expect(afterFirst.record.paidDebt, 40000);
      expect(afterFirst.remainingDebt, 60000);
      expect(afterFirst.record.status, KasbonStatus.belumLunas);
      expect(afterFirst.payments, hasLength(1));
      expect(afterFirst.payments.first.payment.amount, 40000);
      expect(afterFirst.payments.first.payment.note, 'Cicilan 1');

      // 4. Cek Laba Akrual + Piutang Belum Tertagih (TC-06)
      final accrualMid = await trxRepo.calculateAccrualProfit(seed.storeId);
      expect(accrualMid.grossRevenue, 100000);
      expect(accrualMid.totalHpp, 70000);
      expect(accrualMid.netProfit, 30000);
      expect(accrualMid.uncollectedReceivables, 60000);

      // 5. Cicilan ke-2: Rp60.000 (Transfer) -> otomatis LUNAS!
      fakeNow = fakeNow.add(const Duration(hours: 2));
      final afterFull = await trxRepo.recordKasbonPayment(
        storeId: seed.storeId,
        kasbonId: kasbonId,
        amount: 60000,
        paymentMethod: PaymentMethod.transfer,
        receivedByUserId: seed.masterUserId,
        note: 'Pelunasan',
      );

      expect(afterFull.record.paidDebt, 100000);
      expect(afterFull.remainingDebt, 0);
      expect(afterFull.record.status, KasbonStatus.lunas);
      expect(afterFull.payments, hasLength(2));

      // Piutang belum tertagih turun ke Rp0, Laba Akrual tetap Rp30.000
      final accrualAfter = await trxRepo.calculateAccrualProfit(seed.storeId);
      expect(accrualAfter.netProfit, 30000);
      expect(accrualAfter.uncollectedReceivables, 0);

      // Tidak boleh menerima cicilan lagi setelah LUNAS
      await expectLater(
        () => trxRepo.recordKasbonPayment(
          storeId: seed.storeId,
          kasbonId: kasbonId,
          amount: 1000,
          paymentMethod: PaymentMethod.tunai,
          receivedByUserId: seed.masterUserId,
        ),
        throwsA(isA<TransactionActionException>()),
      );

      // 6. Verifikasi teks bukti pembayaran WhatsApp mengandung alamat & status LUNAS
      final proofText = KasbonReceiptFormatter.formatPaymentProof(
        storeName: 'Toko Ayuk',
        kasbon: afterFull,
      );
      expect(proofText, contains('BUKTI PEMBAYARAN KASBON'));
      expect(proofText, contains('Bu Sari'));
      expect(proofText, contains('Jl. Melati No. 5, RT 03'));
      expect(proofText, contains('Rp60.000'));
      expect(proofText, contains('LUNAS'));
    });

    test(
      'queues sync_queue entries on Plan Pro when recording installment',
      () async {
        await (db.update(db.stores)
              ..where((t) => t.storeId.equals(seed.storeId)))
            .write(const StoresCompanion(planType: Value(PlanType.pro)));

        final beras = (await db.productDao.searchProductsWithUnitsFts(
          seed.storeId,
          'Beras Pandan',
        )).single;
        final receipt = await checkoutRepo.processCheckout(
          CheckoutRequest(
            storeId: seed.storeId,
            cashierId: seed.masterUserId,
            cashierRole: UserRole.master,
            items: [
              CartItem(product: beras.product, unit: beras.units.first, qty: 1),
            ],
            paymentMethod: PaymentMethod.kasbon,
            paidAmount: 0,
            customerName: 'Pak Dedi',
            customerAddress: 'Blok B2',
          ),
        );

        await trxRepo.recordKasbonPayment(
          storeId: seed.storeId,
          kasbonId: receipt.kasbon!.kasbonId,
          amount: 20000,
          paymentMethod: PaymentMethod.qris,
          receivedByUserId: seed.masterUserId,
        );

        final queued = await db.select(db.syncQueue).get();
        expect(queued.any((q) => q.entityType == 'kasbon_payments'), isTrue);
        expect(
          queued.where((q) => q.entityType == 'kasbon_records').length,
          greaterThanOrEqualTo(2), // 1 saat checkout + 1 saat bayar cicilan
        );
      },
    );
  });

  group('TC-07 — Master Void ACID, Anti-Double-Void, & RBAC Kasir', () {
    late AppDatabase db;
    late SeedResult seed;
    late DateTime fakeNow;
    late CheckoutRepository checkoutRepo;
    late TransactionRepository trxRepo;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      seed = await TokoAyukSeeder.seedIfEmpty(db);
      fakeNow = DateTime.utc(2026, 11, 29, 11, 0, 0);
      checkoutRepo = CheckoutRepository(db, clock: () => fakeNow);
      trxRepo = TransactionRepository(db, clock: () => fakeNow);
    });

    tearDown(() async {
      await db.close();
    });

    test('blocks Kasir, validates reason >= 5 chars, restores multi-unit stock + VOID kasbon, and prevents double-void', () async {
      // Checkout 1 Dus Minyak Goreng (12 Botol, stok 24 -> 12) secara KASBON
      final minyak = (await db.productDao.searchProductsWithUnitsFts(
        seed.storeId,
        'Minyak Goreng',
      )).single;
      final dusUnit = minyak.units.firstWhere((u) => u.unitName == 'Dus');
      expect(minyak.product.stockQty, 24);
      expect(dusUnit.conversionQty, 12);

      final receipt = await checkoutRepo.processCheckout(
        CheckoutRequest(
          storeId: seed.storeId,
          cashierId: seed.cashierUserId,
          cashierRole: UserRole.kasir,
          items: [CartItem(product: minyak.product, unit: dusUnit, qty: 1)],
          paymentMethod: PaymentMethod.kasbon,
          paidAmount: 0,
          customerName: 'Bu Rina',
          customerAddress: 'Gang Mawar 12',
        ),
      );

      final trxId = receipt.transaction.trxId;
      final kasbonId = receipt.kasbon!.kasbonId;

      final stockAfterSale =
          await (db.select(db.products)
                ..where((t) => t.productId.equals(minyak.product.productId)))
              .getSingle();
      expect(stockAfterSale.stockQty, 12);

      // 1. Kasir dilarang melakukan Void (RBAC keras)
      await expectLater(
        () => trxRepo.voidTransaction(
          trxId: trxId,
          actorUserId: seed.cashierUserId,
          actorRole: UserRole.kasir,
          reason: 'Coba void oleh kasir',
        ),
        throwsA(isA<UnauthorizedRoleException>()),
      );

      // 2. Master dengan alasan < 5 karakter ditolak
      await expectLater(
        () => trxRepo.voidTransaction(
          trxId: trxId,
          actorUserId: seed.masterUserId,
          actorRole: UserRole.master,
          reason: 'batal'.substring(0, 4),
        ),
        throwsA(isA<TransactionActionException>()),
      );

      // 3. Master Void dengan alasan valid -> 1 blok ACID
      fakeNow = fakeNow.add(const Duration(minutes: 15));
      final voidedDetail = await trxRepo.voidTransaction(
        trxId: trxId,
        actorUserId: seed.masterUserId,
        actorRole: UserRole.master,
        reason: 'Pelanggan batal membeli 1 Dus minyak',
      );

      // Transaksi tetap ada di DB (larangan hard-delete) dengan status VOID
      expect(voidedDetail.transaction.status, TransactionStatus.voided);
      expect(
        voidedDetail.transaction.voidReason,
        'Pelanggan batal membeli 1 Dus minyak',
      );
      expect(voidedDetail.transaction.voidByUserId, seed.masterUserId);
      expect(voidedDetail.transaction.voidAt, isNotNull);

      // Stok kembali dari 12 -> 24 Botol (+12)
      final stockAfterVoid =
          await (db.select(db.products)
                ..where((t) => t.productId.equals(minyak.product.productId)))
              .getSingle();
      expect(stockAfterVoid.stockQty, 24);

      // Log VOID_RESTORE tercatat di stock_price_logs
      final voidLogs =
          await (db.select(db.stockPriceLogs)..where(
                (t) =>
                    t.productId.equals(minyak.product.productId) &
                    t.actionType.equals(StockActionType.voidRestore),
              ))
              .get();
      expect(voidLogs, hasLength(1));
      expect(voidLogs.single.actorUserId, seed.masterUserId);
      expect(voidLogs.single.actorRole, UserRole.master);
      expect(voidLogs.single.stockDelta, 12);
      expect(voidLogs.single.oldValue, 12);
      expect(voidLogs.single.newValue, 24);

      // Kasbon terkait berubah menjadi VOID & tidak lagi muncul di daftar aktif
      final kasbonRow = await (db.select(
        db.kasbonRecords,
      )..where((t) => t.kasbonId.equals(kasbonId))).getSingle();
      expect(kasbonRow.status, KasbonStatus.voided);
      expect(await trxRepo.getKasbonRecords(seed.storeId), isEmpty);

      // Kasbon yang sudah VOID tidak dapat dicicil
      await expectLater(
        () => trxRepo.recordKasbonPayment(
          storeId: seed.storeId,
          kasbonId: kasbonId,
          amount: 50000,
          paymentMethod: PaymentMethod.tunai,
          receivedByUserId: seed.masterUserId,
        ),
        throwsA(isA<TransactionActionException>()),
      );

      // Filter Riwayat "Void" menampilkan transaksi tersebut
      final voidedList = await trxRepo.getTransactions(
        seed.storeId,
        filter: TransactionHistoryFilter.voided,
      );
      expect(voidedList.map((e) => e.transaction.trxId), [trxId]);

      // Laba Akrual & Piutang tidak menghitung transaksi VOID
      final accrual = await trxRepo.calculateAccrualProfit(seed.storeId);
      expect(accrual.grossRevenue, 0);
      expect(accrual.uncollectedReceivables, 0);

      // 4. ANTI-DOUBLE-VOID: percobaan Void ke-2 ditolak & stok tetap 24 (bukan 36!)
      await expectLater(
        () => trxRepo.voidTransaction(
          trxId: trxId,
          actorUserId: seed.masterUserId,
          actorRole: UserRole.master,
          reason: 'Percobaan double void',
        ),
        throwsA(isA<TransactionActionException>()),
      );

      final stockAfterSecondAttempt =
          await (db.select(db.products)
                ..where((t) => t.productId.equals(minyak.product.productId)))
              .getSingle();
      expect(stockAfterSecondAttempt.stockQty, 24);

      final voidLogsAfterSecond =
          await (db.select(db.stockPriceLogs)..where(
                (t) =>
                    t.productId.equals(minyak.product.productId) &
                    t.actionType.equals(StockActionType.voidRestore),
              ))
              .get();
      expect(voidLogsAfterSecond, hasLength(1));
    });
  });

  group(
    'Widget Tests — Revisi Kasbon Checkout & Tab Transaksi (Master/Kasir)',
    () {
      testWidgets(
        'CheckoutSheet Kasbon displays optional address field and wraps helper text cleanly',
        (tester) async {
          final db = AppDatabase.forTesting(NativeDatabase.memory());
          addTearDown(db.close);
          final seed = await TokoAyukSeeder.seedIfEmpty(db);

          final store = await (db.select(
            db.stores,
          )..where((t) => t.storeId.equals(seed.storeId))).getSingle();
          final master = await (db.select(
            db.users,
          )..where((t) => t.userId.equals(seed.masterUserId))).getSingle();
          final beras = (await db.productDao.searchProductsWithUnitsFts(
            seed.storeId,
            'Beras Pandan',
          )).single;

          final container = ProviderContainer(
            overrides: [appDatabaseProvider.overrideWithValue(db)],
          );
          addTearDown(container.dispose);

          container
              .read(sessionProvider.notifier)
              .setAuthenticatedSession(store: store, user: master);
          container
              .read(cartProvider.notifier)
              .addItem(product: beras.product, unit: beras.units.first);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: AppTheme.light(),
                home: Scaffold(
                  body: Builder(
                    builder: (ctx) => Center(
                      child: FilledButton(
                        onPressed: () => showCheckoutSheet(context: ctx),
                        child: const Text('Buka Checkout'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.text('Buka Checkout'));
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const Key('payment_method_KASBON')));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('kasbon_customer_name_field')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('kasbon_customer_phone_field')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('kasbon_customer_address_field')),
            findsOneWidget,
          );

          final helperFinder = find.textContaining(
            'Nomor WhatsApp & alamat membantu membedakan pembeli lama/baru',
          );
          expect(helperFinder, findsOneWidget);
          final helperText = tester.widget<Text>(helperFinder);
          expect(helperText.softWrap, isTrue);

          // Isi nama, no WA, & alamat opsional lalu submit checkout Kasbon
          await tester.enterText(
            find.byKey(const Key('kasbon_customer_name_field')),
            'Pak Budi',
          );
          await tester.enterText(
            find.byKey(const Key('kasbon_customer_phone_field')),
            '0812-0000-1111',
          );
          await tester.enterText(
            find.byKey(const Key('kasbon_customer_address_field')),
            'Jl. Kenanga No. 8',
          );
          await tester.pumpAndSettle();

          final submitBtn = find.byKey(const Key('checkout_submit_button'));
          await tester.ensureVisible(submitBtn);
          await tester.tap(submitBtn);
          await tester.pumpAndSettle();

          final savedKasbon = await db.select(db.kasbonRecords).getSingle();
          expect(savedKasbon.customerName, 'Pak Budi');
          expect(savedKasbon.customerPhone, '0812-0000-1111');
          expect(savedKasbon.customerAddress, 'Jl. Kenanga No. 8');
        },
      );

      testWidgets(
        'Kasir sees Read-Only Riwayat without Void UI, and Buku Kasbon shows address & installment flow',
        (tester) async {
          final db = AppDatabase.forTesting(NativeDatabase.memory());
          addTearDown(db.close);
          final seed = await TokoAyukSeeder.seedIfEmpty(db);
          final fixedNow = DateTime.utc(2026, 11, 29, 10, 0, 0);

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
                CartItem(
                  product: beras.product,
                  unit: beras.units.first,
                  qty: 1,
                ),
              ],
              paymentMethod: PaymentMethod.kasbon,
              paidAmount: 0,
              customerName: 'Bu Ani',
              customerPhone: '0813-9999-0000',
              customerAddress: 'Perum Griya Asri Blok C4',
            ),
          );

          final store = await (db.select(
            db.stores,
          )..where((t) => t.storeId.equals(seed.storeId))).getSingle();
          final cashier = await (db.select(
            db.users,
          )..where((t) => t.userId.equals(seed.cashierUserId))).getSingle();

          final container = ProviderContainer(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              clockProvider.overrideWithValue(() => fixedNow),
            ],
          );
          addTearDown(container.dispose);

          container
              .read(sessionProvider.notifier)
              .setAuthenticatedSession(store: store, user: cashier);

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

          // Kasir melihat banner Read-Only & transaksi di daftar
          expect(
            find.byKey(const Key('kasir_readonly_banner')),
            findsOneWidget,
          );
          final cardFinder = find.byKey(
            Key('trx_card_${receipt.transaction.invoiceNo}'),
          );
          expect(cardFinder, findsOneWidget);

          // Buka Detail Transaksi -> TIDAK ada form Void untuk Kasir
          await tester.tap(cardFinder);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('detail_reprint_button')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('detail_share_wa_button')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('kasir_detail_readonly_note')),
            findsOneWidget,
          );
          expect(find.byKey(const Key('master_void_section')), findsNothing);
          expect(find.byKey(const Key('void_submit_button')), findsNothing);

          // Tutup modal detail
          await tester.tap(find.byTooltip('Tutup'));
          await tester.pumpAndSettle();

          // Pindah ke Sub-tab Buku Kasbon -> alamat pelanggan terlihat
          await tester.tap(find.text('Buku Kasbon'));
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('kasbon_total_receivables_card')),
            findsOneWidget,
          );
          expect(find.text('Bu Ani'), findsOneWidget);
          expect(find.text('Perum Griya Asri Blok C4'), findsOneWidget);

          // Buka modal Catat Bayar Cicilan & bayar cicilan Rp28.000
          await tester.tap(
            find.byKey(Key('kasbon_pay_btn_${receipt.kasbon!.kasbonId}')),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const Key('kasbon_payment_amount_field')),
            '28000',
          );
          await tester.pumpAndSettle();

          final submitBtn = find.byKey(
            const Key('kasbon_payment_submit_button'),
          );
          await tester.ensureVisible(submitBtn);
          await tester.tap(submitBtn);
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('kasbon_payment_success_banner')),
            findsOneWidget,
          );

          // Verifikasi tersimpan di SQLite (68.000 - 28.000 = 40.000 sisa)
          final updatedKasbon =
              await (db.select(db.kasbonRecords)
                    ..where((t) => t.kasbonId.equals(receipt.kasbon!.kasbonId)))
                  .getSingle();
          expect(updatedKasbon.paidDebt, 28000);
          expect(updatedKasbon.status, KasbonStatus.belumLunas);
        },
      );

      testWidgets(
        'Master can Void transaction from Detail Transaksi sheet and restore stock',
        (tester) async {
          final db = AppDatabase.forTesting(NativeDatabase.memory());
          addTearDown(db.close);
          final seed = await TokoAyukSeeder.seedIfEmpty(db);
          final fixedNow = DateTime.utc(2026, 11, 29, 10, 0, 0);

          final checkoutRepo = CheckoutRepository(db, clock: () => fixedNow);
          final beras = (await db.productDao.searchProductsWithUnitsFts(
            seed.storeId,
            'Beras Pandan',
          )).single;
          final initialStock = beras.product.stockQty;

          final receipt = await checkoutRepo.processCheckout(
            CheckoutRequest(
              storeId: seed.storeId,
              cashierId: seed.masterUserId,
              cashierRole: UserRole.master,
              items: [
                CartItem(
                  product: beras.product,
                  unit: beras.units.first,
                  qty: 2,
                ),
              ],
              paymentMethod: PaymentMethod.tunai,
              paidAmount: 150000,
            ),
          );

          final store = await (db.select(
            db.stores,
          )..where((t) => t.storeId.equals(seed.storeId))).getSingle();
          final master = await (db.select(
            db.users,
          )..where((t) => t.userId.equals(seed.masterUserId))).getSingle();

          final container = ProviderContainer(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              clockProvider.overrideWithValue(() => fixedNow),
            ],
          );
          addTearDown(container.dispose);

          container
              .read(sessionProvider.notifier)
              .setAuthenticatedSession(store: store, user: master);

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

          await tester.tap(
            find.byKey(Key('trx_card_${receipt.transaction.invoiceNo}')),
          );
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('master_void_section')), findsOneWidget);
          expect(find.textContaining('HPP Snapshot'), findsNothing);
          expect(find.textContaining('Modal:'), findsOneWidget);

          final reasonField = find.byKey(const Key('void_reason_field'));
          await tester.ensureVisible(reasonField);
          await tester.enterText(reasonField, 'Salah input jumlah karung');
          await tester.pumpAndSettle();

          final voidBtn = find.byKey(const Key('void_submit_button'));
          await tester.ensureVisible(voidBtn);
          await tester.tap(voidBtn);
          await tester.pumpAndSettle();

          // Dialog konfirmasi Void bebas info teknis internal
          expect(find.textContaining('VOID_RESTORE'), findsNothing);
          expect(
            find.textContaining('Status nota diubah permanen'),
            findsNothing,
          );
          expect(
            find.textContaining('Alasan: "Salah input jumlah karung"'),
            findsOneWidget,
          );

          await tester.tap(find.byKey(const Key('confirm_void_dialog_button')));
          await tester.pumpAndSettle();

          // Verifikasi transaksi menjadi VOID dan stok kembali ke awal
          final updatedTrx =
              await (db.select(db.transactions)
                    ..where((t) => t.trxId.equals(receipt.transaction.trxId)))
                  .getSingle();
          expect(updatedTrx.status, TransactionStatus.voided);

          final updatedProduct =
              await (db.select(db.products)
                    ..where((t) => t.productId.equals(beras.product.productId)))
                  .getSingle();
          expect(updatedProduct.stockQty, initialStock);
        },
      );
    },
  );
}
