import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nata_pos/core/constants/app_constants.dart';
import 'package:nata_pos/core/services/local_media_storage_service.dart';
import 'package:nata_pos/core/theme/app_theme.dart';
import 'package:nata_pos/data/local/app_database.dart';
import 'package:nata_pos/data/local/database_provider.dart';
import 'package:nata_pos/data/local/seed/toko_ayuk_seeder.dart';
import 'package:nata_pos/features/auth/presentation/package_selection_screen.dart';
import 'package:nata_pos/features/auth/providers/session_provider.dart';
import 'package:nata_pos/features/pos/data/checkout_repository.dart';
import 'package:nata_pos/features/pos/domain/cart_models.dart';
import 'package:nata_pos/features/pos/services/receipt_output_service.dart';
import 'package:nata_pos/features/profile/presentation/screens/backup_and_plan_screen.dart';
import 'package:nata_pos/features/profile/services/local_backup_service.dart';
import 'package:nata_pos/features/profile/services/profit_loss_report_service.dart';

class _AutoReconnectPrinterAdapter implements BluetoothPrinterAdapter {
  _AutoReconnectPrinterAdapter({
    required this.expectedMac,
  });

  final String expectedMac;
  bool connected = false;
  int connectCalls = 0;
  int writeCalls = 0;
  String? lastMac;

  @override
  Future<bool> isBluetoothEnabled() async => true;

  @override
  Future<bool> isConnected() async => connected;

  @override
  Future<bool> connect(String macAddress) async {
    connectCalls++;
    lastMac = macAddress;
    if (macAddress == expectedMac) {
      connected = true;
      return true;
    }
    return false;
  }

