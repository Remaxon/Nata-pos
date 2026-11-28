import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_database.dart';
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

/// Riverpod 3.x [AsyncNotifier] untuk inisialisasi awal database dan seeding
/// contoh **Toko Ayuk** apabila belum ada data toko.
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
