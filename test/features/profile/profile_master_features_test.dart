import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:excel/excel.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nata_pos/core/constants/app_constants.dart';
import 'package:nata_pos/core/theme/app_theme.dart';
import 'package:nata_pos/data/local/app_database.dart';
import 'package:nata_pos/data/local/database_provider.dart';
import 'package:nata_pos/data/local/seed/toko_ayuk_seeder.dart';
import 'package:nata_pos/features/auth/data/auth_repository.dart';
import 'package:nata_pos/features/auth/domain/rbac_guard.dart';
import 'package:nata_pos/features/auth/providers/session_provider.dart';
import 'package:nata_pos/features/pos/data/checkout_repository.dart';
import 'package:nata_pos/features/pos/domain/cart_models.dart';
import 'package:nata_pos/features/profile/data/profile_repository.dart';
import 'package:nata_pos/features/profile/presentation/profil_tab_screen.dart';
import 'package:nata_pos/features/profile/presentation/screens/cashiers_and_logs_screen.dart';
import 'package:nata_pos/features/profile/presentation/screens/profit_loss_report_screen.dart';
import 'package:nata_pos/features/profile/presentation/screens/receipt_template_screen.dart';
import 'package:nata_pos/features/profile/services/bluetooth_device_service.dart';
import 'package:nata_pos/features/profile/services/local_backup_service.dart';
import 'package:nata_pos/features/profile/services/profit_loss_report_service.dart';
import 'package:nata_pos/features/transactions/data/transaction_repository.dart';
import 'package:nata_pos/features/transactions/presentation/transaksi_tab_screen.dart';

class _FakeBluetoothManagerAdapter implements BluetoothManagerAdapter {
  bool enabled = true;
  bool permission = true;
  bool connected = false;
  List<PairedBluetoothDevice> paired = const [
    PairedBluetoothDevice(name: 'RPP02N-Thermal', macAddress: 'AA:BB:CC:11:22:33'),
  ];
  List<int>? lastWrittenBytes;

  @override
  Future<bool> isBluetoothEnabled() async => enabled;

  @override
  Future<bool> isPermissionGranted() async => permission;

  @override
  Future<bool> requestBluetoothPermission() async => permission;

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<List<PairedBluetoothDevice>> getPairedDevices() async => paired;

  @override
  Future<bool> connect(String macAddress) async {
    connected = enabled && paired.any((d) => d.macAddress == macAddress);
    return connected;
  }

  @override
  Future<bool> disconnect() async {
    connected = false;
    return true;
  }

  @override
  Future<bool> isConnected() async => connected;