  @override
  Future<bool> writeBytes(List<int> bytes) async {
    writeCalls++;
    return connected && bytes.isNotEmpty;
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('P0.1 — Feature Flag offlineOnly & Gating Plan Pro + Demo', () {
    test('defaults to offlineOnly = true for v1.0 release', () {
      expect(NataFeatureFlags.enableProCloud, isFalse);
      expect(NataFeatureFlags.offlineOnly, isTrue);
    });

    testWidgets(
      'PackageSelectionScreen locks Plan Pro (Segera Hadir) and hides Demo button in release config',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              enableProCloudProvider.overrideWithValue(false),
              enableDemoModeProvider.overrideWithValue(false),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const PackageSelectionScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('SEGERA HADIR'), findsOneWidget);
        final proCta = tester.widget<FilledButton>(
          find.byKey(const Key('package_pro_cta_button')),
        );
        expect(proCta.onPressed, isNull);
        expect(
          find.byKey(const Key('load_demo_toko_ayuk_button')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'BackupAndPlanScreen locks Plan Pro upgrade and exposes Reset Toko button in offlineOnly mode',
      (tester) async {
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
            enableProCloudProvider.overrideWithValue(false),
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
              home: const BackupAndPlanScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('upgrade_to_pro_button')), findsNothing);
        await tester.scrollUntilVisible(
          find.byKey(const Key('plan_pro_coming_soon_button')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        final comingSoonBtn = tester.widget<OutlinedButton>(
          find.byKey(const Key('plan_pro_coming_soon_button')),
        );
        expect(comingSoonBtn.onPressed, isNull);

        await tester.scrollUntilVisible(
          find.byKey(const Key('reset_local_store_button')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.byKey(const Key('reset_local_store_button')),
          findsOneWidget,
        );
      },
    );

    test('LocalBackupService.resetLocalStore verifies Master PIN and wipes local tables',
        () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final seed = await TokoAyukSeeder.seedIfEmpty(db);
      final backupService = LocalBackupService(db);

      await expectLater(
        () => backupService.resetLocalStore(
          actorUserId: seed.masterUserId,
          actorRole: UserRole.master,
          masterPin: '9999',
        ),
        throwsA(isA<BackupException>()),
      );

      await backupService.resetLocalStore(
        actorUserId: seed.masterUserId,
        actorRole: UserRole.master,
        masterPin: TokoAyukSeeder.defaultMasterPin,
      );

      expect(await db.select(db.stores).get(), isEmpty);
      expect(await db.select(db.users).get(), isEmpty);
      expect(await db.select(db.products).get(), isEmpty);
    });
  });

  group('P0.2 — Bundled Offline Fonts & Runtime Fetching Disabled', () {
    test('all required PlusJakartaSans & JetBrainsMono TTF files exist and runtime fetching is off',
        () {
      AppTheme.light();
      expect(GoogleFonts.config.allowRuntimeFetching, isFalse);

      const expectedFonts = [
        'assets/google_fonts/PlusJakartaSans-Regular.ttf',
        'assets/google_fonts/PlusJakartaSans-Medium.ttf',
        'assets/google_fonts/PlusJakartaSans-SemiBold.ttf',
        'assets/google_fonts/PlusJakartaSans-Bold.ttf',
        'assets/google_fonts/PlusJakartaSans-ExtraBold.ttf',
        'assets/google_fonts/JetBrainsMono-Regular.ttf',
        'assets/google_fonts/JetBrainsMono-Medium.ttf',
        'assets/google_fonts/JetBrainsMono-Bold.ttf',
      ];
      for (final path in expectedFonts) {
        final f = File(path);
        expect(f.existsSync(), isTrue, reason: 'Missing bundled font: $path');
        expect(f.lengthSync(), greaterThan(10000));
      }
    });
  });

  group('P0.3 — LocalMediaStorageService Permanent Logo & QRIS Copy', () {
    test('copies picked image from temp cache to permanent docs folder and safely cleans old copy',
        () async {
      final tempRoot = await Directory.systemTemp.createTemp('nata_media_test_');
      addTearDown(() async {
        if (await tempRoot.exists()) {
          await tempRoot.delete(recursive: true);
        }
      });

      final fakeCacheDir =
          await Directory('${tempRoot.path}${Platform.pathSeparator}cache')
              .create();
      final fakeDocsDir =
          await Directory('${tempRoot.path}${Platform.pathSeparator}docs')
              .create();

      final pickedFile = File(
        '${fakeCacheDir.path}${Platform.pathSeparator}qris_temp.png',
      );
      await pickedFile.writeAsBytes([137, 80, 78, 71, 1, 2, 3, 4]);

      var tick = 1000;
      final service = LocalMediaStorageService(
        documentsDirectoryProvider: () async => fakeDocsDir,
        clock: () => DateTime.fromMillisecondsSinceEpoch(tick += 1000, isUtc: true),
      );

      final persisted1 = await service.persistStoreImage(
        storeId: 'store-123',
        kind: StoreImageKind.qris,
        sourcePath: pickedFile.path,
      );
      expect(persisted1, contains('nata_media'));
      expect(File(persisted1).existsSync(), isTrue);

      // Hapus file cache sumber -> file permanen tetap utuh!
      await pickedFile.delete();
      expect(File(persisted1).existsSync(), isTrue);

      // Persist ulang file yang sudah dikelola tidak menduplikasi
      final samePath = await service.persistStoreImage(
        storeId: 'store-123',
        kind: StoreImageKind.qris,
        sourcePath: persisted1,
      );
      expect(samePath, persisted1);

      // Ganti dengan gambar baru dari bytes -> hapus gambar lama aman
      final persisted2 = await service.persistStoreImage(
        storeId: 'store-123',
        kind: StoreImageKind.qris,
        bytes: Uint8List.fromList([137, 80, 78, 71, 9, 9, 9]),
        originalFileName: 'qris_baru.jpg',
      );
      expect(persisted2, endsWith('.jpg'));
      expect(File(persisted2).existsSync(), isTrue);

      await service.deleteManagedImageIfUnused(persisted1, keepPath: persisted2);
      expect(File(persisted1).existsSync(), isFalse);
      expect(File(persisted2).existsSync(), isTrue);
    });
  });

  group('P0.5 — ReceiptOutputService Auto-Reconnect Saved Printer', () {
    test('automatically reconnects to saved printer MAC and prints receipt',
        () async {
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

      const savedMac = 'AA:BB:CC:11:22:33';
      final fakeAdapter = _AutoReconnectPrinterAdapter(expectedMac: savedMac);
      final service = ReceiptOutputService(
        printerAdapter: fakeAdapter,
        savedPrinterMacLoader: () async => savedMac,
      );

      final result = await service.printThermalReceipt(receipt);
      expect(result.isSuccess, isTrue);
      expect(fakeAdapter.connectCalls, 1);
      expect(fakeAdapter.lastMac, savedMac);
      expect(fakeAdapter.writeCalls, 1);
    });
  });

  group('P0.6 — PDF Generator maxPages handles high-volume monthly reports', () {
    test('builds PDF with 700 transactions (>20 pages) without TooManyPagesException',
        () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final service = ProfitLossReportService(db);

      final manyRows = List<ReportTransactionRow>.generate(
        700,
        (i) => ReportTransactionRow(
          invoiceNo: 'NATA-D1-2611${(i % 28 + 1).toString().padLeft(2, '0')}-${(i + 1).toString().padLeft(4, '0')}',
          trxDate: DateTime.utc(2026, 11, (i % 28) + 1, 10, 0).toIso8601String(),
          cashierName: 'Kasir 1',
          paymentMethod: PaymentMethod.tunai,
          status: TransactionStatus.completed,
          subtotal: 25000,
          discount: 0,
          totalAmount: 25000,
          hpp: 20000,
          profit: 5000,
        ),
      );

      final report = MonthlyProfitLossReport(
        storeName: 'Toko Ramai',
        year: 2026,
        month: 11,
        periodLabel: 'November 2026',
        grossRevenue: 700 * 25000,
        totalDiscount: 0,
        totalHpp: 700 * 20000,
        netProfit: 700 * 5000,
        uncollectedReceivables: 0,
        completedCount: 700,
        voidedCount: 0,
        weeklyProfits: const [
          WeeklyProfitBucket(
            weekNumber: 1,
            label: 'Mgg 1',
            dayRangeLabel: 'Tgl 1-7',
            revenue: 4375000,
            discount: 0,
            hpp: 3500000,
            profit: 875000,
          ),
          WeeklyProfitBucket(
            weekNumber: 2,
            label: 'Mgg 2',
            dayRangeLabel: 'Tgl 8-14',
            revenue: 4375000,
            discount: 0,
            hpp: 3500000,
            profit: 875000,
          ),
          WeeklyProfitBucket(
            weekNumber: 3,
            label: 'Mgg 3',
            dayRangeLabel: 'Tgl 15-21',
            revenue: 4375000,
            discount: 0,
            hpp: 3500000,
            profit: 875000,
          ),
          WeeklyProfitBucket(
            weekNumber: 4,
            label: 'Mgg 4',
            dayRangeLabel: 'Tgl 22-30',
            revenue: 4375000,
            discount: 0,
            hpp: 3500000,
            profit: 875000,
          ),
        ],
        transactions: manyRows,
        stocks: const [],
        unpaidKasbons: const [],
      );

      final pdfBytes = await service.buildPdfBytes(report);
      expect(pdfBytes.length, greaterThan(5000));
      expect(ascii.decode(pdfBytes.sublist(0, 4)), '%PDF');
    });
  });
}
