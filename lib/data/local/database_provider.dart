import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/services/local_media_storage_service.dart';
import '../../features/auth/data/auth_repository.dart';
import '../../features/catalog/data/inventory_repository.dart';
import '../../features/cloud/services/cloud_auth_service.dart';
import '../../features/cloud/services/cloud_sync_gateway.dart';
import '../../features/cloud/services/initial_push_service.dart';
import '../../features/cloud/services/outbox_sync_worker.dart';
import '../../features/pos/data/checkout_repository.dart';
import '../../features/pos/services/receipt_output_service.dart';
import '../../features/profile/data/profile_repository.dart';
import '../../features/profile/services/bluetooth_device_service.dart';
import '../../features/profile/services/local_backup_service.dart';
import '../../features/profile/services/profit_loss_report_service.dart';
import '../../features/transactions/data/transaction_repository.dart';
import 'app_database.dart';
import 'daos/auth_dao.dart';
import 'daos/product_dao.dart';
import 'seed/toko_ayuk_seeder.dart';

/// Feature flag apakah jalur Plan Pro Cloud aktif (`false` pada rilis Offline v1.0).
final enableProCloudProvider = Provider<bool>(
  (ref) => NataFeatureFlags.enableProCloud,
);

/// `true` ketika aplikasi berjalan pada mode rilis Offline-First (Plan Pro dikunci).
final offlineOnlyProvider = Provider<bool>(
  (ref) => !ref.watch(enableProCloudProvider),
);

/// Menampilkan tombol Demo Toko Ayuk hanya di mode debug atau saat flag demo aktif.
final enableDemoModeProvider = Provider<bool>(
  (ref) => kDebugMode || NataFeatureFlags.enableDemoModeFlag,
);

/// Provider singleton [AppDatabase] lokal (dapat di-override di unit test).
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

/// Provider [ProductDao] untuk operasi katalog, FTS5, dan multi-satuan.
final productDaoProvider = Provider<ProductDao>((ref) {
  return ref.watch(appDatabaseProvider).productDao;
});

/// Provider [AuthDao] untuk pengecekan sesi, pengguna, dan lockout PIN.
final authDaoProvider = Provider<AuthDao>((ref) {
  return ref.watch(appDatabaseProvider).authDao;
});

/// Provider sumber waktu (dapat di-override di unit test untuk lockout 30 detik).
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Durasi minimum tampilan Splash Screen (dapat di-override `Duration.zero` di test).
final splashDelayProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 650),
);

/// Provider [AuthRepository] untuk seluruh logika autentikasi & RBAC lokal.
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(clockProvider),
  );
});

/// Provider [CheckoutRepository] untuk transaksi checkout ACID & quick product.
final checkoutRepositoryProvider = Provider<CheckoutRepository>((ref) {
  return CheckoutRepository(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(clockProvider),
  );
});

/// Provider [InventoryRepository] untuk CRUD barang, multi-satuan, stok/retur,
/// Daftar Kulakan, soft-delete arsip, dan audit log Master+Kasir (BR-02).
final inventoryRepositoryProvider = Provider<InventoryRepository>((ref) {
  return InventoryRepository(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(clockProvider),
  );
});

/// Provider [TransactionRepository] untuk Riwayat Transaksi, Void Master ACID,
/// Buku Kasbon, dan pencatatan cicilan Kasbon.
final transactionRepositoryProvider = Provider<TransactionRepository>((ref) {
  return TransactionRepository(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(clockProvider),
  );
});

/// Provider [ReceiptOutputService] untuk cetak printer thermal (dengan
/// auto-reconnect MAC printer tersimpan) & Share Nota WA.
final receiptOutputServiceProvider = Provider<ReceiptOutputService>((ref) {
  final authDao = ref.watch(authDaoProvider);
  return ReceiptOutputService(
    savedPrinterMacLoader: () => authDao.getSetting(LocalSettingKeys.printerMac),
  );
});

/// Provider [ProfileRepository] untuk Profil Toko, PIN Master, Kasir, & Log Aktivitas.
final profileRepositoryProvider = Provider<ProfileRepository>((ref) {
  return ProfileRepository(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(clockProvider),
  );
});

/// Provider [BluetoothDeviceService] untuk pairing Bluetooth & Test Print ESC/POS.
final bluetoothDeviceServiceProvider = Provider<BluetoothDeviceService>((ref) {
  return BluetoothDeviceService(ref.watch(appDatabaseProvider));
});

/// Provider [ProfitLossReportService] untuk Laporan Laba/Rugi Akrual, PDF, & Excel 3 Sheet.
final profitLossReportServiceProvider =
    Provider<ProfitLossReportService>((ref) {
  return ProfitLossReportService(ref.watch(appDatabaseProvider));
});

/// Provider [LocalMediaStorageService] untuk menyalin Logo & QRIS ke direktori permanen.
final localMediaStorageServiceProvider =
    Provider<LocalMediaStorageService>((ref) {
  return LocalMediaStorageService(clock: ref.watch(clockProvider));
});

/// Provider [LocalBackupService] untuk Ekspor & Impor Backup Lokal JSON (Plan Free).
final localBackupServiceProvider = Provider<LocalBackupService>((ref) {
  return LocalBackupService(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(clockProvider),
  );
});

/// Provider [CloudAuthService] untuk Supabase Auth (Email/Password & Google Sign-In).
final cloudAuthServiceProvider = Provider<CloudAuthService>((ref) {
  return CloudAuthService();
});

/// Provider [CloudSyncGateway] untuk PostgREST Upsert & RPC `apply_stock_delta`.
final cloudSyncGatewayProvider = Provider<CloudSyncGateway>((ref) {
  return const SupabaseCloudSyncGateway();
});

/// Provider [OutboxSyncWorker] (FIFO + exponential backoff 5s/15s/60s/5m).
final outboxSyncWorkerProvider = Provider<OutboxSyncWorker>((ref) {
  return OutboxSyncWorker(
    ref.watch(appDatabaseProvider),
    ref.watch(cloudSyncGatewayProvider),
    clock: ref.watch(clockProvider),
  );
});

/// Provider [InitialPushService] migrasi Plan Free -> Plan Pro (batch 100 baris).
final initialPushServiceProvider = Provider<InitialPushService>((ref) {
  return InitialPushService(
    ref.watch(appDatabaseProvider),
    ref.watch(cloudSyncGatewayProvider),
    clock: ref.watch(clockProvider),
  );
});

/// Riverpod 3.x [AsyncNotifier] utilitas seeding contoh **Toko Ayuk** apabila
/// dibutuhkan langsung oleh modul pengujian.
class DatabaseBootstrapNotifier extends AsyncNotifier<Store> {
  @override
  Future<Store> build() async {
    final db = ref.watch(appDatabaseProvider);
    final result = await TokoAyukSeeder.seedIfEmpty(db);
    return (db.select(db.stores)
          ..where((t) => t.storeId.equals(result.storeId)))
        .getSingle();
  }
}

final databaseBootstrapProvider =
    AsyncNotifierProvider<DatabaseBootstrapNotifier, Store>(
  DatabaseBootstrapNotifier.new,
);