  @override
  Future<bool> writeBytes(List<int> bytes) async {
    if (!connected) return false;
    lastWrittenBytes = bytes;
    return true;
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  double contrastRatio(Color a, Color b) {
    final l1 = a.computeLuminance();
    final l2 = b.computeLuminance();
    final lighter = l1 > l2 ? l1 : l2;
    final darker = l1 > l2 ? l2 : l1;
    return (lighter + 0.05) / (darker + 0.05);
  }

  group('ChipThemeData Contrast & Unselected Chip Text Readability (WCAG AA+)',
      () {
    test(
        'uses solid #1D63ED + white text when selected and white + #334155 unselected for BOTH labelStyle and secondaryLabelStyle',
        () {
      final theme = AppTheme.light();
      final chip = theme.chipTheme;

      expect(chip.backgroundColor, Colors.white);
      expect(chip.selectedColor, const Color(0xFF1D63ED));
      expect(chip.secondarySelectedColor, const Color(0xFF1D63ED));
      expect(chip.checkmarkColor, Colors.white);

      final resolvedBgSelected = chip.color?.resolve({WidgetState.selected});
      final resolvedBgIdle = chip.color?.resolve(<WidgetState>{});
      expect(resolvedBgSelected, const Color(0xFF1D63ED));
      expect(resolvedBgIdle, Colors.white);

      for (final style in [chip.labelStyle, chip.secondaryLabelStyle]) {
        expect(style, isA<WidgetStateTextStyle>());
        final wsStyle = style! as WidgetStateTextStyle;
        expect(wsStyle.resolve({WidgetState.selected}).color, Colors.white);
        final unselectedColor = wsStyle.resolve(<WidgetState>{}).color!;
        expect(unselectedColor, isNot(Colors.white));
        expect(unselectedColor, const Color(0xFF334155));
        expect(contrastRatio(unselectedColor, Colors.white), greaterThan(7.0));
      }
    });

    testWidgets(
      'unselected filter chips on Riwayat & Kasbon and Akun Kasir & Log have dark non-white Text.style.color with high contrast on Colors.white',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final store = await (db.select(db.stores)
              ..where((t) => t.storeId.equals(seed.storeId)))
            .getSingle();
        final master = await (db.select(db.users)
              ..where((t) => t.userId.equals(seed.masterUserId)))
            .getSingle();

        final container = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        container
            .read(sessionProvider.notifier)
            .setAuthenticatedSession(store: store, user: master);

        // 1. Cek chip pada Riwayat & Kasbon (TransaksiTabScreen)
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

        final trxSelectedText = tester.widget<Text>(
          find.descendant(
            of: find.byKey(const Key('trx_filter_today')),
            matching: find.byType(Text),
          ),
        );
        expect(trxSelectedText.style?.color, Colors.white);

        final trxUnselectedText = tester.widget<Text>(
          find.descendant(
            of: find.byKey(const Key('trx_filter_sevenDays')),
            matching: find.byType(Text),
          ),
        );
        expect(trxUnselectedText.style?.color, isNotNull);
        expect(trxUnselectedText.style?.color, isNot(Colors.white));
        expect(trxUnselectedText.style?.color, const Color(0xFF334155));
        expect(
          contrastRatio(trxUnselectedText.style!.color!, Colors.white),
          greaterThanOrEqualTo(4.5),
        );

        final trxUnselectedChip = tester.widget<ChoiceChip>(
          find.descendant(
            of: find.byKey(const Key('trx_filter_sevenDays')),
            matching: find.byType(ChoiceChip),
          ),
        );
        expect(trxUnselectedChip.backgroundColor, Colors.white);
        expect(trxUnselectedChip.selectedColor, const Color(0xFF1D63ED));

        // 2. Cek chip pada Akun Kasir & Log (CashiersAndLogsScreen)
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const CashiersAndLogsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final logSelectedText = tester.widget<Text>(
          find.descendant(
            of: find.byKey(const Key('log_filter_ALL')),
            matching: find.byType(Text),
          ),
        );
        expect(logSelectedText.style?.color, Colors.white);

        final logUnselectedText = tester.widget<Text>(
          find.descendant(
            of: find.byKey(const Key('log_filter_PRICE_UPDATE')),
            matching: find.byType(Text),
          ),
        );
        expect(logUnselectedText.style?.color, isNotNull);
        expect(logUnselectedText.style?.color, isNot(Colors.white));
        expect(logUnselectedText.style?.color, const Color(0xFF334155));
        expect(
          contrastRatio(logUnselectedText.style!.color!, Colors.white),
          greaterThanOrEqualTo(4.5),
        );

        // Tap chip tidak terpilih -> warnanya berubah jadi putih, chip lama jadi slate gelap
        await tester.tap(find.byKey(const Key('log_filter_PRICE_UPDATE')));
        await tester.pumpAndSettle();

        final afterSelectNew = tester.widget<Text>(
          find.descendant(
            of: find.byKey(const Key('log_filter_PRICE_UPDATE')),
            matching: find.byType(Text),
          ),
        );
        final afterDeselectOld = tester.widget<Text>(
          find.descendant(
            of: find.byKey(const Key('log_filter_ALL')),
            matching: find.byType(Text),
          ),
        );
        expect(afterSelectNew.style?.color, Colors.white);
        expect(afterDeselectOld.style?.color, const Color(0xFF334155));
      },
    );
  });

