import 'dart:io';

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
import 'package:nata_pos/data/local/tables/pos_tables.dart';
import 'package:nata_pos/features/auth/domain/rbac_guard.dart';
import 'package:nata_pos/features/auth/providers/session_provider.dart';
import 'package:nata_pos/features/cloud/presentation/widgets/sync_status_badge.dart';
import 'package:nata_pos/features/cloud/providers/cloud_sync_provider.dart';
import 'package:nata_pos/features/cloud/services/cloud_auth_service.dart';
import 'package:nata_pos/features/cloud/services/cloud_sync_gateway.dart';
import 'package:nata_pos/features/cloud/services/initial_push_service.dart';
import 'package:nata_pos/features/cloud/services/outbox_sync_worker.dart';
import 'package:nata_pos/features/pos/data/checkout_repository.dart';
import 'package:nata_pos/features/pos/domain/cart_models.dart';
import 'package:nata_pos/features/profile/presentation/screens/backup_and_plan_screen.dart';

/// Simulasi server PostgreSQL Supabase untuk pengujian deterministik TC-10:
/// menerapkan persis semantik idempoten RPC `apply_stock_delta` (`ON CONFLICT DO NOTHING`)
/// serta mencatat ukuran batch `upsertRows` dan urutan FIFO.
class _InMemorySupabaseCloud implements CloudSyncGateway {
  bool simulateOffline = false;

  final Map<String, Map<String, Map<String, dynamic>>> tables = {};
  final Map<String, int> productStockById = {};
  final Set<String> appliedLogIds = {};
  final List<({String table, int count})> upsertBatches = [];
  final List<String> dispatchedOperations = [];

  @override
  bool get isAvailable => !simulateOffline;

  @override
  Future<void> upsertRows({
    required String table,
    required List<Map<String, dynamic>> rows,
    String? onConflict,
  }) async {
    if (simulateOffline) {
      throw const CloudSyncException('Koneksi internet terputus (offline).');
    }
    upsertBatches.add((table: table, count: rows.length));
    dispatchedOperations.add('UPSERT:$table:${rows.length}');

    final storeTable = tables.putIfAbsent(table, () => {});
    for (final row in rows) {
      final keyCol = onConflict ?? _defaultPkFor(table);
      final key = row[keyCol]?.toString() ?? generateUuidV4();
      storeTable[key] = Map<String, dynamic>.from(row);

      if (table == 'products' && row['stock_qty'] is int) {
        productStockById.putIfAbsent(key, () => row['stock_qty'] as int);
      }
    }
  }

  @override
  Future<int?> applyStockDelta({
    required String logId,
    required String storeId,
    required String productId,
    required String actorUserId,
    required String actorRole,
    required String actionType,
    required int stockDelta,
    required int oldValue,
    required int newValue,
    required String note,
    required String createdAt,
  }) async {
    if (simulateOffline) {
      throw const CloudSyncException('Koneksi internet terputus (offline).');
    }
    dispatchedOperations.add('DELTA:$logId:$stockDelta');

    // Persis SQL: INSERT INTO stock_price_logs ... ON CONFLICT (log_id) DO NOTHING
    final isNewLog = appliedLogIds.add(logId);
    if (isNewLog) {
      tables.putIfAbsent('stock_price_logs', () => {})[logId] = {
        'log_id': logId,
        'store_id': storeId,
        'product_id': productId,
        'actor_user_id': actorUserId,
        'actor_role': actorRole,
        'action_type': actionType,
        'stock_delta': stockDelta,
        'old_value': oldValue,
        'new_value': newValue,
        'note': note,
        'created_at': createdAt,
      };
      if (stockDelta != 0) {
        final current = productStockById[productId] ?? 0;
        productStockById[productId] = current + stockDelta;
      }
    }
    return productStockById[productId];
  }

  @override
  Future<int?> fetchProductStock({
    required String storeId,
    required String productId,
  }) async {
    if (simulateOffline) {
      throw const CloudSyncException('Offline.');
    }
    return productStockById[productId];
  }

  static String _defaultPkFor(String table) {
    return switch (table) {
      'stores' => 'store_id',
      'users' => 'user_id',
      'products' => 'product_id',
      'product_units' => 'unit_id',
      'transactions' => 'trx_id',
      'transaction_items' => 'item_id',
      'kasbon_records' => 'kasbon_id',
      'kasbon_payments' => 'payment_id',
      'stock_price_logs' => 'log_id',
      _ => 'id',
    };
  }
}

