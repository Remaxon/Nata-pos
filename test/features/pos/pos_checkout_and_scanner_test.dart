import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nata_pos/core/constants/app_constants.dart';
import 'package:nata_pos/core/theme/app_theme.dart';
import 'package:nata_pos/core/utils/scanner_sound.dart';
import 'package:nata_pos/data/local/app_database.dart';
import 'package:nata_pos/data/local/database_provider.dart';
import 'package:nata_pos/data/local/seed/toko_ayuk_seeder.dart';
import 'package:nata_pos/features/auth/providers/session_provider.dart';
import 'package:nata_pos/features/navigation/presentation/adaptive_shell_screen.dart';
import 'package:nata_pos/features/onboarding_tour/providers/onboarding_tour_provider.dart';
import 'package:nata_pos/features/pos/data/checkout_repository.dart';
import 'package:nata_pos/features/pos/domain/barcode_debouncer.dart';
import 'package:nata_pos/features/pos/domain/cart_models.dart';
import 'package:nata_pos/features/pos/presentation/continuous_scan_screen.dart';
import 'package:nata_pos/features/pos/presentation/widgets/checkout_sheet.dart';
import 'package:nata_pos/features/pos/presentation/widgets/payment_success_sheet.dart';
import 'package:nata_pos/features/pos/providers/cart_provider.dart';
import 'package:nata_pos/features/pos/services/receipt_formatter.dart';
import 'package:nata_pos/features/pos/services/receipt_output_service.dart';

class _FakePrinterAdapter implements BluetoothPrinterAdapter {
  _FakePrinterAdapter({
    this.bluetoothOn = false,
    this.connected = false,
  });

  bool bluetoothOn;
  bool connected;
  bool allowReconnect = false;
  bool writeSucceeds = false;
  int writeAttempts = 0;
  int connectAttempts = 0;
  String? lastConnectedMac;

  @override
  Future<bool> isBluetoothEnabled() async => bluetoothOn;

  @override
  Future<bool> isConnected() async => connected;

  @override
  Future<bool> connect(String macAddress) async {
    connectAttempts++;
    lastConnectedMac = macAddress;
    if (bluetoothOn && allowReconnect) {
      connected = true;
      return true;
    }
    return false;
  }

  @override
  Future<bool> writeBytes(List<int> bytes) async {
    writeAttempts++;
    return writeSucceeds;
  }
}

class _FakeShareAdapter implements ReceiptShareAdapter {
  String? lastSharedText;
  String? lastSubject;
  int shareCount = 0;

  @override
  Future<void> shareText(String text, {String? subject}) async {
    shareCount++;
    lastSharedText = text;
    lastSubject = subject;
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('TC-02 — Mode Scan Berkelanjutan & Debounce 2 Detik', () {
    test('ignores duplicate barcode within 2s and accepts different barcode immediately',
        () {
      var now = DateTime.utc(2026, 11, 29, 10, 0, 0);
      final debouncer = BarcodeDebouncer(clock: () => now);

      // Scan pertama diterima
      expect(debouncer.shouldAccept('8992761136017'), isTrue);

      // Diarahkan terus-menerus selama < 2 detik -> semua ditolak (anti dobel scan)
      now = now.add(const Duration(milliseconds: 500));
      expect(debouncer.shouldAccept('8992761136017'), isFalse);

      now = now.add(const Duration(milliseconds: 700)); // 1200ms
      expect(debouncer.shouldAccept('8992761136017'), isFalse);

      now = now.add(const Duration(milliseconds: 700)); // 1900ms
      expect(debouncer.shouldAccept('8992761136017'), isFalse);

      // Setelah tepat 2 detik (2000ms) -> barcode sama kembali diterima
      now = now.add(const Duration(milliseconds: 100)); // 2000ms
      expect(debouncer.shouldAccept('8992761136017'), isTrue);

      // Barcode berbeda langsung diterima 50ms kemudian (tanpa jeda)
      now = now.add(const Duration(milliseconds: 50));
      expect(debouncer.shouldAccept('089686010947'), isTrue);

      // Input kosong selalu ditolak
      expect(debouncer.shouldAccept('   '), isFalse);
    });

    test('quick-add unregistered barcode indexes into FTS5 and is searchable immediately',
        () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final seed = await TokoAyukSeeder.seedIfEmpty(db);
      final repo = CheckoutRepository(db);

      const newBarcode = '8998887776661';
      expect(await db.productDao.findByBarcode(seed.storeId, newBarcode), isNull);

      final created = await repo.createQuickProduct(
        storeId: seed.storeId,
        actorUserId: seed.cashierUserId,
        actorRole: UserRole.kasir,
        name: 'Susu Kaleng Frisian Flag',
        barcode: newBarcode,
        category: 'Minuman',
        baseUnit: 'Kaleng',
        costPrice: 11000,
        sellPrice: 13500,
        stockQty: 15,
      );

      expect(created.product.barcode, newBarcode);
      expect(created.units, hasLength(1));

      final byBarcode =
          await db.productDao.findByBarcode(seed.storeId, newBarcode);
      expect(byBarcode?.productId, created.product.productId);

      final byFts =
          await db.productDao.searchProductsFts(seed.storeId, 'frisian');
      expect(byFts.map((p) => p.productId), [created.product.productId]);
    });
  });

