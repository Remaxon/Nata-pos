import 'dart:convert';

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
import 'package:nata_pos/features/auth/providers/session_provider.dart';
import 'package:nata_pos/features/catalog/data/inventory_repository.dart';
import 'package:nata_pos/features/catalog/presentation/bulk_product_import_screen.dart';
import 'package:nata_pos/features/catalog/presentation/product_form_screen.dart';
import 'package:nata_pos/features/catalog/services/bulk_product_import_service.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Import Produk Massal (.xlsx / .csv) & Batch ACID', () {
    late AppDatabase db;
    late SeedResult seed;
    late InventoryRepository inventoryRepo;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      seed = await TokoAyukSeeder.seedIfEmpty(db);
      inventoryRepo = InventoryRepository(
        db,
        clock: () => DateTime.utc(2026, 12, 15, 8, 0, 0),
      );
    });

    tearDown(() async {
      await db.close();
    });

    test('Template Excel round-trip menghasilkan 2 baris valid siap impor', () {
      final bytes = BulkProductImportService.buildTemplateExcelBytes(
        defaultMinStock: 7,
      );
      expect(bytes, isNotEmpty);

      final parsed = BulkProductImportService.parseBytes(
        bytes: bytes,
        fileName: BulkProductImportService.templateFileName,
        existingActiveProducts: const [],
        defaultMinStock: 7,
      );

      expect(parsed.fatalError, isNull);
      expect(parsed.validCount, 2);
      expect(parsed.duplicateCount, 0);
      expect(parsed.invalidCount, 0);
      expect(parsed.validDrafts[0].name, 'Minyak Goreng 1L');
      expect(parsed.validDrafts[0].costPrice, 15500);
      expect(parsed.validDrafts[0].sellPrice, 18000);
      expect(parsed.validDrafts[0].stockQty, 24);
      expect(parsed.validDrafts[0].baseUnit, 'Pouch');
      expect(parsed.validDrafts[0].expiredDate, '2027-06-30');
    });

    test(
      'CSV (delimiter ; dan format Rp 15.000) memisahkan valid, duplikat DB, duplikat file, dan error format',
      () async {
        final existing = await db.productDao.getActiveProducts(seed.storeId);
        final firstExisting = existing.first;

        final csvText = [
          'Nama*;HPP;Harga Jual;Stok Awal;Satuan Dasar;Kategori;Barcode;Min. Stok;Expired',
          'Kecap Manis 275ml;Rp 12.500;15.000;30;Botol;Sembako;8991112223334;5;31/12/2027',
          '${firstExisting.name};10000;12000;5;Pcs;Sembako;;5;',
          'Kecap Manis 275ml;12500;15000;10;Botol;Sembako;8991112229999;5;',
          'A;5000;6000;3;Pcs;Umum;;5;',
          'Susu Kental;-100;12000;5;Kaleng;Minuman;;5;',
          'Sabun Mandi 80g;3.500;5.000;20;;Kebutuhan;;4;2028-01-15',
        ].join('\n');

        final parsed = BulkProductImportService.parseBytes(
          bytes: Uint8List.fromList(utf8.encode('\uFEFF$csvText')),
          fileName: 'daftar_barang.csv',
          existingActiveProducts: existing,
        );

        expect(parsed.fatalError, isNull);
        expect(parsed.validCount, 2);
        expect(parsed.duplicateCount, 2);
        expect(parsed.invalidCount, 2);

        final kecap = parsed.validDrafts.first;
        expect(kecap.name, 'Kecap Manis 275ml');
        expect(kecap.costPrice, 12500);
        expect(kecap.sellPrice, 15000);
        expect(kecap.expiredDate, '2027-12-31');

        final sabun = parsed.validDrafts[1];
        expect(sabun.baseUnit, 'Pcs');
        expect(sabun.category, 'Kebutuhan');
      },
    );

    test(
      'importProductsBatch menyimpan atomik, mencatat audit log BR-02 atas nama Kasir, & antre sync_queue saat Plan Pro',
      () async {
        // Ubah toko menjadi PRO agar antrean sync_queue juga teruji
        await (db.update(db.stores)
              ..where((t) => t.storeId.equals(seed.storeId)))
            .write(const StoresCompanion(planType: Value(PlanType.pro)));

        final result = await inventoryRepo.importProductsBatch(
          storeId: seed.storeId,
          actorUserId: seed.cashierUserId,
          actorRole: UserRole.kasir,
          drafts: const [
            BulkImportProductDraft(
              rowNumber: 2,
              name: 'Kopi Tubruk Sachet',
              costPrice: 1200,
              sellPrice: 2000,
              stockQty: 50,
              baseUnit: 'Sachet',
              category: 'Minuman',
              barcode: '8997770001112',
              minStock: 10,
            ),
            BulkImportProductDraft(
              rowNumber: 3,
              name: 'Garam Halus 250g',
              costPrice: 2000,
              sellPrice: 3000,
              stockQty: 0,
              baseUnit: 'Pcs',
              category: 'Sembako',
              minStock: 5,
            ),
          ],
        );

        expect(result.importedCount, 2);
        expect(result.skippedDuplicateCount, 0);

        final kopi = await db.productDao.findByBarcode(
          seed.storeId,
          '8997770001112',
        );
        expect(kopi, isNotNull);
        expect(kopi!.stockQty, 50);

        final kopiUnits = await db.productDao.getUnitsForProduct(
          kopi.productId,
        );
        expect(kopiUnits.length, 1);
        expect(kopiUnits.first.isBase, isTrue);
        expect(kopiUnits.first.unitName, 'Sachet');

        // Audit log BR-02 wajib tercatat untuk kopi (stok 50) oleh Kasir
        final logs = await inventoryRepo.getAuditLogsForStore(
          seed.storeId,
          productId: kopi.productId,
        );
        expect(logs.length, 1);
        expect(logs.first.actorUserId, seed.cashierUserId);
        expect(logs.first.actorRole, UserRole.kasir);
        expect(logs.first.actionType, StockActionType.restock);
        expect(logs.first.stockDelta, 50);

        // Sync queue Plan Pro terisi untuk products upsert & stock_price_logs delta
        final queued = await db.select(db.syncQueue).get();
        expect(
          queued.where((q) => q.entityType == 'products').length,
          greaterThanOrEqualTo(2),
        );
        expect(
          queued.where((q) => q.entityType == 'stock_price_logs').length,
          greaterThanOrEqualTo(1),
        );
      },
    );

    testWidgets(
      'BulkProductImportScreen menampilkan pratinjau & mengimpor baris valid ke katalog',
      (tester) async {
        final store = await (db.select(
          db.stores,
        )..where((t) => t.storeId.equals(seed.storeId))).getSingle();
        final master = (await db.authDao.getUserById(seed.masterUserId))!;

        final parsed = BulkProductImportService.parseBytes(
          bytes: BulkProductImportService.buildTemplateExcelBytes(),
          fileName: 'template_uji.xlsx',
          existingActiveProducts: const [],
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
              home: BulkProductImportScreen(initialParseResult: parsed),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('bulk_import_stat_valid')), findsOneWidget);
        expect(find.text('Impor 2 Barang Valid'), findsOneWidget);

        await tester.tap(find.byKey(const Key('bulk_import_commit_button')));
        await tester.pumpAndSettle();

        expect(find.text('Impor Barang Selesai'), findsOneWidget);
        expect(
          find.text('2 barang baru berhasil ditambahkan ke katalog.'),
          findsOneWidget,
        );

        final found = await db.productDao.findByBarcode(
          seed.storeId,
          '8990001000011',
        );
        expect(found, isNotNull);
        expect(found!.name, 'Minyak Goreng 1L');
      },
    );
  });

  group('Mode Input Beruntun — Simpan & Tambah Lagi di ProductFormScreen', () {
    testWidgets(
      'Menyimpan barang tanpa keluar form, menampilkan counter sesi, dan mempertahankan kategori & satuan terakhir',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final store = await (db.select(
          db.stores,
        )..where((t) => t.storeId.equals(seed.storeId))).getSingle();
        final master = (await db.authDao.getUserById(seed.masterUserId))!;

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
              home: const ProductFormScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Isi barang pertama dengan satuan khusus "Botol"
        await tester.enterText(
          find.byKey(const Key('product_form_name')),
          'Sirup Melon 460ml',
        );
        await tester.enterText(
          find.byKey(const Key('product_form_base_unit')),
          'Botol',
        );
        await tester.enterText(
          find.byKey(const Key('product_form_cost_price')),
          '14000',
        );
        await tester.enterText(
          find.byKey(const Key('product_form_sell_price')),
          '18000',
        );
        await tester.enterText(
          find.byKey(const Key('product_form_stock')),
          '12',
        );

        final saveMoreBtn = find.byKey(
          const Key('product_form_save_and_add_more_button'),
        );
        await tester.ensureVisible(saveMoreBtn);
        await tester.tap(saveMoreBtn);
        await tester.pumpAndSettle();

        // Tetap berada di layar ProductFormScreen!
        expect(find.byType(ProductFormScreen), findsOneWidget);
        expect(
          find.byKey(const Key('product_form_session_saved_banner')),
          findsOneWidget,
        );
        expect(
          find.textContaining('1 barang tersimpan di sesi ini'),
          findsOneWidget,
        );

        // Nama sudah bersih, namun Satuan Dasar ("Botol") tetap dipertahankan
        final nameField = tester.widget<TextFormField>(
          find.byKey(const Key('product_form_name')),
        );
        final unitField = tester.widget<TextFormField>(
          find.byKey(const Key('product_form_base_unit')),
        );
        expect(nameField.controller!.text, isEmpty);
        expect(unitField.controller!.text, 'Botol');

        // Cek produk pertama sudah tersimpan di DB
        final savedProducts = await db.productDao.searchProductsFts(
          seed.storeId,
          'Sirup Melon',
        );
        expect(savedProducts.length, 1);
        expect(savedProducts.first.baseUnit, 'Botol');
      },
    );
  });
}