  group('ProfileRepository — Store, PIN Master, Cashiers, & Activity Logs', () {
    late AppDatabase db;
    late SeedResult seed;
    late ProfileRepository profileRepo;
    late AuthRepository authRepo;
    late CheckoutRepository checkoutRepo;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      seed = await TokoAyukSeeder.seedIfEmpty(db);
      profileRepo = ProfileRepository(db);
      authRepo = AuthRepository(db);
      checkoutRepo = CheckoutRepository(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('blocks Kasir from all Master Profile operations', () async {
      await expectLater(
        () => profileRepo.updateStoreProfile(
          storeId: seed.storeId,
          actorRole: UserRole.kasir,
          storeName: 'Hack',
          address: '',
          phone: '',
        ),
        throwsA(isA<UnauthorizedRoleException>()),
      );
      await expectLater(
        () => profileRepo.changeMasterPin(
          actorUserId: seed.masterUserId,
          actorRole: UserRole.kasir,
          currentPin: '1234',
          newPin: '9999',
        ),
        throwsA(isA<UnauthorizedRoleException>()),
      );
      await expectLater(
        () => profileRepo.getActivityLogs(
          storeId: seed.storeId,
          actorRole: UserRole.kasir,
        ),
        throwsA(isA<UnauthorizedRoleException>()),
      );
    });

    test(
      'updates store logo/QRIS, changes Master PIN, edits/deactivates cashier without deleting history, and lists logs',
      () async {
        // 1. Update store profile + local logo & QRIS path
        final updatedStore = await profileRepo.updateStoreProfile(
          storeId: seed.storeId,
          actorRole: UserRole.master,
          storeName: 'Toko Ayuk Utama',
          address: 'Jl. Merdeka 10',
          phone: '0812-1111-2222',
          logoPath: '/local/logo_ayuk.png',
          qrisImagePath: '/local/qris_ayuk.png',
          minStockDefault: 8,
        );
        expect(updatedStore.storeName, 'Toko Ayuk Utama');
        expect(updatedStore.logoPath, '/local/logo_ayuk.png');
        expect(updatedStore.qrisImagePath, '/local/qris_ayuk.png');
        expect(updatedStore.minStockDefault, 8);

        // 2. Change Master PIN (1234 -> 5678)
        await expectLater(
          () => profileRepo.changeMasterPin(
            actorUserId: seed.masterUserId,
            actorRole: UserRole.master,
            currentPin: '0000',
            newPin: '5678',
          ),
          throwsA(isA<ProfileActionException>()),
        );

        await profileRepo.changeMasterPin(
          actorUserId: seed.masterUserId,
          actorRole: UserRole.master,
          currentPin: TokoAyukSeeder.defaultMasterPin,
          newPin: '5678',
        );
        final loginNewPin = await authRepo.verifyPinLogin(
          userId: seed.masterUserId,
          pin: '5678',
        );
        expect(loginNewPin.isSuccess, isTrue);

        // 3. Kasir melakukan 1 transaksi -> lalu Master mengedit nama & menonaktifkan kasir
        final beras = (await db.productDao
                .searchProductsWithUnitsFts(seed.storeId, 'Beras Pandan'))
            .single;
        final receipt = await checkoutRepo.processCheckout(
          CheckoutRequest(
            storeId: seed.storeId,
            cashierId: seed.cashierUserId,
            cashierRole: UserRole.kasir,
            items: [
              CartItem(product: beras.product, unit: beras.units.first, qty: 1),
            ],
            paymentMethod: PaymentMethod.tunai,
            paidAmount: 70000,
          ),
        );

        final updatedCashier = await profileRepo.updateCashierAccount(
          actorRole: UserRole.master,
          cashierUserId: seed.cashierUserId,
          fullName: 'Siti Rahayu (Shift Pagi)',
          newPin: '4321',
          isActive: false,
        );
        expect(updatedCashier.fullName, 'Siti Rahayu (Shift Pagi)');
        expect(updatedCashier.isActive, isFalse);

        // Riwayat transaksi & log aktivitas kasir tetap utuh di SQLite
        final trxRow = await (db.select(db.transactions)
              ..where((t) => t.trxId.equals(receipt.transaction.trxId)))
            .getSingleOrNull();
        expect(trxRow, isNotNull);

        final logs = await profileRepo.getActivityLogs(
          storeId: seed.storeId,
          actorRole: UserRole.master,
        );
        expect(logs, isNotEmpty);
        expect(logs.first.log.actionType, StockActionType.sale);
        expect(logs.first.actorName, 'Siti Rahayu (Shift Pagi)');
      },
    );
  });

  group('Receipt Template & Bluetooth Device Service', () {
    late AppDatabase db;
    late SeedResult seed;
    late ProfileRepository profileRepo;
    late _FakeBluetoothManagerAdapter fakeBt;
    late BluetoothDeviceService btService;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      seed = await TokoAyukSeeder.seedIfEmpty(db);
      profileRepo = ProfileRepository(db);
      fakeBt = _FakeBluetoothManagerAdapter();
      btService = BluetoothDeviceService(db, adapter: fakeBt);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'saves 80mm template with logo toggle, previews 32 vs 48 cols, pairs Bluetooth, and runs Test Print safely',
      () async {
        final store = await profileRepo.updateReceiptTemplate(
          storeId: seed.storeId,
          actorRole: UserRole.master,
          paperSize: NataConstants.paperSize80mm,
          receiptHeader: 'TOKO AYUK GROSIR',
          receiptFooter: 'Barang dicek sebelum pulang',
          showLogoOnReceipt: true,
        );
        expect(store.paperSize, 80);
        expect(await profileRepo.getShowLogoOnReceipt(), isTrue);

        final lines58 = BluetoothDeviceService.buildReceiptPreviewLines(
          storeName: store.storeName,
          address: store.address,
          header: store.receiptHeader,
          footer: store.receiptFooter,
          paperSize: 58,
          showLogo: false,
        );
        final lines80 = BluetoothDeviceService.buildReceiptPreviewLines(
          storeName: store.storeName,
          address: store.address,
          header: store.receiptHeader,
          footer: store.receiptFooter,
          paperSize: 80,
          showLogo: true,
        );
        expect(lines58.contains('-' * 32), isTrue);
        expect(lines80.contains('-' * 48), isTrue);
        expect(lines80.any((l) => l.contains('[ LOGO TOKO ]')), isTrue);

        // Test print sebelum terhubung -> gagal aman tanpa crash
        final failRes = await btService.sendTestPrint(
          store: store,
          showLogo: true,
        );
        expect(failRes.isSuccess, isFalse);

        // Hubungkan ke printer paired & simpan preferensi
        final paired = await btService.getPairedDevices();
        expect(paired, hasLength(1));
        final connRes = await btService.connectAndSave(paired.first);
        expect(connRes.isSuccess, isTrue);
        final saved = await btService.getSavedPrinter();
        expect(saved?.macAddress, 'AA:BB:CC:11:22:33');

        // Test Print berhasil & mengirim ESC/POS bytes
        final okRes = await btService.sendTestPrint(
          store: store,
          showLogo: true,
        );
        expect(okRes.isSuccess, isTrue);
        expect(fakeBt.lastWrittenBytes, isNotNull);
        expect(fakeBt.lastWrittenBytes!.length, greaterThan(20));
      },
    );
  });

