import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nata_pos/core/theme/app_theme.dart';
import 'package:nata_pos/core/utils/chunked_query.dart';
import 'package:nata_pos/data/local/app_database.dart';
import 'package:nata_pos/data/local/database_provider.dart';
import 'package:nata_pos/data/local/seed/toko_ayuk_seeder.dart';
import 'package:nata_pos/features/auth/providers/session_provider.dart';
import 'package:nata_pos/features/catalog/presentation/bulk_product_import_screen.dart';
import 'package:nata_pos/features/catalog/presentation/widgets/stock_adjustment_sheet.dart';
import 'package:nata_pos/features/catalog/providers/inventory_provider.dart';
import 'package:nata_pos/features/catalog/providers/product_search_provider.dart';
import 'package:nata_pos/features/catalog/services/bulk_product_import_service.dart';
import 'package:nata_pos/features/pos/presentation/widgets/checkout_sheet.dart';
import 'package:nata_pos/features/pos/providers/cart_provider.dart';
import 'package:nata_pos/features/profile/providers/profile_providers.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Code Review Defect Regression Suite', () {
    test('fetchInChunks splits large ID sets accurately across chunk boundaries', () async {
      expect(
        await fetchInChunks<int, int>(const [], (c) async => c),
        isEmpty,
      );

      final chunkSizes = <int>[];
      final ids = List<int>.generate(1234, (i) => i + 1);
      final out = await fetchInChunks<int, int>(
        ids,
        (chunk) async {
          chunkSizes.add(chunk.length);
          return chunk.map((x) => x * 2).toList();
        },
        chunkSize: 500,
      );

      expect(chunkSizes, [500, 500, 234]);
      expect(out.length, 1234);
      expect(out.first, 2);
      expect(out.last, 2468);
    });

    test(
      'ProductSearchQueryNotifier & InventorySearchQueryNotifier reset cleanly on shift switch',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final store = await (db.select(
          db.stores,
        )..where((t) => t.storeId.equals(seed.storeId))).getSingle();
        final master = (await db.authDao.getUserById(seed.masterUserId))!;
        final kasir = (await db.authDao.getUserById(seed.cashierUserId))!;

        final container = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        container
            .read(sessionProvider.notifier)
            .setAuthenticatedSession(store: store, user: master);
        container.read(productSearchQueryProvider.notifier).updateQuery('Beras');
        container.read(inventorySearchQueryProvider.notifier).update('Minyak');

        expect(container.read(productSearchQueryProvider), 'Beras');
        expect(container.read(inventorySearchQueryProvider), 'Minyak');

        // Ganti shift ke Kasir -> query pencarian wajib kembali kosong
        container
            .read(sessionProvider.notifier)
            .setAuthenticatedSession(store: store, user: kasir);

        expect(container.read(productSearchQueryProvider), isEmpty);
        expect(container.read(inventorySearchQueryProvider), isEmpty);
      },
    );

    testWidgets(
      'StockAdjustmentSheet switches between products with different units without DropdownButtonFormField crash',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final store = await (db.select(
          db.stores,
        )..where((t) => t.storeId.equals(seed.storeId))).getSingle();
        final master = (await db.authDao.getUserById(seed.masterUserId))!;
        final allProducts = await db.productDao.searchProductsWithUnitsFts(
          seed.storeId,
          '',
          limit: 50,
        );
        expect(allProducts.length, greaterThanOrEqualTo(2));
        final firstProduct = allProducts[0];
        final secondProduct = allProducts[1];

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
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: Center(
                    child: FilledButton(
                      onPressed: () => showStockAdjustmentSheet(
                        context: ctx,
                        products: allProducts,
                        initialProduct: firstProduct,
                        initialMode: StockAdjustmentMode.stockIn,
                      ),
                      child: const Text('Open Stock Sheet'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Stock Sheet'));
        await tester.pumpAndSettle();

        // Ubah pilihan produk dari produk pertama ke produk kedua
        await tester.tap(find.byType(DropdownButtonFormField<String>).first);
        await tester.pumpAndSettle();

        final secondLabel =
            '${secondProduct.product.name} (Stok: ${secondProduct.product.stockQty} ${secondProduct.product.baseUnit})';
        await tester.tap(find.text(secondLabel).last);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        // Simpan stok masuk +2 untuk produk kedua -> pastikan stok DB bertambah eksak
        await tester.enterText(find.byKey(const Key('stock_adjust_qty')), '2');
        await tester.pumpAndSettle();

        final submitBtn = find.byKey(const Key('stock_adjust_submit_button'));
        await tester.ensureVisible(submitBtn);
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final updated = await (db.select(db.products)
              ..where((t) => t.productId.equals(secondProduct.product.productId)))
            .getSingle();
        expect(updated.stockQty, secondProduct.product.stockQty + 2);
      },
    );

    testWidgets(
      'CheckoutSheet invalidates monthlyProfitLossProvider & activityLogsProvider automatically',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final store = await (db.select(
          db.stores,
        )..where((t) => t.storeId.equals(seed.storeId))).getSingle();
        final master = (await db.authDao.getUserById(seed.masterUserId))!;
        final minyak = (await db.productDao.searchProductsWithUnitsFts(
          seed.storeId,
          'Minyak Goreng',
        )).first;

        final container = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);
        container
            .read(sessionProvider.notifier)
            .setAuthenticatedSession(store: store, user: master);

        // Hangatkan cache laporan laba & log aktivitas sebelum checkout
        final reportBefore = await container.read(
          monthlyProfitLossProvider.future,
        );
        final logsBefore = await container.read(activityLogsProvider.future);
        expect(reportBefore!.completedCount, 0);

        // Masukkan 1 item ke keranjang & selesaikan lewat CheckoutSheet
        container.read(cartProvider.notifier).addItem(
              product: minyak.product,
              unit: minyak.baseUnitEntry!,
              qty: 1,
            );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: Center(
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

        final submitBtn = find.byKey(const Key('checkout_submit_button'));
        await tester.ensureVisible(submitBtn);
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        // Provider laporan & log aktivitas harus langsung segar tanpa refresh manual
        final reportAfter = await container.read(
          monthlyProfitLossProvider.future,
        );
        final logsAfter = await container.read(activityLogsProvider.future);
        expect(reportAfter!.completedCount, 1);
        expect(reportAfter.grossRevenue, minyak.baseUnitEntry!.unitPrice);
        expect(logsAfter.length, greaterThan(logsBefore.length));
      },
    );

    testWidgets(
      'BulkProductImportScreen renders 1.500 preview rows lazily on 360x640 without exceptions',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final rows = List<BulkImportPreviewRow>.generate(
          1500,
          (i) => BulkImportPreviewRow(
            rowNumber: i + 2,
            rawName: 'Barang Impor #${i + 1}',
            rawBarcode: '899000${i.toString().padLeft(7, '0')}',
            status: BulkImportRowStatus.valid,
            message: 'Siap diimpor',
            draft: BulkImportProductDraft(
              rowNumber: i + 2,
              name: 'Barang Impor #${i + 1}',
              costPrice: 5000,
              sellPrice: 7000,
              stockQty: 20,
              baseUnit: 'Pcs',
              category: 'Sembako',
              barcode: '899000${i.toString().padLeft(7, '0')}',
              minStock: 5,
            ),
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.light(),
              home: BulkProductImportScreen(
                initialParseResult: BulkImportParseResult(
                  fileName: 'import_1500.xlsx',
                  rows: rows,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        for (var i = 0; i < 4; i++) {
          await tester.fling(
            find.byType(Scrollable).first,
            const Offset(0, -1500),
            2500,
          );
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
      },
    );
  });
}
