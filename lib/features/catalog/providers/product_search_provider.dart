import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/local/daos/product_dao.dart';
import '../../../data/local/database_provider.dart';

/// Riverpod 3.x [Notifier] untuk menyimpan kata kunci pencarian FTS5.
class ProductSearchQueryNotifier extends Notifier<String> {
  @override
  String build() => '';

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

/// Riverpod 3.x [AsyncNotifier] yang mengeksekusi query FTS5 (`products_fts`)
/// secara reaktif setiap kali kata kunci atau bootstrap toko berubah.
class ProductSearchResultsNotifier
    extends AsyncNotifier<List<ProductWithUnits>> {
  @override
  Future<List<ProductWithUnits>> build() async {
    final store = await ref.watch(databaseBootstrapProvider.future);
    final query = ref.watch(productSearchQueryProvider);
    final dao = ref.watch(productDaoProvider);
    return dao.searchProductsWithUnitsFts(store.storeId, query);
  }
}

final productSearchResultsProvider =
    AsyncNotifierProvider<ProductSearchResultsNotifier, List<ProductWithUnits>>(
  ProductSearchResultsNotifier.new,
);