  group('TC-04 — Checkout Multi-Satuan, HPP Snapshot, Kasbon & Sync Pro', () {
    late AppDatabase db;
    late SeedResult seed;
    late DateTime fakeNow;
    late CheckoutRepository repo;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      seed = await TokoAyukSeeder.seedIfEmpty(db);
      fakeNow = DateTime.utc(2026, 11, 29, 10, 5, 0);
      repo = CheckoutRepository(db, clock: () => fakeNow);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'deducts 12 Botol for 1 Dus Minyak Goreng and preserves Rp28.000 HPP snapshot after cost update',
      () async {
        final minyak = (await db.productDao
                .searchProductsWithUnitsFts(seed.storeId, 'Minyak Goreng'))
            .single;
        expect(minyak.product.stockQty, 24);
        expect(minyak.product.costPrice, 28000);

        final dusUnit = minyak.units.firstWhere((u) => u.unitName == 'Dus');
        expect(dusUnit.conversionQty, 12);
        expect(dusUnit.unitPrice, 390000);

        final receipt = await repo.processCheckout(
          CheckoutRequest(
            storeId: seed.storeId,
            cashierId: seed.cashierUserId,
            cashierRole: UserRole.kasir,
            items: [
              CartItem(product: minyak.product, unit: dusUnit, qty: 1),
            ],
            paymentMethod: PaymentMethod.tunai,
            paidAmount: 400000,
          ),
        );

        // 1. Invoice no anti-bentrok & status COMPLETED
        expect(receipt.transaction.invoiceNo, 'NATA-D1-261129-0001');
        expect(receipt.transaction.status, TransactionStatus.completed);
        expect(receipt.transaction.totalAmount, 390000);
        expect(receipt.transaction.paidAmount, 400000);
        expect(receipt.transaction.changeAmount, 10000);

        // 2. Stok berkurang tepat 12 menjadi 12 Botol
        final afterMinyak =
            await db.productDao.getProductWithUnits(minyak.product.productId);
        expect(afterMinyak!.product.stockQty, 12);

        // 3. stock_price_logs mencatat SALE (-12)
        final saleLogs = await (db.select(db.stockPriceLogs)
              ..where(
                (t) =>
                    t.productId.equals(minyak.product.productId) &
                    t.actionType.equals(StockActionType.sale),
              ))
            .get();
        expect(saleLogs, hasLength(1));
        expect(saleLogs.single.stockDelta, -12);
        expect(saleLogs.single.oldValue, 24);
        expect(saleLogs.single.newValue, 12);
        expect(saleLogs.single.actorRole, UserRole.kasir);

        // 4. Besok HPP produk diubah dari Rp28.000 -> Rp30.000
        await (db.update(db.products)
              ..where((t) => t.productId.equals(minyak.product.productId)))
            .write(const ProductsCompanion(costPrice: Value(30000)));

        // 5. Laporan laba transaksi kemarin tetap memakai HPP Rp28.000/botol (12 x 28.000 = 336.000)
        final profit =
            await repo.calculateTransactionProfit(receipt.transaction.trxId);
        expect(profit.grossRevenue, 390000);
        expect(profit.totalHpp, 336000);
        expect(profit.netProfit, 54000);
      },
    );

    test('creates kasbon_records on KASBON and enqueues sync_queue on Plan PRO',
        () async {
      // Ubah toko ke Plan PRO untuk menguji antrean outbox sync_queue
      await (db.update(db.stores)
            ..where((t) => t.storeId.equals(seed.storeId)))
          .write(const StoresCompanion(planType: Value(PlanType.pro)));

      final beras = (await db.productDao
              .searchProductsWithUnitsFts(seed.storeId, 'Beras Pandan'))
          .single;
      final baseUnit = beras.baseUnitEntry!;

      final receipt = await repo.processCheckout(
        CheckoutRequest(
          storeId: seed.storeId,
          cashierId: seed.masterUserId,
          cashierRole: UserRole.master,
          items: [
            CartItem(product: beras.product, unit: baseUnit, qty: 1),
          ],
          paymentMethod: PaymentMethod.kasbon,
          customerName: 'Bu Sari',
          customerPhone: '081234567890',
        ),
      );

      expect(receipt.kasbon, isNotNull);
      expect(receipt.kasbon!.customerName, 'Bu Sari');
      expect(receipt.kasbon!.totalDebt, 68000);
      expect(receipt.kasbon!.paidDebt, 0);
      expect(receipt.kasbon!.status, KasbonStatus.belumLunas);

      // Verifikasi outbox sync_queue berisi transaksi, kasbon, dan stock delta
      final queueEntries = await db.select(db.syncQueue).get();
      expect(
        queueEntries.map((e) => (e.entityType, e.operation)),
        containsAll([
          ('transactions', SyncOperation.upsert),
          ('kasbon_records', SyncOperation.upsert),
          ('stock_price_logs', SyncOperation.delta),
        ]),
      );
    });
  });

  group('TC-05 — Validasi Diskon & Stok Kurang', () {
    late AppDatabase db;
    late SeedResult seed;
    late CheckoutRepository repo;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      seed = await TokoAyukSeeder.seedIfEmpty(db);
      repo = CheckoutRepository(db);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'rejects order discount > subtotal and qty > available stock without saving transaction',
      () async {
        final container = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        final store = await (db.select(db.stores)
              ..where((t) => t.storeId.equals(seed.storeId)))
            .getSingle();
        final cashier = (await db.authDao.getUserById(seed.cashierUserId))!;
        container.read(sessionProvider.notifier).setAuthenticatedSession(
              store: store,
              user: cashier,
            );

        // Siapkan produk harga Rp10.000 stok 5 (subtotal 5 x 10.000 = Rp50.000)
        final item50k = await repo.createQuickProduct(
          storeId: seed.storeId,
          actorUserId: seed.masterUserId,
          actorRole: UserRole.master,
          name: 'Gula Khusus 50k',
          costPrice: 8000,
          sellPrice: 10000,
          stockQty: 5,
        );
        final unit = item50k.baseUnitEntry!;

        // 1. Tambah 5 unit -> sukses (subtotal Rp50.000)
        final add5 = container.read(cartProvider.notifier).addItem(
              product: item50k.product,
              unit: unit,
              qty: 5,
            );
        expect(add5.isSuccess, isTrue);
        expect(container.read(cartProvider).subtotal, 50000);

        // 2. Coba tambah 1 unit lagi (total 6 > stok 5) -> DITOLAK
        final addOverStock = container.read(cartProvider.notifier).addItem(
              product: item50k.product,
              unit: unit,
              qty: 1,
            );
        expect(addOverStock.isSuccess, isFalse);
        expect(addOverStock.errorMessage, contains('tidak mencukupi'));

        // 3. Coba input diskon nota Rp60.000 (> subtotal Rp50.000) -> DITOLAK
        final overDiscount =
            container.read(cartProvider.notifier).setOrderDiscount(60000);
        expect(overDiscount.isSuccess, isFalse);
        expect(overDiscount.errorMessage, contains('melebihi subtotal'));

        // 4. Coba input diskon negatif -> DITOLAK
        final negDiscount =
            container.read(cartProvider.notifier).setOrderDiscount(-1000);
        expect(negDiscount.isSuccess, isFalse);

        // 5. Validasi lapis repository: diskon Rp60.000 tetap dilempar exception & DB tetap kosong
        await expectLater(
          () => repo.processCheckout(
            CheckoutRequest(
              storeId: seed.storeId,
              cashierId: seed.cashierUserId,
              cashierRole: UserRole.kasir,
              items: container.read(cartProvider).items,
              orderDiscount: 60000,
              paymentMethod: PaymentMethod.tunai,
              paidAmount: 50000,
            ),
          ),
          throwsA(isA<CheckoutValidationException>()),
        );

        // 6. Validasi lapis repository: qty melebihi stok tetap ditolak & tidak simpan transaksi
        await expectLater(
          () => repo.processCheckout(
            CheckoutRequest(
              storeId: seed.storeId,
              cashierId: seed.cashierUserId,
              cashierRole: UserRole.kasir,
              items: [CartItem(product: item50k.product, unit: unit, qty: 6)],
              paymentMethod: PaymentMethod.tunai,
              paidAmount: 60000,
            ),
          ),
          throwsA(isA<CheckoutValidationException>()),
        );

        // Pastikan 0 transaksi tersimpan & stok tetap 5
        expect(await db.select(db.transactions).get(), isEmpty);
        final afterProduct =
            await db.productDao.getProductWithUnits(item50k.product.productId);
        expect(afterProduct!.product.stockQty, 5);
      },
    );
  });

  group('TC-09 — Gagal Cetak Printer Bluetooth & Fallback Nota WA', () {
    test(
      'keeps COMPLETED transaction & stock deduction when printer fails and formats WA receipt',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final repo = CheckoutRepository(
          db,
          clock: () => DateTime.utc(2026, 11, 25, 3, 5),
        );

        final beras = (await db.productDao
                .searchProductsWithUnitsFts(seed.storeId, 'Beras Pandan'))
            .single;
        final initialStock = beras.product.stockQty;

        // 1. Checkout sukses tersimpan ke SQLite
        final receipt = await repo.processCheckout(
          CheckoutRequest(
            storeId: seed.storeId,
            cashierId: seed.cashierUserId,
            cashierRole: UserRole.kasir,
            items: [
              CartItem(
                product: beras.product,
                unit: beras.baseUnitEntry!,
                qty: 1,
              ),
            ],
            paymentMethod: PaymentMethod.tunai,
            paidAmount: 100000,
          ),
        );

        // 2. Printer Bluetooth dalam keadaan mati -> gagal cetak tanpa merusak transaksi
        final fakePrinter = _FakePrinterAdapter(
          bluetoothOn: false,
          connected: false,
        );
        final fakeShare = _FakeShareAdapter();
        final outputService = ReceiptOutputService(
          printerAdapter: fakePrinter,
          shareAdapter: fakeShare,
        );

        final printResult = await outputService.printThermalReceipt(receipt);
        expect(printResult.isSuccess, isFalse);
        expect(printResult.errorMessage, isNotNull);

        // Transaksi di SQLite TETAP COMPLETED dan stok tetap terpotong tepat 1x
        final dbTrx = await (db.select(db.transactions)
              ..where((t) => t.trxId.equals(receipt.transaction.trxId)))
            .getSingle();
        expect(dbTrx.status, TransactionStatus.completed);

        final dbBeras =
            await db.productDao.getProductWithUnits(beras.product.productId);
        expect(dbBeras!.product.stockQty, initialStock - 1);

        // 3. Fallback kirim nota teks WhatsApp mengikuti template Spesifikasi Teknis
        final waText = await outputService.shareReceiptToWhatsApp(receipt);
        expect(fakeShare.shareCount, 1);
        expect(waText, contains('*TOKO AYUK'));
        expect(waText, contains('No. Struk : ${receipt.transaction.invoiceNo}'));
        expect(waText, contains('Kasir     : Siti (Kasir 1)'));
        expect(waText, contains('Beras Pandan 5kg (1 Karung)'));
        expect(waText, contains('*TOTAL    : Rp68.000*'));
        expect(waText, contains('Tunai (Bayar Rp100.000 | Kembali Rp32.000)'));

        // Verifikasi payload ESC/POS juga terbentuk valid (58mm)
        final escBytes = ReceiptFormatter.buildEscPosBytes(receipt);
        expect(escBytes.take(2), [0x1B, 0x40]);
        expect(escBytes.length, greaterThan(40));
      },
    );

    testWidgets(
      'PaymentSuccessSheet shows Retry & WA fallback when Bluetooth printer is off',
      (WidgetTester tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final repo = CheckoutRepository(db);

        final beras = (await db.productDao
                .searchProductsWithUnitsFts(seed.storeId, 'Beras Pandan'))
            .single;
        final receipt = await repo.processCheckout(
          CheckoutRequest(
            storeId: seed.storeId,
            cashierId: seed.cashierUserId,
            cashierRole: UserRole.kasir,
            items: [
              CartItem(
                product: beras.product,
                unit: beras.baseUnitEntry!,
                qty: 1,
              ),
            ],
            paymentMethod: PaymentMethod.tunai,
            paidAmount: 70000,
          ),
        );

        final fakePrinter = _FakePrinterAdapter(bluetoothOn: false);
        final fakeShare = _FakeShareAdapter();
        final outputService = ReceiptOutputService(
          printerAdapter: fakePrinter,
          shareAdapter: fakeShare,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              receiptOutputServiceProvider.overrideWithValue(outputService),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => Center(
                    child: FilledButton(
                      onPressed: () => showPaymentSuccessSheet(
                        context: ctx,
                        receipt: receipt,
                      ),
                      child: const Text('Open Success'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Success'));
        await tester.pumpAndSettle();

        expect(find.text('Pembayaran Berhasil'), findsOneWidget);

        // Klik Cetak Struk saat printer mati -> muncul error & tombol berubah Coba Lagi
        await tester.tap(find.byKey(const Key('print_receipt_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('printer_error_banner')), findsOneWidget);
        expect(find.text('Coba Lagi'), findsOneWidget);

        // Klik Nota WA sebagai fallback -> shareAdapter terpanggil
        await tester.tap(find.byKey(const Key('share_wa_receipt_button')));
        await tester.pumpAndSettle();
        expect(fakeShare.shareCount, 1);
      },
    );
  });

  group('UI Improvements — Quick Cash, Tablet Shell Status Bar, Reset & Checkout',
      () {
    test('buildQuickCashAmounts suggests nearest Rupiah notes above totalAmount',
        () {
      expect(
        buildQuickCashAmounts(230500).map((e) => (e.label, e.value)).toList(),
        [
          ('Uang Pas', 230500),
          ('Rp250.000', 250000),
          ('Rp300.000', 300000),
        ],
      );

      expect(
        buildQuickCashAmounts(18000).map((e) => (e.label, e.value)).toList(),
        [
          ('Uang Pas', 18000),
          ('Rp20.000', 20000),
          ('Rp50.000', 50000),
        ],
      );

      expect(
        buildQuickCashAmounts(50000).map((e) => (e.label, e.value)).toList(),
        [
          ('Uang Pas', 50000),
          ('Rp100.000', 100000),
          ('Rp150.000', 150000),
        ],
      );

      expect(
        buildQuickCashAmounts(0).map((e) => (e.label, e.value)).toList(),
        [('Uang Pas', 0)],
      );
    });

    testWidgets(
      'Tablet shows blue status bar strip, single Reset in Cart panel, and 2-column Checkout dialog with dynamic cash suggestions',
      (WidgetTester tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final store = await (db.select(db.stores)
              ..where((t) => t.storeId.equals(seed.storeId)))
            .getSingle();
        final master = (await db.authDao.getUserById(seed.masterUserId))!;
        final beras = (await db.productDao
                .searchProductsWithUnitsFts(seed.storeId, 'Beras Pandan'))
            .single;

        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enableAutoOnboardingTourProvider.overrideWithValue(false),
          ],
        );
        addTearDown(container.dispose);
        container.read(sessionProvider.notifier).setAuthenticatedSession(
              store: store,
              user: master,
            );
        // 4 x Rp68.000 = Rp272.000 -> quick amounts: Uang Pas, Rp300.000, Rp350.000
        container.read(cartProvider.notifier).addItem(
              product: beras.product,
              unit: beras.baseUnitEntry!,
              qty: 4,
            );

        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const MediaQuery(
                data: MediaQueryData(
                  size: Size(1280, 800),
                  padding: EdgeInsets.only(top: 24),
                ),
                child: AdaptiveShellScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Status bar biru #1D63ED membentang di bagian paling atas shell tablet
        final statusFill = tester.widget<Container>(
          find.byKey(const Key('adaptive_status_bar_fill')),
        );
        expect(statusFill.color, NataColors.primary);

        // Hanya 1 tombol Reset (di panel keranjang tablet, bukan di header atas)
        expect(find.byKey(const Key('tablet_reset_cart_button')), findsOneWidget);
        expect(find.byKey(const Key('reset_cart_button')), findsNothing);

        // Buka Checkout -> tampil sebagai Dialog 2 kolom dengan saran nominal Rp300.000 & Rp350.000
        await tester.tap(find.text('Checkout & Bayar'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('tablet_checkout_dialog')), findsOneWidget);
        expect(find.text('Uang Pas'), findsOneWidget);
        expect(find.text('Rp300.000'), findsOneWidget);
        expect(find.text('Rp350.000'), findsOneWidget);
        expect(find.text('Rp150.000'), findsNothing);
        expect(
          find.byKey(const Key('checkout_submit_button')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Mobile keeps single Reset in top header and opens bottom sheet Checkout',
      (WidgetTester tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final store = await (db.select(db.stores)
              ..where((t) => t.storeId.equals(seed.storeId)))
            .getSingle();
        final master = (await db.authDao.getUserById(seed.masterUserId))!;
        final beras = (await db.productDao
                .searchProductsWithUnitsFts(seed.storeId, 'Beras Pandan'))
            .single;

        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enableAutoOnboardingTourProvider.overrideWithValue(false),
          ],
        );
        addTearDown(container.dispose);
        container.read(sessionProvider.notifier).setAuthenticatedSession(
              store: store,
              user: master,
            );
        container.read(cartProvider.notifier).addItem(
              product: beras.product,
              unit: beras.baseUnitEntry!,
              qty: 1,
            );

        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const AdaptiveShellScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('reset_cart_button')), findsOneWidget);
        expect(find.byKey(const Key('tablet_reset_cart_button')), findsNothing);

        await tester.tap(find.byKey(const Key('floating_checkout_bar')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('tablet_checkout_dialog')), findsNothing);
        expect(find.byKey(const Key('checkout_submit_button')), findsOneWidget);
      },
    );

    testWidgets(
      'ScannerSound invokes Android native playBeep channel and ContinuousScanScreen displays 2s guidance',
      (WidgetTester tester) async {
        var beepCalls = 0;
        const channel = MethodChannel('com.nata.nata_pos/scanner_sound');
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          (call) async {
            if (call.method == 'playBeep') {
              beepCalls++;
              return true;
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null),
        );

        await ScannerSound.playSuccessBeep();
        // Di testWidgets, defaultTargetPlatform adalah Android -> channel terpanggil.
        expect(beepCalls, 1);

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final store = await (db.select(db.stores)
              ..where((t) => t.storeId.equals(seed.storeId)))
            .getSingle();
        final master = (await db.authDao.getUserById(seed.masterUserId))!;

        final container = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);
        container.read(sessionProvider.notifier).setAuthenticatedSession(
              store: store,
              user: master,
            );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const ContinuousScanScreen(enableCamera: false),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('jeda 2 dtk anti-ganda'),
          findsOneWidget,
        );
      },
    );
  });

  group('Regression Fixes — Tablet Portrait Overflow, Stale Discount, Kasbon Rp0, & Quick Add Pro Sync',
      () {
    testWidgets(
      'Tablet Portrait (750x1200): _TabletCartPanel Total row renders without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(750, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final store = await (db.select(db.stores)
              ..where((t) => t.storeId.equals(seed.storeId)))
            .getSingle();
        final master = (await db.authDao.getUserById(seed.masterUserId))!;

        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enableAutoOnboardingTourProvider.overrideWithValue(false),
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
              home: const AdaptiveShellScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tambahkan 2 item mahal agar nominal total besar di panel kanan sempit
        await tester.tap(find.byKey(const Key('product_card_Beras Pandan 5kg')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('product_card_Beras Pandan 5kg')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('tablet_cart_panel')), findsOneWidget);
        expect(find.text('Rp136.000'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'CheckoutSheet syncs order discount field when item qty is reduced and completes checkout',
      (tester) async {
        tester.view.physicalSize = const Size(420, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final store = await (db.select(db.stores)
              ..where((t) => t.storeId.equals(seed.storeId)))
            .getSingle();
        final master = (await db.authDao.getUserById(seed.masterUserId))!;
        final beras = (await db.productDao
                .searchProductsWithUnitsFts(seed.storeId, 'Beras Pandan'))
            .single;

        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enableAutoOnboardingTourProvider.overrideWithValue(false),
          ],
        );
        addTearDown(container.dispose);
        container
            .read(sessionProvider.notifier)
            .setAuthenticatedSession(store: store, user: master);
        container
            .read(cartProvider.notifier)
            .addItem(product: beras.product, unit: beras.units.first, qty: 2);

        final itemKey = container.read(cartProvider).items.single.key;

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => FilledButton(
                    onPressed: () => showCheckoutSheet(context: ctx),
                    child: const Text('Buka Checkout'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Buka Checkout'));
        await tester.pumpAndSettle();

        // Subtotal = 136.000 -> masukkan diskon nota 100.000
        await tester.enterText(
          find.byKey(const Key('checkout_order_discount_field')),
          '100000',
        );
        await tester.pumpAndSettle();

        // Kurangi qty dari 2 -> 1 (subtotal 68.000; diskon otomatis di-clamp ke 68.000)
        await tester.tap(find.byKey(Key('checkout_item_minus_$itemKey')));
        await tester.pumpAndSettle();

        final discountField = tester.widget<TextField>(
          find.byKey(const Key('checkout_order_discount_field')),
        );
        expect(discountField.controller?.text, '68000');

        final submitBtn = find.byKey(const Key('checkout_submit_button'));
        await tester.ensureVisible(submitBtn);
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('checkout_error_banner')), findsNothing);
        final saved = await db.select(db.transactions).get();
        expect(saved, hasLength(1));
        expect(saved.single.discountAmount, 68000);
        expect(saved.single.totalAmount, 0);
      },
    );

    test(
      'rejects KASBON checkout when totalAmount is Rp0 (100% discount) while allowing TUNAI',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final repo = CheckoutRepository(db);
        final beras = (await db.productDao
                .searchProductsWithUnitsFts(seed.storeId, 'Beras Pandan'))
            .single;

        await expectLater(
          () => repo.processCheckout(
            CheckoutRequest(
              storeId: seed.storeId,
              cashierId: seed.masterUserId,
              cashierRole: UserRole.master,
              items: [
                CartItem(product: beras.product, unit: beras.units.first, qty: 1),
              ],
              orderDiscount: 68000,
              paymentMethod: PaymentMethod.kasbon,
              customerName: 'Bu Test',
            ),
          ),
          throwsA(isA<CheckoutValidationException>()),
        );

        expect(await db.select(db.kasbonRecords).get(), isEmpty);
        expect(await db.select(db.transactions).get(), isEmpty);

        // Tunai Rp0 tetap diperbolehkan
        final tunaiFree = await repo.processCheckout(
          CheckoutRequest(
            storeId: seed.storeId,
            cashierId: seed.masterUserId,
            cashierRole: UserRole.master,
            items: [
              CartItem(product: beras.product, unit: beras.units.first, qty: 1),
            ],
            orderDiscount: 68000,
            paymentMethod: PaymentMethod.tunai,
            paidAmount: 0,
          ),
        );
        expect(tunaiFree.transaction.totalAmount, 0);
        expect(tunaiFree.kasbon, isNull);
      },
    );

    test(
      'createQuickProduct enqueues sync_queue on Plan Pro and rejects duplicate active barcode cleanly',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        await (db.update(db.stores)
              ..where((t) => t.storeId.equals(seed.storeId)))
            .write(const StoresCompanion(planType: Value(PlanType.pro)));

        final repo = CheckoutRepository(db);
        final created = await repo.createQuickProduct(
          storeId: seed.storeId,
          actorUserId: seed.masterUserId,
          actorRole: UserRole.master,
          name: 'Produk Quick Pro',
          barcode: '8991112223334',
          costPrice: 5000,
          sellPrice: 7000,
          stockQty: 10,
        );

        expect(created.product.syncStatus, SyncStatus.pending);
        final queue = await db.select(db.syncQueue).get();
        expect(
          queue.map((q) => (q.entityType, q.operation)),
          containsAll([
            ('products', SyncOperation.upsert),
            ('stock_price_logs', SyncOperation.delta),
          ]),
        );

        // Barcode duplikat ditolak dengan CheckoutValidationException ramah
        await expectLater(
          () => repo.createQuickProduct(
            storeId: seed.storeId,
            actorUserId: seed.masterUserId,
            actorRole: UserRole.master,
            name: 'Produk Duplikat',
            barcode: '8991112223334',
            costPrice: 4000,
            sellPrice: 6000,
            stockQty: 5,
          ),
          throwsA(isA<CheckoutValidationException>()),
        );
      },
    );
  });
}
