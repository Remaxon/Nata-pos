import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../../data/local/database_provider.dart';
import '../../auth/providers/session_provider.dart';
import '../../cloud/providers/cloud_sync_provider.dart';
import '../../profile/providers/profile_providers.dart';
import '../data/inventory_repository.dart';
import '../providers/product_search_provider.dart';
import '../services/kulakan_formatter.dart';

/// Layar 16 — Daftar Kulakan Otomatis (dari produk dengan `stock_qty <= min_stock`):
/// - Filter `Menipis` vs `Semua Produk`
/// - Checkbox seleksi & Stepper saran beli (`- N +`)
/// - Hitung **Total Estimasi Modal** real-time (tabular figures)
/// - Tombol **Catat Stok Masuk** massal (1 transaksi atomik + log `RESTOCK`)
/// - Tombol **Kirim ke WhatsApp Supplier** (`share_plus`)
class KulakanScreen extends ConsumerStatefulWidget {
  const KulakanScreen({super.key});

  @override
  ConsumerState<KulakanScreen> createState() => _KulakanScreenState();
}

class _KulakanScreenState extends ConsumerState<KulakanScreen> {
  bool _showLowStockOnly = true;
  final Map<String, int> _qtyByProductId = {};
  final Set<String> _selectedIds = {};
  bool _initialized = false;
  bool _submitting = false;

  void _ensureInitialized(List<ProductWithUnits> allItems) {
    if (_initialized) return;
    _initialized = true;
    for (final item in allItems) {
      final p = item.product;
      _qtyByProductId[p.productId] = InventoryRepository.suggestKulakanQty(p);
      if (p.stockQty <= p.minStock) {
        _selectedIds.add(p.productId);
      }
    }
  }

  List<KulakanOrderEntry> _selectedEntries(List<ProductWithUnits> allItems) {
    return allItems
        .where((i) => _selectedIds.contains(i.product.productId))
        .map(
          (i) => KulakanOrderEntry(
            product: i.product,
            orderQty:
                _qtyByProductId[i.product.productId] ??
                InventoryRepository.suggestKulakanQty(i.product),
          ),
        )
        .where((e) => e.orderQty > 0)
        .toList();
  }

