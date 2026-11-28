import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../../data/local/database_provider.dart';
import '../../catalog/providers/product_search_provider.dart';

/// Layar verifikasi Pondasi Tahap 1 — menampilkan tema Biru Solid non-gradien,
/// status database Drift lokal, seed Toko Ayuk, dan pencarian FTS5 langsung.
class FoundationHomeScreen extends ConsumerWidget {
  const FoundationHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final storeAsync = ref.watch(databaseBootstrapProvider);
    final resultsAsync = ref.watch(productSearchResultsProvider);

    return Scaffold(
      appBar: AppBar(
        title: storeAsync.when(
          data: (store) => Text('${store.storeName} · NATA POS'),
          loading: () => const Text('NATA POS'),
          error: (_, _) => const Text('NATA POS'),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: NataColors.primaryDark,
                  borderRadius: BorderRadius.circular(NataRadius.pill),
                ),
                child: Text(
                  storeAsync.value?.planType ?? 'FREE',
                  style: NataTextStyles.caption.copyWith(
                    color: NataColors.surface,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                onChanged: (value) => ref
                    .read(productSearchQueryProvider.notifier)
                    .updateQuery(value),
                decoration: const InputDecoration(
                  hintText: 'Cari produk, barcode, atau kategori (FTS5)...',
                  prefixIcon: Icon(
                    LucideIcons.search,
                    size: 20,
                    color: NataColors.textMuted,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: resultsAsync.when(
                  data: (items) {
                    if (items.isEmpty) {
                      return Center(
                        child: Text(
                          'Produk tidak ditemukan.',
                          style: NataTextStyles.body.copyWith(
                            color: NataColors.textSecondary,
                          ),
                        ),
                      );
                    }
                    return ListView.separated(
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        return _ProductFoundationCard(item: items[index]);
                      },
                    );
                  },
                  loading: () => const Center(
                    child: CircularProgressIndicator(color: NataColors.primary),
                  ),
                  error: (error, _) => Center(
                    child: Text(
                      'Gagal memuat katalog: $error',
                      style: NataTextStyles.body.copyWith(
                        color: NataColors.danger,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProductFoundationCard extends StatelessWidget {
  const _ProductFoundationCard({required this.item});

  final ProductWithUnits item;

  @override
  Widget build(BuildContext context) {
    final product = item.product;
    final isLowStock = product.stockQty <= product.minStock;
    final badgeBg = isLowStock ? NataColors.warningBg : NataColors.successBg;
    final badgeFg = isLowStock ? NataColors.warning : NataColors.success;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          product.name,
                          style: NataTextStyles.title,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: badgeBg,
                          borderRadius: BorderRadius.circular(NataRadius.pill),
                        ),
                        child: Text(
                          isLowStock ? 'Menipis' : 'Aman',
                          style: NataTextStyles.caption.copyWith(
                            color: badgeFg,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Stok: ${item.formattedStockBreakdown} · ${product.category}',
                    style: NataTextStyles.caption,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        formatRupiah(product.sellPrice),
                        style: NataTextStyles.price,
                      ),
                      if (item.units.length > 1)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: NataColors.primarySoft,
                            border: Border.all(color: NataColors.primaryBorder),
                            borderRadius: BorderRadius.circular(
                              NataRadius.pill,
                            ),
                          ),
                          child: Text(
                            '${item.units.length} Satuan',
                            style: NataTextStyles.caption.copyWith(
                              color: NataColors.primaryDark,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
