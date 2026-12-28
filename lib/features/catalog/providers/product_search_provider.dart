import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/local/daos/product_dao.dart';
import '../../../data/local/database_provider.dart';
import '../../auth/providers/session_provider.dart';

/// Riverpod 3.x [Notifier] untuk menyimpan kata kunci pencarian FTS5.
/// Otomatis dibersihkan saat ganti toko atau ganti shift agar tidak tertinggal.
class ProductSearchQueryNotifier extends Notifier<String> {
  @override
  String build() {
    ref.watch(sessionProvider.select((s) => (s.storeId, s.activeUserId)));
    return '';
  }

  void updateQuery(String value) {
    state = value;
  }

  void clear() {
    state = '';
  }
}

final productSearchQueryProvider =
    NotifierProvider<ProductSearchQueryNotifier, String>(
      ProductSearchQueryNotifier.new,
    );

/// Riverpod 3.x [Notifier] untuk filter kategori aktif di layar Kasir.
class ProductCategoryFilterNotifier extends Notifier<String> {
  @override
  String build() {
    ref.watch(sessionProvider.select((s) => s.storeId));
    return 'Semua';
  }

  void selectCategory(String category) {
    state = category;
  }
}

final productCategoryFilterProvider =
    NotifierProvider<ProductCategoryFilterNotifier, String>(
      ProductCategoryFilterNotifier.new,
    );

/// Riverpod 3.x [AsyncNotifier] yang mengeksekusi query FTS5 (`products_fts`)
/// secara reaktif untuk toko yang sedang aktif di [sessionProvider].
class ProductSearchResultsNotifier
    extends AsyncNotifier<List<ProductWithUnits>> {
  @override
  Future<List<ProductWithUnits>> build() async {
    final storeId = ref.watch(sessionProvider.select((s) => s.storeId));
    if (storeId == null) return const [];
    final query = ref.watch(productSearchQueryProvider);
    final dao = ref.watch(productDaoProvider);
    return dao.searchProductsWithUnitsFts(storeId, query);
  }
}

final productSearchResultsProvider =
    AsyncNotifierProvider<ProductSearchResultsNotifier, List<ProductWithUnits>>(
      ProductSearchResultsNotifier.new,
    );

/// Riverpod 3.x [AsyncNotifier] daftar seluruh katalog aktif (beserta multi-satuan)
/// untuk grid Kasir & daftar kategori.
class StoreCatalogNotifier extends AsyncNotifier<List<ProductWithUnits>> {
  @override
  Future<List<ProductWithUnits>> build() async {
    final storeId = ref.watch(sessionProvider.select((s) => s.storeId));
    if (storeId == null) return const [];
    final dao = ref.watch(productDaoProvider);
    return dao.searchProductsWithUnitsFts(storeId, '', limit: 500);
  }
}

final storeCatalogProvider =
    AsyncNotifierProvider<StoreCatalogNotifier, List<ProductWithUnits>>(
      StoreCatalogNotifier.new,
    );
