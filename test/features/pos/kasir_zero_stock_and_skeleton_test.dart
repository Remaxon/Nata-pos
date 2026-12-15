import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nata_pos/core/constants/app_constants.dart';
import 'package:nata_pos/core/theme/app_theme.dart';
import 'package:nata_pos/core/widgets/nata_skeleton.dart';
import 'package:nata_pos/data/local/app_database.dart';
import 'package:nata_pos/data/local/daos/product_dao.dart';
import 'package:nata_pos/data/local/database_provider.dart';
import 'package:nata_pos/data/local/seed/toko_ayuk_seeder.dart';
import 'package:nata_pos/features/auth/providers/session_provider.dart';
import 'package:nata_pos/features/catalog/data/inventory_repository.dart';
import 'package:nata_pos/features/catalog/providers/product_search_provider.dart';
import 'package:nata_pos/features/pos/presentation/kasir_tab_screen.dart';

class _NeverCompletingCatalogNotifier extends StoreCatalogNotifier {
  @override
  Future<List<ProductWithUnits>> build() => Completer<List<ProductWithUnits>>().future;
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Quick Button Stok 0 di Kasir (Hilang di Grid, Muncul di Search & Kembali Saat Restock)', () {
    testWidgets(
      'Barang stok 0 hilang dari Grid Kasir, tetap tampil badge Habis di Search Bar, dan muncul lagi setelah restock',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final store = await (db.select(
          db.stores,
        )..where((t) => t.storeId.equals(seed.storeId))).getSingle();
        final master = (await db.authDao.getUserById(seed.masterUserId))!;

        // Nol-kan stok "Minyak Goreng 2L"
        final minyak = (await db.productDao.searchProductsFts(
          seed.storeId,
          'Minyak Goreng',
        )).first;
        await (db.update(db.products)
              ..where((t) => t.productId.equals(minyak.productId)))
            .write(const ProductsCompanion(stockQty: Value(0)));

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
              home: const Scaffold(body: KasirTabScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Produk stok 0 TIDAK muncul di Grid Quick Button Kasir
        expect(
          find.byKey(Key('product_card_${minyak.name}')),
          findsNothing,
        );

        // 2. Saat dicari di Search Bar Kasir, tetap muncul dengan badge "Habis"
        await tester.enterText(
          find.byKey(const Key('kasir_search_field')),
          'Minyak',
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(Key('search_out_of_stock_badge_${minyak.name}')),
          findsOneWidget,
        );

        // Bersihkan pencarian
        await tester.enterText(find.byKey(const Key('kasir_search_field')), '');
        await tester.pumpAndSettle();

        // 3. Isi stok kembali (> 0) via InventoryRepository -> otomatis muncul lagi di Grid Kasir
        await InventoryRepository(db).recordStockIn(
          storeId: seed.storeId,
          productId: minyak.productId,
          qty: 10,
          actorUserId: seed.masterUserId,
          actorRole: UserRole.master,
        );
        container.invalidate(storeCatalogProvider);
        await tester.pumpAndSettle();

        final restoredCard = find.byKey(Key('product_card_${minyak.name}'));
        await tester.scrollUntilVisible(
          restoredCard,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(restoredCard, findsOneWidget);
      },
    );

    testWidgets(
      'Menampilkan empty state khusus bila seluruh barang sedang stok 0',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final store = await (db.select(
          db.stores,
        )..where((t) => t.storeId.equals(seed.storeId))).getSingle();
        final master = (await db.authDao.getUserById(seed.masterUserId))!;

        // Nol-kan seluruh stok barang toko
        await (db.update(db.products)
              ..where((t) => t.storeId.equals(seed.storeId)))
            .write(const ProductsCompanion(stockQty: Value(0)));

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
              home: const Scaffold(body: KasirTabScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Semua barang sedang habis stok'), findsOneWidget);
        expect(
          find.textContaining('Pengaturan barang tetap tersimpan di Tab Barang'),
          findsOneWidget,
        );
      },
    );
  });

  group('Skeleton Loading Datar (Zero Gradient)', () {
    testWidgets(
      'KasirTabScreen menampilkan KasirGridSkeleton saat katalog masih memuat',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final store = await (db.select(
          db.stores,
        )..where((t) => t.storeId.equals(seed.storeId))).getSingle();
        final master = (await db.authDao.getUserById(seed.masterUserId))!;

        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            storeCatalogProvider.overrideWith(_NeverCompletingCatalogNotifier.new),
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
              home: const Scaffold(body: KasirTabScreen()),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.byKey(const Key('kasir_grid_skeleton')), findsOneWidget);
        expect(find.byType(KasirGridSkeleton), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'InventoryListSkeleton & TransactionListSkeleton merender rapi tanpa overflow di 360x640',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: InventoryListSkeleton()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const Key('inventory_list_skeleton')), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: TransactionListSkeleton()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.byKey(const Key('transaction_list_skeleton')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
