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
import 'package:nata_pos/features/catalog/presentation/barang_tab_screen.dart';
import 'package:nata_pos/features/catalog/presentation/product_form_screen.dart';
import 'package:nata_pos/features/catalog/presentation/widgets/stock_adjustment_sheet.dart';
import 'package:nata_pos/features/catalog/services/kulakan_formatter.dart';
import 'package:nata_pos/features/pos/data/checkout_repository.dart';
import 'package:nata_pos/features/pos/domain/cart_models.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('TC-08 — Audit Log Master & Kasir (BR-02) + Soft-Delete Produk', () {
    late AppDatabase db;
    late SeedResult seed;
    late DateTime fakeNow;
    late InventoryRepository inventoryRepo;
    late CheckoutRepository checkoutRepo;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      seed = await TokoAyukSeeder.seedIfEmpty(db);
      fakeNow = DateTime.utc(2026, 11, 29, 10, 0, 0);
      inventoryRepo = InventoryRepository(db, clock: () => fakeNow);
      checkoutRepo = CheckoutRepository(db, clock: () => fakeNow);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'records price updates, restock, and returns by BOTH Master and Kasir in stock_price_logs',
      () async {
        final minyak = (await db.productDao
                .searchProductsWithUnitsFts(seed.storeId, 'Minyak Goreng'))
            .single;
        final dusUnit = minyak.units.firstWhere((u) => u.unitName == 'Dus');

        // 1. Master mengubah harga jual Minyak Goreng: 34.000 -> 36.000
        await inventoryRepo.saveProduct(
          SaveProductInput(
            storeId: seed.storeId,
            actorUserId: seed.masterUserId,
            actorRole: UserRole.master,
            productId: minyak.product.productId,
            name: minyak.product.name,
            barcode: minyak.product.barcode,
            category: minyak.product.category,
            baseUnit: minyak.product.baseUnit,
            costPrice: minyak.product.costPrice,
            sellPrice: 36000,
            stockQty: minyak.product.stockQty,
            minStock: minyak.product.minStock,
          ),
        );

        fakeNow = fakeNow.add(const Duration(minutes: 5));

        // 2. Kasir mengubah harga jual produk yang sama: 36.000 -> 35.500
        await inventoryRepo.saveProduct(
          SaveProductInput(
            storeId: seed.storeId,
            actorUserId: seed.cashierUserId,
            actorRole: UserRole.kasir,
            productId: minyak.product.productId,
            name: minyak.product.name,
            barcode: minyak.product.barcode,
            category: minyak.product.category,
            baseUnit: minyak.product.baseUnit,
            costPrice: minyak.product.costPrice,
            sellPrice: 35500,
            stockQty: minyak.product.stockQty,
            minStock: minyak.product.minStock,
          ),
        );

        fakeNow = fakeNow.add(const Duration(minutes: 5));

        // 3. Master mencatat Stok Masuk 2 Dus (24 Botol) -> stok 24 + 24 = 48
        final afterStockIn = await inventoryRepo.recordStockIn(
          storeId: seed.storeId,
          productId: minyak.product.productId,
          qty: 2,
          conversionQty: dusUnit.conversionQty,
          unitName: dusUnit.unitName,
          actorUserId: seed.masterUserId,
          actorRole: UserRole.master,
          note: 'Kulakan dari Agen Maju',
        );
        expect(afterStockIn.stockQty, 48);

        fakeNow = fakeNow.add(const Duration(minutes: 5));

        // 4. Kasir mencatat Retur 3 Botol (Barang Rusak) -> stok 48 - 3 = 45
        final afterReturn = await inventoryRepo.recordStockReturn(
          storeId: seed.storeId,
          productId: minyak.product.productId,
          qty: 3,
          conversionQty: 1,
          unitName: 'Botol',
          reason: ReturnReason.damaged,
          actorUserId: seed.cashierUserId,
          actorRole: UserRole.kasir,
          note: 'Botol penyok bocor',
        );
        expect(afterReturn.stockQty, 45);

        // Retur melebihi stok tersedia ditolak
        await expectLater(
          () => inventoryRepo.recordStockReturn(
            storeId: seed.storeId,
            productId: minyak.product.productId,
            qty: 100,
            reason: ReturnReason.expired,
            actorUserId: seed.cashierUserId,
            actorRole: UserRole.kasir,
          ),
          throwsA(isA<InventoryValidationException>()),
        );

        // 5. Verifikasi seluruh log audit Master & Kasir lengkap di stock_price_logs
        final logs = await inventoryRepo.getAuditLogsForStore(
          seed.storeId,
          productId: minyak.product.productId,
        );

        final priceLogs = logs
            .where((l) => l.actionType == StockActionType.priceUpdate)
            .toList();
        expect(priceLogs, hasLength(2));
        expect(
          priceLogs.map((l) => (l.actorRole, l.oldValue, l.newValue)),
          containsAll([
            (UserRole.master, 34000, 36000),
            (UserRole.kasir, 36000, 35500),
          ]),
        );

        final restockLog = logs.firstWhere(
          (l) =>
              l.actionType == StockActionType.restock &&
              l.note.contains('Agen Maju'),
        );
        expect(restockLog.actorUserId, seed.masterUserId);
        expect(restockLog.actorRole, UserRole.master);
        expect(restockLog.stockDelta, 24);
        expect(restockLog.oldValue, 24);
        expect(restockLog.newValue, 48);

        final returLog =
            logs.firstWhere((l) => l.actionType == StockActionType.retur);
        expect(returLog.actorUserId, seed.cashierUserId);
        expect(returLog.actorRole, UserRole.kasir);
        expect(returLog.stockDelta, -3);
        expect(returLog.oldValue, 48);
        expect(returLog.newValue, 45);
        expect(returLog.note, contains('[Barang Rusak]'));
      },
    );

    test(
      'soft-deletes archived product (hidden from catalog & FTS5) while keeping old transaction intact',
      () async {
        final beras = (await db.productDao
                .searchProductsWithUnitsFts(seed.storeId, 'Beras Pandan'))
            .single;

        // Buat 1 transaksi COMPLETED sebelum produk diarsipkan
        final receipt = await checkoutRepo.processCheckout(
          CheckoutRequest(
            storeId: seed.storeId,
            cashierId: seed.cashierUserId,
            cashierRole: UserRole.kasir,
            items: [
              CartItem(
                product: beras.product,
                unit: beras.baseUnitEntry!,
                qty: 2,
              ),
            ],
            paymentMethod: PaymentMethod.tunai,
            paidAmount: 150000,
          ),
        );

        // Arsipkan produk (soft-delete)
        await inventoryRepo.archiveProduct(
          storeId: seed.storeId,
          productId: beras.product.productId,
        );

        // Produk masih ada di DB dengan is_archived = true, archived_at != null
        final archived = await (db.select(db.products)
              ..where((t) => t.productId.equals(beras.product.productId)))
            .getSingle();
        expect(archived.isArchived, isTrue);
        expect(archived.archivedAt, isNotNull);

        // Hilang dari katalog aktif & pencarian FTS5
        final activeIds = (await db.productDao.getActiveProducts(seed.storeId))
            .map((p) => p.productId);
        expect(activeIds, isNot(contains(beras.product.productId)));
        expect(
          await db.productDao.searchProductsFts(seed.storeId, 'pandan'),
          isEmpty,
        );

        // Riwayat transaksi lama & perhitungan laba tetap utuh 100%
        final profit =
            await checkoutRepo.calculateTransactionProfit(receipt.transaction.trxId);
        expect(profit.grossRevenue, 136000);
        expect(profit.totalHpp, 124000);
        expect(profit.netProfit, 12000);
      },
    );

    test(
      'saves new multi-unit product with expired_date, formats Kulakan WA, and bulk restocks',
      () async {
        final saved = await inventoryRepo.saveProduct(
          SaveProductInput(
            storeId: seed.storeId,
            actorUserId: seed.masterUserId,
            actorRole: UserRole.master,
            name: 'Susu Kotak 200ml',
            barcode: '8990011223344',
            category: 'Minuman',
            baseUnit: 'Kotak',
            costPrice: 4000,
            sellPrice: 5500,
            stockQty: 2,
            minStock: 6,
            expiredDate: '2026-12-10',
            extraUnits: const [
              ProductUnitDraft(
                unitName: 'Pack',
                conversionQty: 6,
                unitPrice: 31000,
              ),
              ProductUnitDraft(
                unitName: 'Dus',
                conversionQty: 24,
                unitPrice: 120000,
              ),
            ],
          ),
        );

        expect(saved.units, hasLength(3));
        expect(saved.units.map((u) => u.unitName), ['Kotak', 'Pack', 'Dus']);
        expect(
          InventoryRepository.evaluateExpiry(
            saved.product.expiredDate,
            referenceDate: DateTime(2026, 11, 29),
          ),
          ExpiryStatus.nearExpiry,
        );
        expect(
          InventoryRepository.evaluateExpiry(
            '2026-11-20',
            referenceDate: DateTime(2026, 11, 29),
          ),
          ExpiryStatus.expired,
        );

        // Format pesan WhatsApp Daftar Kulakan Supplier
        final gas = (await db.productDao
                .searchProductsWithUnitsFts(seed.storeId, 'Gas LPG'))
            .single
            .product;
        final waOrder = KulakanFormatter.formatSupplierOrder(
          storeName: 'Toko Ayuk',
          date: DateTime(2026, 11, 29),
          entries: [
            KulakanOrderEntry(product: gas, orderQty: 10), // 10 x 15.000 = 150.000
            KulakanOrderEntry(product: saved.product, orderQty: 12), // 12 x 4.000 = 48.000
          ],
        );
        expect(waOrder, contains('*DAFTAR PESANAN KULAKAN — TOKO AYUK*'));
        expect(waOrder, contains('Tanggal: 29 November 2026'));
        expect(waOrder, contains('1. Gas LPG 3kg — 10 Tabung (Est. Rp150.000)'));
        expect(
          waOrder,
          contains('2. Susu Kotak 200ml — 12 Kotak (Est. Rp48.000)'),
        );
        expect(waOrder, contains('Total Estimasi Modal: Rp198.000'));

        // Catat Stok Masuk Massal dari Daftar Kulakan
        final restockedCount = await inventoryRepo.recordBulkRestockFromKulakan(
          storeId: seed.storeId,
          actorUserId: seed.masterUserId,
          actorRole: UserRole.master,
          items: [
            KulakanRestockItem(productId: gas.productId, qtyToAdd: 10),
            KulakanRestockItem(
              productId: saved.product.productId,
              qtyToAdd: 12,
            ),
          ],
        );
        expect(restockedCount, 2);

        final updatedGas =
            await db.productDao.getProductWithUnits(gas.productId);
        final updatedSusu =
            await db.productDao.getProductWithUnits(saved.product.productId);
        expect(updatedGas!.product.stockQty, 12);
        expect(updatedSusu!.product.stockQty, 14);
      },
    );
  });

  group('Theme Contrast & Barang Tab Widget Tests', () {
    test('SegmentedButtonThemeData uses solid #1D63ED bg & #FFFFFF fg when selected',
        () {
      final theme = AppTheme.light();
      final style = theme.segmentedButtonTheme.style!;
      final selectedStates = {WidgetState.selected};
      final unselectedStates = <WidgetState>{};

      expect(
        style.backgroundColor?.resolve(selectedStates)?.toARGB32(),
        NataColors.primary.toARGB32(),
      );
      expect(
        style.foregroundColor?.resolve(selectedStates)?.toARGB32(),
        NataColors.surface.toARGB32(),
      );
      expect(
        style.backgroundColor?.resolve(unselectedStates)?.toARGB32(),
        NataColors.surface.toARGB32(),
      );
      expect(
        style.foregroundColor?.resolve(unselectedStates)?.toARGB32(),
        NataColors.textSecondary.toARGB32(),
      );
    });

    testWidgets(
      'BarangTabScreen shows low-stock alert banner, filters, and opens KulakanScreen',
      (WidgetTester tester) async {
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
              home: const Scaffold(body: BarangTabScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Gas LPG 3kg memiliki stok 2 <= minStock 5 -> muncul banner merah alert
        expect(find.byKey(const Key('low_stock_alert_banner')), findsOneWidget);
        expect(find.text('Stok Menipis · 1 Barang'), findsOneWidget);

        // Filter Stok Tipis hanya menampilkan Gas LPG 3kg
        await tester.tap(find.byKey(const Key('barang_filter_lowStock')));
        await tester.pumpAndSettle();
        expect(find.text('Gas LPG 3kg'), findsOneWidget);
        expect(find.text('Beras Pandan 5kg'), findsNothing);

        // Buka Daftar Kulakan dari tombol Lihat pada banner merah
        await tester.tap(find.byKey(const Key('open_kulakan_button')));
        await tester.pumpAndSettle();
        expect(find.text('Daftar Kulakan'), findsOneWidget);
        expect(find.byKey(const Key('kulakan_total_capital')), findsOneWidget);
        expect(find.text('Catat Stok Masuk'), findsOneWidget);
        expect(find.text('Kirim ke WhatsApp Supplier'), findsOneWidget);
      },
    );

    testWidgets(
      'StockAdjustmentSheet & ProductFormScreen hide internal system labels and show large Tambah Satuan button',
      (WidgetTester tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final store = await (db.select(db.stores)
              ..where((t) => t.storeId.equals(seed.storeId)))
            .getSingle();
        final master = (await db.authDao.getUserById(seed.masterUserId))!;
        final allItems = await db.productDao.searchProductsWithUnitsFts(
          seed.storeId,
          '',
        );

        final container = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);
        container.read(sessionProvider.notifier).setAuthenticatedSession(
              store: store,
              user: master,
            );

        // 1. Cek StockAdjustmentSheet bersih dari istilah internal
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => Center(
                    child: FilledButton(
                      onPressed: () => showStockAdjustmentSheet(
                        context: ctx,
                        products: allItems,
                      ),
                      child: const Text('Buka Stok Masuk'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Buka Stok Masuk'));
        await tester.pumpAndSettle();

        expect(find.text('Perkiraan Perubahan Stok'), findsOneWidget);
        expect(find.textContaining('stock_price_logs'), findsNothing);
        expect(find.textContaining('BR-02'), findsNothing);
        expect(find.textContaining('Audit'), findsNothing);

        // 2. Cek ProductFormScreen tanpa preview satuan bawaan & tanpa info internal
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: ProductFormScreen(existing: allItems.first),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('add_extra_unit_button')), findsOneWidget);
        expect(find.text('Tambah Satuan Bertingkat'), findsOneWidget);
        expect(find.text('Isi: 1'), findsNothing);
        expect(find.textContaining('stock_price_logs'), findsNothing);
        expect(find.textContaining('BR-02'), findsNothing);
        expect(find.textContaining('Soft-Delete'), findsNothing);
      },
    );
  });
}
