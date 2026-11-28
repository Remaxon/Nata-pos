import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../catalog/providers/product_search_provider.dart';

/// Tab 2 — Barang (Placeholder Tahap 2 yang menampilkan ringkasan stok live
/// dan alert stok menipis, siap dikembangkan penuh pada Tahap 4).
class BarangTabScreen extends ConsumerWidget {
  const BarangTabScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final productsAsync = ref.watch(productSearchResultsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Stok & Harga'),
      ),
      body: SafeArea(
        child: productsAsync.when(
          loading: () => const Center(
            child: CircularProgressIndicator(color: NataColors.primary),
          ),
          error: (error, _) => Center(
            child: Text(
              'Gagal memuat barang: $error',
              style: NataTextStyles.body.copyWith(color: NataColors.danger),
            ),
          ),
          data: (items) {
            final lowStockCount = items
                .where((e) => e.product.stockQty <= e.product.minStock)
                .length;

            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (lowStockCount > 0) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: NataColors.dangerBg,
                      borderRadius: BorderRadius.circular(NataRadius.button),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          LucideIcons.triangleAlert,
                          color: NataColors.danger,
                          size: 20,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Stok Menipis · $lowStockCount Barang perlu kulakan.',
                            style: NataTextStyles.body.copyWith(
                              color: NataColors.danger,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                if (items.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        children: [
                          const Icon(
                            LucideIcons.package,
                            size: 36,
                            color: NataColors.textMuted,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Belum ada data barang',
                            style: NataTextStyles.title,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Form Tambah/Edit Barang, Multi-Satuan, Retur, & Daftar Kulakan akan aktif pada Tahap 4.',
                            textAlign: TextAlign.center,
                            style: NataTextStyles.caption,
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  for (final item in items) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.product.name,
                                    style: NataTextStyles.title,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Stok: ${item.formattedStockBreakdown} · Modal ${formatRupiah(item.product.costPrice)}',
                                    style: NataTextStyles.caption,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Jual: ${formatRupiah(item.product.sellPrice)}',
                                    style: NataTextStyles.price,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            _StockStatusBadge(
                              stockQty: item.product.stockQty,
                              minStock: item.product.minStock,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _StockStatusBadge extends StatelessWidget {
  const _StockStatusBadge({
    required this.stockQty,
    required this.minStock,
  });

  final int stockQty;
  final int minStock;

  @override
  Widget build(BuildContext context) {
    final (label, bg, fg) = stockQty <= 0
        ? ('Habis', NataColors.dangerBg, NataColors.danger)
        : (stockQty <= minStock
            ? ('Menipis', NataColors.warningBg, NataColors.warning)
            : ('Aman', NataColors.successBg, NataColors.success));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(NataRadius.pill),
      ),
      child: Text(
        label,
        style: NataTextStyles.caption.copyWith(color: fg),
      ),
    );
  }
}