  Future<void> _handleBulkRestock(List<KulakanOrderEntry> entries) async {
    if (entries.isEmpty || _submitting) return;
    final session = ref.read(sessionProvider);
    if (session.storeId == null || session.activeUserId == null) return;

    final totalCapital = entries.fold<int>(
      0,
      (sum, e) => sum + e.estimatedCapital,
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Catat Stok Masuk Massal?'),
        content: Text(
          'Tambahkan stok untuk ${entries.length} barang terpilih (Total Estimasi Modal ${formatRupiah(totalCapital)}) dan catat ke log audit?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            key: const Key('confirm_bulk_restock_button'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Catat Stok Masuk'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _submitting = true);
    try {
      final count = await ref
          .read(inventoryRepositoryProvider)
          .recordBulkRestockFromKulakan(
            storeId: session.storeId!,
            actorUserId: session.activeUserId!,
            actorRole: session.activeRole,
            items: entries
                .map(
                  (e) => KulakanRestockItem(
                    productId: e.product.productId,
                    qtyToAdd: e.orderQty,
                  ),
                )
                .toList(),
          );
      ref.invalidate(storeCatalogProvider);
      ref.invalidate(productSearchResultsProvider);
      ref.invalidate(activityLogsProvider);
      ref.invalidate(monthlyProfitLossProvider);
      await ref.read(cloudSyncProvider.notifier).refreshStatus();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Berhasil mencatat stok masuk untuk $count produk.'),
          ),
        );
        Navigator.of(context).pop(true);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _handleShareSupplier(List<KulakanOrderEntry> entries) async {
    if (entries.isEmpty) return;
    final storeName = ref.read(sessionProvider).store?.storeName ?? 'Toko NATA';
    try {
      await KulakanFormatter.shareSupplierOrder(
        storeName: storeName,
        entries: entries,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: NataColors.danger,
            content: Text('Gagal membagikan daftar kulakan: $e'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final catalogAsync = ref.watch(storeCatalogProvider);
    final allItems = catalogAsync.value ?? const <ProductWithUnits>[];
    if (allItems.isNotEmpty) {
      _ensureInitialized(allItems);
    }

    final lowStockItems = allItems
        .where((item) => item.product.stockQty <= item.product.minStock)
        .toList();
    final visibleItems = _showLowStockOnly ? lowStockItems : allItems;
    final selectedEntries = _selectedEntries(allItems);
    final totalCapital = selectedEntries.fold<int>(
      0,
      (sum, e) => sum + e.estimatedCapital,
    );

    return Scaffold(
      backgroundColor: NataColors.background,
      appBar: AppBar(
        title: const Text('Daftar Kulakan'),
        actions: [
          IconButton(
            tooltip: 'Bagikan ke WhatsApp Supplier',
            onPressed: selectedEntries.isEmpty
                ? null
                : () => _handleShareSupplier(selectedEntries),
            icon: const Icon(LucideIcons.share2, size: 20),
          ),
        ],
      ),
      body: Column(
        children: [
          // Filter Segmented: Menipis vs Semua Produk
          Container(
            width: double.infinity,
            color: NataColors.surface,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: SegmentedButton<bool>(
              key: const Key('kulakan_filter_segmented'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment<bool>(
                  value: true,
                  label: Text('Menipis (${lowStockItems.length})'),
                ),
                ButtonSegment<bool>(
                  value: false,
                  label: Text('Semua Produk (${allItems.length})'),
                ),
              ],
              selected: {_showLowStockOnly},
              onSelectionChanged: (sel) =>
                  setState(() => _showLowStockOnly = sel.first),
            ),
          ),
          const Divider(),
          Expanded(
            child: visibleItems.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            LucideIcons.circleCheck,
                            size: 42,
                            color: NataColors.success,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Semua stok masih aman',
                            style: NataTextStyles.title,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Pilih tab "Semua Produk" di atas jika ingin menambah barang secara manual ke daftar kulakan.',
                            textAlign: TextAlign.center,
                            style: NataTextStyles.caption,
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: visibleItems.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final item = visibleItems[index];
                      final p = item.product;
                      final selected = _selectedIds.contains(p.productId);
                      final qty =
                          _qtyByProductId[p.productId] ??
                          InventoryRepository.suggestKulakanQty(p);
                      final lineModal = qty * p.costPrice;
                      final isOut = p.stockQty <= 0;

                      return Card(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(NataRadius.card),
                          side: BorderSide(
                            color: selected
                                ? NataColors.primary
                                : NataColors.border,
                            width: selected ? 1.4 : 1,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Checkbox(
                                    value: selected,
                                    activeColor: NataColors.primary,
                                    onChanged: (checked) {
                                      setState(() {
                                        if (checked == true) {
                                          _selectedIds.add(p.productId);
                                        } else {
                                          _selectedIds.remove(p.productId);
                                        }
                                      });
                                    },
                                  ),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                p.name,
                                                style: NataTextStyles.title,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              formatRupiah(lineModal),
                                              style: NataTextStyles.price,
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Row(
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 3,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: isOut
                                                    ? NataColors.dangerBg
                                                    : (p.stockQty <= p.minStock
                                                          ? NataColors.warningBg
                                                          : NataColors
                                                                .successBg),
                                                borderRadius:
                                                    BorderRadius.circular(
                                                      NataRadius.pill,
                                                    ),
                                              ),
                                              child: Text(
                                                isOut
                                                    ? 'Habis'
                                                    : 'Sisa ${p.stockQty} ${p.baseUnit}',
                                                style: NataTextStyles.caption
                                                    .copyWith(
                                                      color: isOut
                                                          ? NataColors.danger
                                                          : (p.stockQty <=
                                                                    p.minStock
                                                                ? NataColors
                                                                      .warning
                                                                : NataColors
                                                                      .success),
                                                    ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                'Modal ${formatRupiah(p.costPrice)}/${p.baseUnit}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: NataTextStyles.caption,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  const SizedBox(width: 48),
                                  Expanded(
                                    child: Text(
                                      'Saran beli (${p.baseUnit}):',
                                      style: NataTextStyles.caption,
                                    ),
                                  ),
                                  IconButton(
                                    style: IconButton.styleFrom(
                                      backgroundColor: NataColors.background,
                                      side: const BorderSide(
                                        color: NataColors.border,
                                      ),
                                    ),
                                    onPressed: qty > 1
                                        ? () => setState(() {
                                            _qtyByProductId[p.productId] =
                                                qty - 1;
                                          })
                                        : null,
                                    icon: const Icon(
                                      LucideIcons.minus,
                                      size: 16,
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    child: Text(
                                      '$qty',
                                      style: NataTextStyles.title.copyWith(
                                        fontFeatures:
                                            NataTextStyles.tabularFigures,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    style: IconButton.styleFrom(
                                      backgroundColor: NataColors.primary,
                                      foregroundColor: NataColors.surface,
                                    ),
                                    onPressed: () => setState(() {
                                      _qtyByProductId[p.productId] = qty + 1;
                                      _selectedIds.add(p.productId);
                                    }),
                                    icon: const Icon(
                                      LucideIcons.plus,
                                      size: 16,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),

          // Panel Bawah Estimasi Modal + Catat Stok Masuk + WA Supplier (SafeArea)
          Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              color: NataColors.surface,
              border: Border(top: BorderSide(color: NataColors.border)),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Total Estimasi Modal',
                              style: NataTextStyles.caption,
                            ),
                            Text(
                              formatRupiah(totalCapital),
                              key: const Key('kulakan_total_capital'),
                              style: NataTextStyles.displayTotal,
                            ),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: NataColors.primarySoft,
                            borderRadius: BorderRadius.circular(
                              NataRadius.pill,
                            ),
                          ),
                          child: Text(
                            '${selectedEntries.length} Item',
                            style: NataTextStyles.caption.copyWith(
                              color: NataColors.primaryDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      key: const Key('kulakan_bulk_restock_button'),
                      onPressed: (selectedEntries.isEmpty || _submitting)
                          ? null
                          : () => _handleBulkRestock(selectedEntries),
                      icon: const Icon(LucideIcons.packageCheck, size: 18),
                      label: Text(
                        _submitting ? 'Memproses...' : 'Catat Stok Masuk',
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      key: const Key('kulakan_share_wa_button'),
                      onPressed: selectedEntries.isEmpty
                          ? null
                          : () => _handleShareSupplier(selectedEntries),
                      icon: const Icon(LucideIcons.share2, size: 18),
                      label: const Text('Kirim ke WhatsApp Supplier'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