class _FakeCloudAuthAdapter implements CloudAuthAdapter {
  String? _userId;
  String? _email;
  int googleSignInCalls = 0;

  @override
  bool get isConfigured => true;

  @override
  String? get currentUserId => _userId;

  @override
  String? get currentUserEmail => _email;

  @override
  Future<CloudAuthResult> signUpWithEmail({
    required String email,
    required String password,
    Map<String, dynamic>? metadata,
  }) async {
    _userId = 'auth-uuid-001';
    _email = email;
    return CloudAuthResult.success(
      userId: _userId,
      email: _email,
      message: 'Terdaftar di Supabase.',
    );
  }

  @override
  Future<CloudAuthResult> signInWithEmail({
    required String email,
    required String password,
  }) async {
    if (password != 'secret123') {
      return CloudAuthResult.failure('Kata sandi salah.');
    }
    _userId = 'auth-uuid-001';
    _email = email;
    return CloudAuthResult.success(
      userId: _userId,
      email: _email,
      message: 'Berhasil masuk.',
    );
  }

  @override
  Future<CloudAuthResult> signInWithGoogle() async {
    googleSignInCalls++;
    return CloudAuthResult.oauthStarted();
  }

  @override
  Future<void> signOut() async {
    _userId = null;
    _email = null;
  }
}

