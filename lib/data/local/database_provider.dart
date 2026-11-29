import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/data/auth_repository.dart';
import '../../features/catalog/data/inventory_repository.dart';
import '../../features/pos/data/checkout_repository.dart';
import '../../features/pos/services/receipt_output_service.dart';
import 'app_database.dart';
import 'daos/auth_dao.dart';
import 'daos/product_dao.dart';
import 'seed/toko_ayuk_seeder.dart';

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

/// Provider [ReceiptOutputService] untuk cetak printer thermal & Share Nota WA.
final receiptOutputServiceProvider = Provider<ReceiptOutputService>((ref) {
  return ReceiptOutputService();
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
