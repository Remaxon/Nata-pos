import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../auth/providers/session_provider.dart';
import '../../catalog/providers/product_search_provider.dart';

/// Tab 1 — Kasir (siap dites di HP, dilengkapi tombol Ganti Shift di pojok kanan
/// atas, pencarian FTS5 langsung, dan responsif Split View pada Tablet >= 600dp).
class KasirTabScreen extends ConsumerWidget {
  const KasirTabScreen({super.key});

  Future<void> _confirmSwitchShift(BuildContext context, WidgetRef ref) async {
    final userName = ref.read(sessionProvider).activeUserName ?? 'Pengguna';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ganti Shift?'),
        content: Text(
          'Keluar dari sesi $userName dan kembali ke layar Login PIN?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            key: const Key('confirm_ganti_shift_button'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Ganti Shift'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      ref.read(sessionProvider.notifier).switchShift();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final resultsAsync = ref.watch(productSearchResultsProvider);
    final isMaster = session.isMaster;

    return SafeArea(
      child: Column(
        children: [
          // Header Biru Solid #1D63ED + Tombol Ganti Shift di Pojok Kanan Atas
          Container(
            width: double.infinity,
            color: NataColors.primary,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Kasir · ${session.store?.storeName ?? 'NATA POS'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NataTextStyles.headline.copyWith(
                              color: NataColors.surface,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${session.activeUserName ?? '-'} (${isMaster ? 'Master' : 'Kasir'})',
                            style: NataTextStyles.caption.copyWith(
                              color: NataColors.primarySoft,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Tombol Ganti Shift di pojok kanan atas layar Kasir (min 48dp)
                    FilledButton.icon(
                      key: const Key('ganti_shift_button'),
                      style: FilledButton.styleFrom(
                        backgroundColor: NataColors.surface,
                        foregroundColor: NataColors.primaryDark,
                        minimumSize: const Size(48, 48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                      ),
                      onPressed: () => _confirmSwitchShift(context, ref),
                      icon: const Icon(LucideIcons.arrowLeftRight, size: 16),
                      label: const Text('Ganti Shift'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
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
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isSplitView =
                    constraints.maxWidth >= NataConstants.tabletBreakpoint;

                final catalogPane = resultsAsync.when(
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
                  data: (items) {
                    if (items.isEmpty) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                LucideIcons.packageOpen,
                                size: 42,
                                color: NataColors.textMuted,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Belum ada produk yang cocok',
                                style: NataTextStyles.title,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Produk dapat ditambahkan pada modul Barang & Kasir di Tahap 3–4.',
                                textAlign: TextAlign.center,
                                style: NataTextStyles.caption,
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    final crossAxisCount =
                        constraints.maxWidth >= 900 ? 3 : 2;
                    return GridView.builder(
                      padding: const EdgeInsets.all(16),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: crossAxisCount,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                        childAspectRatio: 0.96,
                      ),
                      itemCount: items.length,
                      itemBuilder: (context, index) =>
                          _KasirProductTile(item: items[index]),
                    );
                  },
                );

                if (!isSplitView) {
                  return catalogPane;
                }

                // Split View Tablet (>= 600dp): Katalog kiri, Panel Keranjang kanan
                return Row(
                  children: [
                    Expanded(flex: 3, child: catalogPane),
                    const VerticalDivider(width: 1, thickness: 1),
                    Expanded(
                      flex: 2,
                      child: Container(
                        color: NataColors.surface,
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Keranjang Belanja',
                              style: NataTextStyles.headline,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Split View Tablet aktif · Modul Checkout penuh dibangun pada Tahap 3.',
                              style: NataTextStyles.caption,
                            ),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: NataColors.background,
                                borderRadius:
                                    BorderRadius.circular(NataRadius.card),
                                border: Border.all(color: NataColors.border),
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Total',
                                    style: NataTextStyles.title,
                                  ),
                                  Text(
                                    formatRupiah(0),
                                    style: NataTextStyles.displayTotal,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _KasirProductTile extends StatelessWidget {
  const _KasirProductTile({required this.item});

  final ProductWithUnits item;

  @override
  Widget build(BuildContext context) {
    final product = item.product;
    final isLow = product.stockQty <= product.minStock;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: NataColors.primarySoft,
                      borderRadius: BorderRadius.circular(NataRadius.pill),
                    ),
                    child: Text(
                      item.units.length > 1
                          ? '${item.units.length} Satuan'
                          : 'Ecer',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NataTextStyles.caption.copyWith(
                        color: NataColors.primaryDark,
                      ),
                    ),
                  ),
                ),
                if (isLow) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: NataColors.warningBg,
                      borderRadius: BorderRadius.circular(NataRadius.pill),
                    ),
                    child: Text(
                      'Tipis',
                      style: NataTextStyles.caption.copyWith(
                        color: NataColors.warning,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Text(
              product.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: NataTextStyles.title,
            ),
            const SizedBox(height: 4),
            Text(
              'Stok: ${product.stockQty} ${product.baseUnit}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NataTextStyles.caption,
            ),
            const Spacer(),
            Text(
              formatRupiah(product.sellPrice),
              style: NataTextStyles.price,
            ),
          ],
        ),
      ),
    );
  }
}