/// Menanam dua perangkat POS independen (`D1` & `D2`) dengan UUID toko, user,
/// dan produk yang sama persis (seperti hasil sync awal Plan Pro multi-device).
Future<
    ({
      String storeId,
      String cashierAId,
      String cashierBId,
      String productId,
      String unitId,
    })> _seedTwoProDevices({
  required AppDatabase dbA,
  required AppDatabase dbB,
  required _InMemorySupabaseCloud cloud,
  required int initialStock,
}) async {
  final storeId = generateUuidV4();
  final masterId = generateUuidV4();
  final cashierAId = generateUuidV4();
  final cashierBId = generateUuidV4();
  final productId = generateUuidV4();
  final unitId = generateUuidV4();
  final nowIso = DateTime.utc(2026, 11, 29, 8, 0).toIso8601String();

  Future<void> populateDevice(AppDatabase db, String deviceCode) async {
    await db.into(db.stores).insert(
          StoresCompanion.insert(
            storeId: Value(storeId),
            storeName: 'Toko Ayuk Pro',
            planType: const Value(PlanType.pro),
            cloudAccountEmail: const Value('owner@tokoayuk.id'),
            deviceCode: Value(deviceCode),
            updatedAt: Value(nowIso),
          ),
        );
    for (final u in [
      (id: masterId, name: 'Bu Ayuk', role: UserRole.master),
      (id: cashierAId, name: 'Siti (HP 1)', role: UserRole.kasir),
      (id: cashierBId, name: 'Budi (HP 2)', role: UserRole.kasir),
    ]) {
      await db.into(db.users).insert(
            UsersCompanion.insert(
              userId: Value(u.id),
              storeId: storeId,
              fullName: u.name,
              role: u.role,
              pinHash: 'hash',
              pinSalt: 'salt',
              deviceId: Value('DEV-$deviceCode'),
              updatedAt: Value(nowIso),
            ),
          );
    }
    await db.into(db.products).insert(
          ProductsCompanion.insert(
            productId: Value(productId),
            storeId: storeId,
            barcode: const Value('8992761136017'),
            name: 'Minyak Goreng 2L',
            category: const Value('Sembako'),
            baseUnit: const Value('Botol'),
            costPrice: 28000,
            sellPrice: 34000,
            stockQty: Value(initialStock),
            minStock: const Value(5),
            updatedAt: Value(nowIso),
          ),
        );
    await db.into(db.productUnits).insert(
          ProductUnitsCompanion.insert(
            unitId: Value(unitId),
            productId: productId,
            unitName: 'Botol',
            conversionQty: 1,
            unitPrice: 34000,
            isBase: const Value(true),
            updatedAt: Value(nowIso),
          ),
        );
  }

  await populateDevice(dbA, 'D1');
  await populateDevice(dbB, 'D2');
  cloud.productStockById[productId] = initialStock;

  return (
    storeId: storeId,
    cashierAId: cashierAId,
    cashierBId: cashierBId,
    productId: productId,
    unitId: unitId,
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('TC-10 — Simulasi Stock Delta 2 Perangkat Offline & Idempotensi RPC', () {
    test(
      'two offline devices deduct -3 and -5 independently; Cloud final stock is 12 (20 - 3 - 5) with zero conflict and idempotent retries',
      () async {
        final dbA = AppDatabase.forTesting(NativeDatabase.memory());
        final dbB = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(dbA.close);
        addTearDown(dbB.close);

        final cloud = _InMemorySupabaseCloud();
        final ctx = await _seedTwoProDevices(
          dbA: dbA,
          dbB: dbB,
          cloud: cloud,
          initialStock: 20,
        );

        final tA = DateTime.utc(2026, 11, 29, 9, 10, 0);
        final tB = DateTime.utc(2026, 11, 29, 9, 10, 5);

        // --- KEDUA PERANGKAT SEDANG OFFLINE ---
        final prodA = (await dbA.productDao
                .searchProductsWithUnitsFts(ctx.storeId, 'Minyak'))
            .single;
        final prodB = (await dbB.productDao
                .searchProductsWithUnitsFts(ctx.storeId, 'Minyak'))
            .single;

        // Perangkat A (D1) menjual 3 Botol offline -> lokal 17
        final receiptA = await CheckoutRepository(dbA, clock: () => tA)
            .processCheckout(
          CheckoutRequest(
            storeId: ctx.storeId,
            cashierId: ctx.cashierAId,
            cashierRole: UserRole.kasir,
            items: [
              CartItem(product: prodA.product, unit: prodA.units.single, qty: 3),
            ],
            paymentMethod: PaymentMethod.tunai,
            paidAmount: 110000,
          ),
        );

        // Perangkat B (D2) menjual 5 Botol offline -> lokal 15
        final receiptB = await CheckoutRepository(dbB, clock: () => tB)
            .processCheckout(
          CheckoutRequest(
            storeId: ctx.storeId,
            cashierId: ctx.cashierBId,
            cashierRole: UserRole.kasir,
            items: [
              CartItem(product: prodB.product, unit: prodB.units.single, qty: 5),
            ],
            paymentMethod: PaymentMethod.tunai,
            paidAmount: 170000,
          ),
        );

        // Nomor struk anti-bentrok (D1 vs D2)
        expect(receiptA.transaction.invoiceNo, contains('-D1-'));
        expect(receiptB.transaction.invoiceNo, contains('-D2-'));
        expect(
          receiptA.transaction.invoiceNo,
          isNot(receiptB.transaction.invoiceNo),
        );

        // Stok lokal masing-masing sebelum online
        final localStockA = (await (dbA.select(dbA.products)
                  ..where((t) => t.productId.equals(ctx.productId)))
                .getSingle())
            .stockQty;
        final localStockB = (await (dbB.select(dbB.products)
                  ..where((t) => t.productId.equals(ctx.productId)))
                .getSingle())
            .stockQty;
        expect(localStockA, 17);
        expect(localStockB, 15);

        // Simpan log_id perangkat A untuk uji idempotensi pengiriman ulang
        final logA = (await dbA.select(dbA.stockPriceLogs).get()).single;

        // --- KEDUA PERANGKAT KEMBALI ONLINE -> JALANKAN OUTBOX WORKER ---
        final workerA = OutboxSyncWorker(dbA, cloud, clock: () => tA);
        final workerB = OutboxSyncWorker(dbB, cloud, clock: () => tB);

        final resA = await workerA.processPendingQueue();
        expect(resA.isFullySynced, isTrue);
        expect(cloud.productStockById[ctx.productId], 17); // 20 - 3

        final resB = await workerB.processPendingQueue();
        expect(resB.isFullySynced, isTrue);
        // HASIL KUNCI TC-10: Cloud = 12 (20 - 3 - 5), BUKAN 15 atau 17!
        expect(cloud.productStockById[ctx.productId], 12);

        // Perangkat B otomatis terekonsiliasi ke 12, Perangkat A tarik stok -> 12
        final reconciledB = (await (dbB.select(dbB.products)
                  ..where((t) => t.productId.equals(ctx.productId)))
                .getSingle())
            .stockQty;
        expect(reconciledB, 12);

        final reconciledA = await workerA.reconcileProductStockFromCloud(
          storeId: ctx.storeId,
          productId: ctx.productId,
        );
        expect(reconciledA, 12);

        // Kedua transaksi & 2 log audit tersimpan lengkap di Cloud
        expect(cloud.tables['transactions']?.length, 2);
        expect(cloud.tables['stock_price_logs']?.length, 2);

        // --- UJI IDEMPOTENSI RPC apply_stock_delta ---
        // Kirim ulang log_id yang sama persis -> stok Cloud HARUS tetap 12!
        final afterDuplicate = await cloud.applyStockDelta(
          logId: logA.logId,
          storeId: logA.storeId,
          productId: logA.productId,
          actorUserId: logA.actorUserId,
          actorRole: logA.actorRole,
          actionType: logA.actionType,
          stockDelta: logA.stockDelta,
          oldValue: logA.oldValue,
          newValue: logA.newValue,
          note: logA.note,
          createdAt: logA.createdAt,
        );
        expect(afterDuplicate, 12);
        expect(cloud.productStockById[ctx.productId], 12);
      },
    );
  });

  group('OutboxSyncWorker — FIFO & Exponential Backoff (5s, 15s, 60s, 5m)', () {
    test(
      'enforces exact backoff schedule 5s -> 15s -> 60s -> 5m and preserves FIFO order until online',
      () async {
        expect(
          OutboxSyncWorker.computeBackoff(1),
          const Duration(seconds: 5),
        );
        expect(
          OutboxSyncWorker.computeBackoff(2),
          const Duration(seconds: 15),
        );
        expect(
          OutboxSyncWorker.computeBackoff(3),
          const Duration(seconds: 60),
        );
        expect(
          OutboxSyncWorker.computeBackoff(4),
          const Duration(minutes: 5),
        );
        expect(
          OutboxSyncWorker.computeBackoff(7),
          const Duration(minutes: 5),
        );

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        await (db.update(db.stores)
              ..where((t) => t.storeId.equals(seed.storeId)))
            .write(const StoresCompanion(planType: Value(PlanType.pro)));

        var fakeNow = DateTime.utc(2026, 11, 29, 10, 0, 0);
        final cloud = _InMemorySupabaseCloud()..simulateOffline = true;
        final beras = (await db.productDao
                .searchProductsWithUnitsFts(seed.storeId, 'Beras Pandan'))
            .single;
        cloud.productStockById[beras.product.productId] = beras.product.stockQty;

        await CheckoutRepository(db, clock: () => fakeNow).processCheckout(
          CheckoutRequest(
            storeId: seed.storeId,
            cashierId: seed.masterUserId,
            cashierRole: UserRole.master,
            items: [
              CartItem(product: beras.product, unit: beras.units.first, qty: 1),
            ],
            paymentMethod: PaymentMethod.tunai,
            paidAmount: 70000,
          ),
        );

        final worker = OutboxSyncWorker(db, cloud, clock: () => fakeNow);

        // Gagal ke-1 -> backoff 5 detik
        final fail1 = await worker.processPendingQueue();
        expect(fail1.failedCount, 1);
        expect(fail1.nextRetryDelay, const Duration(seconds: 5));

        // 3 detik kemudian (belum lewat 5s) -> dilewati oleh backoff
        fakeNow = fakeNow.add(const Duration(seconds: 3));
        final skipped = await worker.processPendingQueue();
        expect(skipped.skippedByBackoffCount, 1);
        expect(skipped.processedCount, 0);

        // Lewat 5s -> gagal ke-2 -> backoff 15 detik
        fakeNow = fakeNow.add(const Duration(seconds: 3));
        final fail2 = await worker.processPendingQueue();
        expect(fail2.failedCount, 1);
        expect(fail2.nextRetryDelay, const Duration(seconds: 15));

        // Lewat 15s -> gagal ke-3 -> backoff 60 detik
        fakeNow = fakeNow.add(const Duration(seconds: 16));
        final fail3 = await worker.processPendingQueue();
        expect(fail3.nextRetryDelay, const Duration(seconds: 60));

        // Lewat 60s -> gagal ke-4 -> backoff 5 menit
        fakeNow = fakeNow.add(const Duration(seconds: 61));
        final fail4 = await worker.processPendingQueue();
        expect(fail4.nextRetryDelay, const Duration(minutes: 5));

        // Kembali online setelah 5 menit -> seluruh antrean FIFO terkirim & bersih
        cloud.simulateOffline = false;
        fakeNow = fakeNow.add(const Duration(minutes: 5, seconds: 1));
        final ok = await worker.processPendingQueue();
        expect(ok.isFullySynced, isTrue);
        expect(ok.processedCount, greaterThanOrEqualTo(2));
        expect(ok.remainingPendingCount, 0);

        // Pastikan urutan FIFO mengirim transaksi sebelum stock_price_logs
        final trxIdx = cloud.dispatchedOperations
            .indexWhere((op) => op.startsWith('UPSERT:transactions'));
        final deltaIdx =
            cloud.dispatchedOperations.indexWhere((op) => op.startsWith('DELTA:'));
        expect(trxIdx, greaterThanOrEqualTo(0));
        expect(deltaIdx, greaterThan(trxIdx));
      },
    );
  });

  group('InitialPushService — Migrasi Free ke Pro (Batch 100 Baris + Progress)',
      () {
    test(
      'pushes 235 products in exact batches [100, 100, 35], reports progress 0..1, upgrades store to PRO, and blocks Kasir',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final cloud = _InMemorySupabaseCloud();
        final pushService = InitialPushService(db, cloud, batchSize: 100);

        // Kasir diblokir melakukan migrasi Plan Pro
        await expectLater(
          () => pushService.upgradeAndPushStoreToCloud(
            storeId: seed.storeId,
            actorRole: UserRole.kasir,
            cloudEmail: 'kasir@toko.id',
          ),
          throwsA(isA<UnauthorizedRoleException>()),
        );

        // Tambah produk lokal hingga tepat 235 barang aktif
        final existingCount = (await db.select(db.products).get()).length;
        final toAdd = 235 - existingCount;
        for (var i = 0; i < toAdd; i++) {
          await db.into(db.products).insert(
                ProductsCompanion.insert(
                  storeId: seed.storeId,
                  name: 'Produk Migrasi #$i',
                  costPrice: 5000,
                  sellPrice: 7000,
                  stockQty: const Value(10),
                ),
              );
        }

        final progressHistory = <InitialPushProgress>[];
        final upgraded = await pushService.upgradeAndPushStoreToCloud(
          storeId: seed.storeId,
          actorRole: UserRole.master,
          cloudEmail: 'owner@tokoayuk.id',
          ownerAuthId: 'auth-owner-123',
          onProgress: progressHistory.add,
        );

        expect(upgraded.planType, PlanType.pro);
        expect(upgraded.cloudAccountEmail, 'owner@tokoayuk.id');

        // Verifikasi batch produk maksimal 100 baris: [100, 100, 35]
        final productBatchSizes = cloud.upsertBatches
            .where((b) => b.table == 'products')
            .map((b) => b.count)
            .toList();
        expect(productBatchSizes, equals([100, 100, 35]));

        // Semua batch lintas tabel <= 100 baris
        for (final batch in cloud.upsertBatches) {
          expect(batch.count, lessThanOrEqualTo(100));
        }

        // Progres naik mulus hingga 100% selesai
        expect(progressHistory, isNotEmpty);
        expect(progressHistory.last.isCompleted, isTrue);
        expect(progressHistory.last.fraction, 1.0);
        expect(
          progressHistory.last.pushedRows,
          progressHistory.last.totalRows,
        );
      },
    );
  });

  group('SQL Migration File, CloudAuthService, & UI Sync Integration', () {
    test('docs/supabase_migration.sql contains full DDL, RLS per store_id, and apply_stock_delta RPC',
        () {
      final sqlFile = File('docs/supabase_migration.sql');
      expect(sqlFile.existsSync(), isTrue);
      final sql = sqlFile.readAsStringSync();

      for (final keyword in [
        'CREATE TABLE IF NOT EXISTS public.stores',
        'CREATE TABLE IF NOT EXISTS public.store_members',
        'CREATE TABLE IF NOT EXISTS public.users',
        'CREATE TABLE IF NOT EXISTS public.products',
        'CREATE TABLE IF NOT EXISTS public.product_units',
        'CREATE TABLE IF NOT EXISTS public.transactions',
        'CREATE TABLE IF NOT EXISTS public.transaction_items',
        'CREATE TABLE IF NOT EXISTS public.kasbon_records',
        'customer_address TEXT',
        'CREATE TABLE IF NOT EXISTS public.kasbon_payments',
        'CREATE TABLE IF NOT EXISTS public.stock_price_logs',
        'ENABLE ROW LEVEL SECURITY',
        'public.is_store_member',
        'CREATE OR REPLACE FUNCTION public.apply_stock_delta',
        'ON CONFLICT (log_id) DO NOTHING',
      ]) {
        expect(sql, contains(keyword));
      }
    });

    test('CloudAuthService handles Email/Password signup/login and Google OAuth',
        () async {
      final adapter = _FakeCloudAuthAdapter();
      final auth = CloudAuthService(adapter: adapter);

      final signUp = await auth.signUpWithEmail(
        email: 'owner@tokoayuk.id',
        password: 'secret123',
        storeName: 'Toko Ayuk',
      );
      expect(signUp.isSuccess, isTrue);
      expect(signUp.email, 'owner@tokoayuk.id');

      final badLogin = await auth.signInWithEmail(
        email: 'owner@tokoayuk.id',
        password: 'wrong',
      );
      expect(badLogin.isSuccess, isFalse);

      final googleRes = await auth.signInWithGoogle();
      expect(googleRes.isSuccess, isTrue);
      expect(googleRes.isOAuthPending, isTrue);
      expect(adapter.googleSignInCalls, 1);
    });

    testWidgets(
      'SyncStatusBadge displays Offline (Free) vs Antre/Cloud (Pro) and BackupAndPlanScreen upgrades Free to Pro via Initial Push',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final cloud = _InMemorySupabaseCloud();
        final fakeAuth = _FakeCloudAuthAdapter();

        final store = await (db.select(db.stores)
              ..where((t) => t.storeId.equals(seed.storeId)))
            .getSingle();
        final master = await (db.select(db.users)
              ..where((t) => t.userId.equals(seed.masterUserId)))
            .getSingle();

        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            enableProCloudProvider.overrideWithValue(true),
            cloudSyncGatewayProvider.overrideWithValue(cloud),
            cloudAuthServiceProvider
                .overrideWithValue(CloudAuthService(adapter: fakeAuth)),
          ],
        );
        addTearDown(container.dispose);

        container
            .read(sessionProvider.notifier)
            .setAuthenticatedSession(store: store, user: master);

        // 1. Plan Free -> SyncStatusBadge menampilkan 'Offline'
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: Scaffold(
                appBar: AppBar(
                  title: const Text('Header'),
                  actions: const [Center(child: SyncStatusBadge())],
                ),
                body: const SizedBox.shrink(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('header_sync_status_badge')), findsOneWidget);
        expect(find.text('Offline'), findsOneWidget);

        // 2. Buka layar Backup & Paket -> Upgrade ke Plan Pro (Initial Push)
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

        final upgradeBtn = find.byKey(const Key('upgrade_to_pro_button'));
        await tester.scrollUntilVisible(
          upgradeBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(upgradeBtn);
        await tester.pumpAndSettle();
        await tester.tap(upgradeBtn);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('upgrade_pro_email_field')),
          'owner@tokoayuk.id',
        );
        await tester.enterText(
          find.byKey(const Key('upgrade_pro_password_field')),
          'secret123',
        );
        await tester.pumpAndSettle();

        final submitUpgrade = find.byKey(const Key('upgrade_pro_submit_button'));
        await tester.ensureVisible(submitUpgrade);
        await tester.tap(submitUpgrade);
        await tester.pumpAndSettle();

        // Store lokal kini PRO & kartu status sync Cloud tampil di bagian atas
        expect(container.read(sessionProvider).store?.planType, PlanType.pro);
        expect(
          container.read(cloudSyncProvider).kind,
          CloudSyncStatusKind.synced,
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('cloud_sync_status_card')),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byKey(const Key('cloud_sync_status_card')), findsOneWidget);
      },
    );
  });
}