  group('ProfitLossReportService — Accrual, Weekly Chart, PDF & Excel 3 Sheets',
      () {
    late AppDatabase db;
    late SeedResult seed;
    late ProfitLossReportService reportService;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      seed = await TokoAyukSeeder.seedIfEmpty(db);
      reportService = ProfitLossReportService(db);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'computes monthly accrual P&L from HPP snapshot, excludes VOID, separates uncollected Kasbon, and builds valid PDF + 3-sheet Excel',
      () async {
        // Kasir diblokir mengakses laporan laba/rugi
        await expectLater(
          () => reportService.generateMonthlyReport(
            storeId: seed.storeId,
            actorRole: UserRole.kasir,
            year: 2026,
            month: 11,
          ),
          throwsA(isA<UnauthorizedRoleException>()),
        );

        final prod = await CheckoutRepository(db).createQuickProduct(
          storeId: seed.storeId,
          actorUserId: seed.masterUserId,
          actorRole: UserRole.master,
          name: 'Paket Grosir',
          category: 'Sembako',
          baseUnit: 'Paket',
          costPrice: 70000,
          sellPrice: 100000,
          stockQty: 20,
        );
        final unit = prod.units.single;

        // Trx 1 (Minggu 1: 4 Nov 2026) — Tunai Rp100.000, diskon nota Rp5.000, HPP Rp70.000 -> Laba Rp25.000
        await CheckoutRepository(
          db,
          clock: () => DateTime(2026, 11, 4, 10, 0),
        ).processCheckout(
          CheckoutRequest(
            storeId: seed.storeId,
            cashierId: seed.masterUserId,
            cashierRole: UserRole.master,
            items: [CartItem(product: prod.product, unit: unit, qty: 1)],
            orderDiscount: 5000,
            paymentMethod: PaymentMethod.tunai,
            paidAmount: 100000,
          ),
        );

        // Trx 2 (Minggu 3: 18 Nov 2026) — Kasbon Rp100.000, HPP Rp70.000 -> Laba Rp30.000; cicil Rp40.000 -> sisa piutang Rp60.000
        final kasbonReceipt = await CheckoutRepository(
          db,
          clock: () => DateTime(2026, 11, 18, 14, 0),
        ).processCheckout(
          CheckoutRequest(
            storeId: seed.storeId,
            cashierId: seed.cashierUserId,
            cashierRole: UserRole.kasir,
            items: [CartItem(product: prod.product, unit: unit, qty: 1)],
            paymentMethod: PaymentMethod.kasbon,
            customerName: 'Bu Sari',
            customerAddress: 'Jl. Melati 5',
          ),
        );
        await TransactionRepository(db).recordKasbonPayment(
          storeId: seed.storeId,
          kasbonId: kasbonReceipt.kasbon!.kasbonId,
          amount: 40000,
          paymentMethod: PaymentMethod.tunai,
          receivedByUserId: seed.masterUserId,
        );

        // Trx 3 (Minggu 4: 25 Nov 2026) — lalu di-VOID oleh Master (tidak boleh masuk omzet/laba)
        final voidedReceipt = await CheckoutRepository(
          db,
          clock: () => DateTime(2026, 11, 25, 16, 0),
        ).processCheckout(
          CheckoutRequest(
            storeId: seed.storeId,
            cashierId: seed.masterUserId,
            cashierRole: UserRole.master,
            items: [CartItem(product: prod.product, unit: unit, qty: 1)],
            paymentMethod: PaymentMethod.tunai,
            paidAmount: 100000,
          ),
        );
        await TransactionRepository(db).voidTransaction(
          trxId: voidedReceipt.transaction.trxId,
          actorUserId: seed.masterUserId,
          actorRole: UserRole.master,
          reason: 'Pelanggan batal membeli',
        );

        // Naikkan HPP master produk setelah transaksi (tidak boleh mengubah HPP snapshot historis!)
        await (db.update(db.products)
              ..where((t) => t.productId.equals(prod.product.productId)))
            .write(const ProductsCompanion(costPrice: Value(95000)));

        final report = await reportService.generateMonthlyReport(
          storeId: seed.storeId,
          actorRole: UserRole.master,
          year: 2026,
          month: 11,
        );

        expect(report.completedCount, 2);
        expect(report.voidedCount, 1);
        expect(report.grossRevenue, 200000);
        expect(report.totalDiscount, 5000);
        expect(report.totalHpp, 140000); // 2 * 70.000 (snapshot!)
        expect(report.netProfit, 55000); // 200k - 5k - 140k
        expect(report.uncollectedReceivables, 60000);

        // Grafik mingguan: Mgg 1 = 25.000, Mgg 3 = 30.000, total = 55.000
        expect(report.weeklyProfits, hasLength(4));
        expect(report.weeklyProfits[0].profit, 25000);
        expect(report.weeklyProfits[1].profit, 0);
        expect(report.weeklyProfits[2].profit, 30000);
        expect(report.weeklyProfits[3].profit, 0);

        // Ekspor PDF valid (magic header %PDF)
        final pdfBytes = await reportService.buildPdfBytes(report);
        expect(pdfBytes.length, greaterThan(500));
        expect(ascii.decode(pdfBytes.sublist(0, 4)), '%PDF');

        // Ekspor Excel valid dengan tepat 3 Sheet
        final excelBytes = reportService.buildExcelBytes(report);
        expect(excelBytes.length, greaterThan(500));
        final decodedExcel = Excel.decodeBytes(excelBytes);
        expect(
          decodedExcel.tables.keys.toList(),
          equals([
            'Ringkasan Laba Rugi',
            'Rincian Transaksi',
            'Stok & Kasbon',
          ]),
        );
      },
    );
  });

  group('LocalBackupService — Ekspor & Impor JSON (schema_version + PIN Master)',
      () {
    late AppDatabase db;
    late SeedResult seed;
    late LocalBackupService backupService;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      seed = await TokoAyukSeeder.seedIfEmpty(db);
      backupService = LocalBackupService(db);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'exports JSON, rejects incompatible schema_version & wrong PIN, and restores DB atomically with valid PIN Master',
      () async {
        // Kasir diblokir ekspor backup
        await expectLater(
          () => backupService.exportBackupJson(
            storeId: seed.storeId,
            actorRole: UserRole.kasir,
          ),
          throwsA(isA<UnauthorizedRoleException>()),
        );

        final backupJson = await backupService.exportBackupJson(
          storeId: seed.storeId,
          actorRole: UserRole.master,
        );
        final summary = backupService.validateBackupJson(backupJson);
        expect(summary.schemaVersion, db.schemaVersion);
        expect(summary.storeName, 'Toko Ayuk');
        expect(summary.productCount, greaterThanOrEqualTo(3));

        // Tolak schema_version yang tidak kompatibel (masa depan)
        final futureMap = jsonDecode(backupJson) as Map<String, dynamic>;
        futureMap['schema_version'] = 99;
        expect(
          () => backupService.validateBackupJson(jsonEncode(futureMap)),
          throwsA(isA<BackupException>()),
        );

        // Ubah nama toko di DB untuk memverifikasi restore mengembalikan data asli
        await (db.update(db.stores)
              ..where((t) => t.storeId.equals(seed.storeId)))
            .write(const StoresCompanion(storeName: Value('Toko Berubah')));

        // Tolak PIN Master salah
        await expectLater(
          () => backupService.restoreBackupJson(
            rawJson: backupJson,
            actorUserId: seed.masterUserId,
            actorRole: UserRole.master,
            masterPin: '9999',
          ),
          throwsA(isA<BackupException>()),
        );

        // Restore berhasil dengan PIN Master yang valid
        final restored = await backupService.restoreBackupJson(
          rawJson: backupJson,
          actorUserId: seed.masterUserId,
          actorRole: UserRole.master,
          masterPin: TokoAyukSeeder.defaultMasterPin,
        );
        expect(restored.store.storeName, 'Toko Ayuk');

        // Verifikasi SQLite & FTS5 aktif kembali setelah restore
        final storeInDb = await (db.select(db.stores)
              ..where((t) => t.storeId.equals(seed.storeId)))
            .getSingle();
        expect(storeInDb.storeName, 'Toko Ayuk');

        final ftsResults =
            await db.productDao.searchProductsFts(seed.storeId, 'beras');
        expect(ftsResults, isNotEmpty);
      },
    );
  });

  group('Widget Tests — Profil Master, Template Struk Live Preview, & Laporan Laba/Rugi',
      () {
    testWidgets('ProfilTabScreen shows Master menu and blocks Kasir',
        (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final seed = await TokoAyukSeeder.seedIfEmpty(db);
      final store = await (db.select(db.stores)
            ..where((t) => t.storeId.equals(seed.storeId)))
          .getSingle();
      final master = await (db.select(db.users)
            ..where((t) => t.userId.equals(seed.masterUserId)))
          .getSingle();
      final cashier = await (db.select(db.users)
            ..where((t) => t.userId.equals(seed.cashierUserId)))
          .getSingle();

      final container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);

      // Role Master melihat seluruh menu Profil
      container
          .read(sessionProvider.notifier)
          .setAuthenticatedSession(store: store, user: master);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const ProfilTabScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('menu_store_account')), findsOneWidget);
      expect(find.byKey(const Key('menu_cashiers_logs')), findsOneWidget);
      expect(find.byKey(const Key('menu_receipt_template')), findsOneWidget);
      expect(find.byKey(const Key('menu_profit_loss')), findsOneWidget);
      expect(find.byKey(const Key('menu_bluetooth_pairing')), findsOneWidget);
      expect(find.byKey(const Key('menu_backup_plan')), findsOneWidget);

      // Role Kasir langsung diblokir (Akses Ditolak)
      container
          .read(sessionProvider.notifier)
          .setAuthenticatedSession(store: store, user: cashier);
      await tester.pumpAndSettle();
      expect(find.text('Akses Ditolak'), findsOneWidget);
      expect(find.byKey(const Key('menu_profit_loss')), findsNothing);
    });

    testWidgets(
      'ReceiptTemplateScreen updates Live Preview on 80mm & logo toggle and ProfitLossReportScreen renders chart & export buttons',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final store = await (db.select(db.stores)
              ..where((t) => t.storeId.equals(seed.storeId)))
            .getSingle();
        final master = await (db.select(db.users)
              ..where((t) => t.userId.equals(seed.masterUserId)))
            .getSingle();

        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => DateTime(2026, 11, 29, 10)),
          ],
        );
        addTearDown(container.dispose);

        container
            .read(sessionProvider.notifier)
            .setAuthenticatedSession(store: store, user: master);

        // 1. Test Live Preview Template Struk
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const ReceiptTemplateScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Format 58mm (32 kolom)'), findsOneWidget);
        await tester.tap(find.text('80 mm (48 kolom)'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Format 80mm (48 kolom)'), findsOneWidget);

        await tester.tap(find.byKey(const Key('receipt_show_logo_switch')));
        await tester.pumpAndSettle();
        expect(find.textContaining('[ LOGO TOKO ]'), findsOneWidget);

        // 2. Test Halaman Laporan Laba/Rugi Bulanan
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const ProfitLossReportScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('report_net_profit_card')), findsOneWidget);
        expect(
          find.byKey(const Key('uncollected_receivables_card')),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('export_pdf_button')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.byKey(const Key('weekly_profit_chart_card')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('export_pdf_button')), findsOneWidget);
        expect(find.byKey(const Key('export_excel_button')), findsOneWidget);
      },
    );
  });

  group('Hapus Akun Kasir Aman FK & Lifecycle Modal Kasir (Anti-Dispose Crash)',
      () {
    test(
      'hard-deletes cashier with zero history, blocks Kasir/Master deletion, and protects cashier with transaction history',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final profileRepo = ProfileRepository(db);
        final authRepo = AuthRepository(db);
        final checkoutRepo = CheckoutRepository(db);

        // 1. Buat kasir baru tanpa riwayat
        final freshCashier = await authRepo.createCashierAccount(
          actorRole: UserRole.master,
          storeId: seed.storeId,
          fullName: 'Kasir Baru',
          pin: '2222',
        );

        // Role Kasir dilarang menghapus kasir
        await expectLater(
          () => profileRepo.deleteCashierAccount(
            actorRole: UserRole.kasir,
            cashierUserId: freshCashier.userId,
          ),
          throwsA(isA<UnauthorizedRoleException>()),
        );

        // Akun Master tidak boleh dihapus lewat deleteCashierAccount
        await expectLater(
          () => profileRepo.deleteCashierAccount(
            actorRole: UserRole.master,
            cashierUserId: seed.masterUserId,
          ),
          throwsA(isA<ProfileActionException>()),
        );

        // Kasir tanpa riwayat berhasil dihapus permanen
        await profileRepo.deleteCashierAccount(
          actorRole: UserRole.master,
          cashierUserId: freshCashier.userId,
        );
        expect(await db.authDao.getUserById(freshCashier.userId), isNull);

        // 2. Kasir bawaan melakukan 1 transaksi -> tidak boleh hard-delete
        final beras = (await db.productDao
                .searchProductsWithUnitsFts(seed.storeId, 'Beras Pandan'))
            .single;
        await checkoutRepo.processCheckout(
          CheckoutRequest(
            storeId: seed.storeId,
            cashierId: seed.cashierUserId,
            cashierRole: UserRole.kasir,
            items: [
              CartItem(product: beras.product, unit: beras.units.first, qty: 1),
            ],
            paymentMethod: PaymentMethod.tunai,
            paidAmount: 70000,
          ),
        );

        final history = await profileRepo.getCashierHistorySummary(
          actorRole: UserRole.master,
          cashierUserId: seed.cashierUserId,
        );
        expect(history.hasHistory, isTrue);
        expect(history.transactionCount, 1);

        await expectLater(
          () => profileRepo.deleteCashierAccount(
            actorRole: UserRole.master,
            cashierUserId: seed.cashierUserId,
          ),
          throwsA(isA<ProfileActionException>()),
        );
        expect(await db.authDao.getUserById(seed.cashierUserId), isNotNull);
      },
    );

    testWidgets(
      'CashiersAndLogsScreen adds cashier modal cleanly (zero dispose crash) and deletes cashier permanently or deactivates if has history',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final store = await (db.select(db.stores)
              ..where((t) => t.storeId.equals(seed.storeId)))
            .getSingle();
        final master = (await db.authDao.getUserById(seed.masterUserId))!;

        // Berikan 1 transaksi pada kasir bawaan (Siti) untuk uji dialog fallback Nonaktifkan
        final beras = (await db.productDao
                .searchProductsWithUnitsFts(seed.storeId, 'Beras Pandan'))
            .single;
        await CheckoutRepository(db).processCheckout(
          CheckoutRequest(
            storeId: seed.storeId,
            cashierId: seed.cashierUserId,
            cashierRole: UserRole.kasir,
            items: [
              CartItem(product: beras.product, unit: beras.units.first, qty: 1),
            ],
            paymentMethod: PaymentMethod.tunai,
            paidAmount: 70000,
          ),
        );

        final container = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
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
              home: const CashiersAndLogsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Tambah kasir baru via modal bottom sheet -> tutup animasi tanpa dispose error!
        await tester.tap(find.byKey(const Key('add_cashier_button')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('cashier_form_name_field')),
          'Andi Shift Sore',
        );
        await tester.enterText(
          find.byKey(const Key('cashier_form_pin_field')),
          '3456',
        );
        await tester.tap(find.byKey(const Key('cashier_form_save_button')));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Andi Shift Sore'), findsOneWidget);

        final allUsers = await db.authDao.getUsersForStore(seed.storeId);
        final andi =
            allUsers.firstWhere((u) => u.fullName == 'Andi Shift Sore');

        // 2. Hapus kasir baru (tanpa riwayat) secara permanen
        await tester.tap(find.byKey(Key('delete_cashier_${andi.userId}')));
        await tester.pumpAndSettle();
        expect(find.text('Hapus Akun Kasir?'), findsOneWidget);
        await tester.tap(find.byKey(const Key('confirm_delete_cashier_button')));
        await tester.pumpAndSettle();

        expect(find.text('Andi Shift Sore'), findsNothing);
        expect(await db.authDao.getUserById(andi.userId), isNull);

        // 3. Klik hapus pada Siti (punya riwayat) -> muncul opsi Nonaktifkan Akun
        await tester.tap(
          find.byKey(Key('delete_cashier_${seed.cashierUserId}')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Kasir Memiliki Riwayat'), findsOneWidget);
        await tester.tap(
          find.byKey(const Key('deactivate_cashier_fallback_button')),
        );
        await tester.pumpAndSettle();

        final updatedSiti = (await db.authDao.getUserById(seed.cashierUserId))!;
        expect(updatedSiti.isActive, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
