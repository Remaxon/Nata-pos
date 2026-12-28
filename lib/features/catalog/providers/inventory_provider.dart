import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/local/daos/product_dao.dart';
import '../../../data/local/database_provider.dart';
import '../../auth/providers/session_provider.dart';
import '../data/inventory_repository.dart';
import 'product_search_provider.dart';

/// Filter status produk pada Tab Barang (Stok & Harga).
enum InventoryFilter {
  all('Semua'),
  lowStock('Stok Tipis'),
  expired('Expired');

  const InventoryFilter(this.label);
  final String label;
}

/// Riverpod 3.x [Notifier] untuk filter tab Barang.
class InventoryFilterNotifier extends Notifier<InventoryFilter> {
  @override
  InventoryFilter build() {
    ref.watch(sessionProvider.select((s) => s.storeId));
    return InventoryFilter.all;
  }

  void select(InventoryFilter filter) {
    state = filter;
  }
}

final inventoryFilterProvider =
    NotifierProvider<InventoryFilterNotifier, InventoryFilter>(
      InventoryFilterNotifier.new,
    );

/// Riverpod 3.x [Notifier] untuk kata kunci pencarian pada Tab Barang.
/// Otomatis dibersihkan saat ganti toko atau ganti shift.
class InventorySearchQueryNotifier extends Notifier<String> {
  @override
  String build() {
    ref.watch(sessionProvider.select((s) => (s.storeId, s.activeUserId)));
    return '';
  }

  void update(String value) => state = value;

  void clear() => state = '';
}

final inventorySearchQueryProvider =
    NotifierProvider<InventorySearchQueryNotifier, String>(
      InventorySearchQueryNotifier.new,
    );

/// Daftar produk terfilter untuk Tab Barang (`Semua`, `Stok Tipis`, `Expired` +
/// pencarian nama/barcode).
final filteredInventoryProvider = Provider<AsyncValue<List<ProductWithUnits>>>((
  ref,
) {
  final catalogAsync = ref.watch(storeCatalogProvider);
  final filter = ref.watch(inventoryFilterProvider);
  final query = ref.watch(inventorySearchQueryProvider).trim().toLowerCase();
  final now = ref.watch(clockProvider)();

  return catalogAsync.whenData((items) {
    return items.where((item) {
      final p = item.product;

      if (query.isNotEmpty) {
        final matchesName = p.name.toLowerCase().contains(query);
        final matchesBarcode = (p.barcode ?? '').toLowerCase().contains(query);
        final matchesCategory = p.category.toLowerCase().contains(query);
        if (!matchesName && !matchesBarcode && !matchesCategory) {
          return false;
        }
      }

      return switch (filter) {
        InventoryFilter.all => true,
        InventoryFilter.lowStock => p.stockQty <= p.minStock,
        InventoryFilter.expired => () {
          final status = InventoryRepository.evaluateExpiry(
            p.expiredDate,
            referenceDate: now,
          );
          return status == ExpiryStatus.expired ||
              status == ExpiryStatus.nearExpiry;
        }(),
      };
    }).toList();
  });
});
