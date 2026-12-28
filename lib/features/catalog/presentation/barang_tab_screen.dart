import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/nata_skeleton.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../cloud/presentation/widgets/sync_status_badge.dart';
import '../../onboarding_tour/domain/tour_models.dart';
import '../../onboarding_tour/providers/onboarding_tour_provider.dart';
import '../data/inventory_repository.dart';
import '../providers/inventory_provider.dart';
import '../providers/product_search_provider.dart';
import 'bulk_product_import_screen.dart';
import 'kulakan_screen.dart';
import 'product_form_screen.dart';
import 'widgets/stock_adjustment_sheet.dart';

/// Layar 14 — Tab Barang (Stok & Harga) lengkap:
/// - Filter: Semua, Stok Tipis, Expired + pencarian nama/barcode
/// - Banner merah alert stok menipis -> buka Daftar Kulakan Otomatis
/// - Kartu produk dengan indikator kontras WCAG (`Aman`/`Menipis`/`Habis`/`Expired`)
/// - Aksi Tambah/Edit Barang, Stok Masuk, & Retur Barang
class BarangTabScreen extends ConsumerStatefulWidget {
  const BarangTabScreen({super.key});

  @override
  ConsumerState<BarangTabScreen> createState() => _BarangTabScreenState();
}

class _BarangTabScreenState extends ConsumerState<BarangTabScreen> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: ref.read(inventorySearchQueryProvider),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openProductForm({ProductWithUnits? existing}) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ProductFormScreen(existing: existing),
      ),
    );
  }

  Future<void> _openBulkImport() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => const BulkProductImportScreen(),
      ),
    );
  }

  Future<void> _openStockSheet(
    List<ProductWithUnits> allProducts, {
    ProductWithUnits? initialProduct,
    required StockAdjustmentMode mode,
  }) async {
    if (allProducts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Tambahkan barang terlebih dahulu sebelum mencatat stok.',
          ),
        ),
      );
      return;
    }
    await showStockAdjustmentSheet(
      context: context,
      products: allProducts,
      initialProduct: initialProduct,
      initialMode: mode,
    );
  }

  Future<void> _openKulakan() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const KulakanScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final allCatalogAsync = ref.watch(storeCatalogProvider);
    final filteredAsync = ref.watch(filteredInventoryProvider);
    final activeFilter = ref.watch(inventoryFilterProvider);
    final searchQuery = ref.watch(inventorySearchQueryProvider);
    final tourAnchors = ref.watch(tourTargetRegistryProvider);

    final allItems = allCatalogAsync.value ?? const <ProductWithUnits>[];
    final lowStockCount = allItems
        .where((item) => item.product.stockQty <= item.product.minStock)
        .length;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: NataColors.statusBarLight,
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            // Header Biru Solid #1D63ED (ZERO gradient, termasuk area status bar)
            Container(
              width: double.infinity,
              color: NataColors.primary,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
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
                                  'Stok & Harga',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NataTextStyles.headline.copyWith(
                                    color: NataColors.surface,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      'Stok & kulakan',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: NataTextStyles.caption.copyWith(
                                        color: NataColors.primarySoft,
                                      ),
                                    ),
                                    const SyncStatusBadge(),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          KeyedSubtree(
                            key: tourAnchors.keyFor(
                              TourTargetId.barangImportButton,
                            ),
                            child: Tooltip(
                              message: 'Import Excel / CSV',
                              child: OutlinedButton(
                                key: const Key('barang_import_excel_button'),
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: NataColors.primaryDark,
                                  foregroundColor: NataColors.surface,
                                  side: const BorderSide(
                                    color: NataColors.primaryBorder,
                                  ),
                                  minimumSize: const Size(48, 48),
                                  padding: EdgeInsets.zero,
                                ),
                                onPressed: _openBulkImport,
                                child: const Icon(
                                  LucideIcons.fileSpreadsheet,
                                  size: 18,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Tooltip(
                            message: 'Retur Barang',
                            child: OutlinedButton(
                              key: const Key('barang_retur_button'),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: NataColors.primaryDark,
                                foregroundColor: NataColors.surface,
                                side: const BorderSide(
                                  color: NataColors.primaryBorder,
                                ),
                                minimumSize: const Size(48, 48),
                                padding: EdgeInsets.zero,
                              ),
                              onPressed: () => _openStockSheet(
                                allItems,
                                mode: StockAdjustmentMode.stockReturn,
                              ),
                              child: const Icon(
                                LucideIcons.rotateCcw,
                                size: 18,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          KeyedSubtree(
                            key: tourAnchors.keyFor(
                              TourTargetId.barangAddButton,
                            ),
                            child: FilledButton.icon(
                              key: const Key('barang_add_button'),
                              style: FilledButton.styleFrom(
                                backgroundColor: NataColors.surface,
                                foregroundColor: NataColors.primaryDark,
                                minimumSize: const Size(48, 48),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                              onPressed: () => _openProductForm(),
                              icon: const Icon(LucideIcons.plus, size: 16),
                              label: const Text('Barang'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('barang_search_field'),
                        controller: _searchController,
                        onChanged: (v) => ref
                            .read(inventorySearchQueryProvider.notifier)
                            .update(v),
                        decoration: InputDecoration(
                          hintText: 'Cari barang, barcode, atau kategori...',
                          prefixIcon: const Icon(
                            LucideIcons.search,
                            size: 20,
                            color: NataColors.textMuted,
                          ),
                          suffixIcon: searchQuery.isNotEmpty
                              ? IconButton(
                                  tooltip: 'Hapus pencarian',
                                  onPressed: () {
                                    _searchController.clear();
                                    ref
                                        .read(
                                          inventorySearchQueryProvider.notifier,
                                        )
                                        .clear();
                                  },
                                  icon: const Icon(
                                    LucideIcons.x,
                                    size: 18,
                                    color: NataColors.textMuted,
                                  ),
                                )
                              : null,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          for (
                            var i = 0;
                            i < InventoryFilter.values.length;
                            i++
                          ) ...[
                            if (i > 0) const SizedBox(width: 8),
                            Expanded(
                              child: InkWell(
                                key: Key(
                                  'barang_filter_${InventoryFilter.values[i].name}',
                                ),
                                borderRadius: BorderRadius.circular(
                                  NataRadius.pill,
                                ),
                                onTap: () => ref
                                    .read(inventoryFilterProvider.notifier)
                                    .select(InventoryFilter.values[i]),
                                child: Container(
                                  height: 36,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color:
                                        activeFilter ==
                                            InventoryFilter.values[i]
                                        ? NataColors.surface
                                        : NataColors.primaryDark,
                                    borderRadius: BorderRadius.circular(
                                      NataRadius.pill,
                                    ),
                                  ),
                                  child: Text(
                                    InventoryFilter.values[i].label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: NataTextStyles.caption.copyWith(
                                      color:
                                          activeFilter ==
                                              InventoryFilter.values[i]
                                          ? NataColors.primaryDark
                                          : NataColors.surface,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Daftar Produk & Banner Merah Alert Stok Menipis
            Expanded(
              child: filteredAsync.when(
                loading: () => const InventoryListSkeleton(),
                error: (err, _) => Center(
                  child: Text(
                    'Gagal memuat barang: $err',
                    style: NataTextStyles.body.copyWith(
                      color: NataColors.danger,
                    ),
                  ),
                ),
                data: (items) {
                  return ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: 1 + (items.isEmpty ? 1 : items.length),
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: lowStockCount > 0
                              ? Container(
                                  key: const Key('low_stock_alert_banner'),
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: NataColors.dangerBg,
                                    borderRadius: BorderRadius.circular(
                                      NataRadius.card,
                                    ),
                                    border: Border.all(
                                      color: NataColors.danger,
                                      width: 1.2,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 40,
                                        height: 40,
                                        decoration: BoxDecoration(
                                          color: NataColors.surface,
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: const Icon(
                                          LucideIcons.triangleAlert,
                                          color: NataColors.danger,
                                          size: 20,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Stok Menipis · $lowStockCount Barang',
                                              style: NataTextStyles.title
                                                  .copyWith(
                                                    color: NataColors.danger,
                                                  ),
                                            ),
                                            Text(
                                              'Segera buat daftar kulakan otomatis',
                                              style: NataTextStyles.caption
                                                  .copyWith(
                                                    color: NataColors.danger,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      FilledButton(
                                        key: const Key('open_kulakan_button'),
                                        style: FilledButton.styleFrom(
                                          backgroundColor: NataColors.danger,
                                          foregroundColor: NataColors.surface,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                          ),
                                        ),
                                        onPressed: _openKulakan,
                                        child: const Text('Lihat'),
                                      ),
                                    ],
                                  ),
                                )
                              : Card(
                                  child: ListTile(
                                    leading: Container(
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        color: NataColors.primarySoft,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      alignment: Alignment.center,
                                      child: const Icon(
                                        LucideIcons.clipboardList,
                                        color: NataColors.primary,
                                        size: 20,
                                      ),
                                    ),
                                    title: Text(
                                      'Daftar Kulakan',
                                      style: NataTextStyles.title.copyWith(
                                        fontSize: 14,
                                      ),
                                    ),
                                    subtitle: Text(
                                      'Semua stok aman · Ketuk untuk rencana belanja',
                                      style: NataTextStyles.caption,
                                    ),
                                    trailing: TextButton(
                                      key: const Key('open_kulakan_button'),
                                      onPressed: _openKulakan,
                                      child: const Text('Buka'),
                                    ),
                                  ),
                                ),
                        );
                      }

                      if (items.isEmpty) {
                        return Card(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              children: [
                                const Icon(
                                  LucideIcons.packageOpen,
                                  size: 40,
                                  color: NataColors.textMuted,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  switch (activeFilter) {
                                    InventoryFilter.expired =>
                                      'Tidak ada barang kedaluwarsa atau mendekati expired',
                                    InventoryFilter.lowStock =>
                                      'Tidak ada barang dengan stok menipis',
                                    InventoryFilter.all =>
                                      searchQuery.isNotEmpty
                                          ? 'Barang "$searchQuery" tidak ditemukan'
                                          : 'Belum ada barang di toko Anda',
                                  },
                                  textAlign: TextAlign.center,
                                  style: NataTextStyles.title,
                                ),
                                const SizedBox(height: 12),
                                FilledButton.icon(
                                  onPressed: () => _openProductForm(),
                                  icon: const Icon(LucideIcons.plus, size: 18),
                                  label: const Text('Tambah Barang Baru'),
                                ),
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  onPressed: _openBulkImport,
                                  icon: const Icon(
                                    LucideIcons.fileSpreadsheet,
                                    size: 18,
                                  ),
                                  label: const Text('Import dari Excel / CSV'),
                                ),
                              ],
                            ),
                          ),
                        );
                      }

                      final item = items[index - 1];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _InventoryProductCard(
                          item: item,
                          onEdit: () => _openProductForm(existing: item),
                          onStockIn: () => _openStockSheet(
                            allItems,
                            initialProduct: item,
                            mode: StockAdjustmentMode.stockIn,
                          ),
                          onReturn: () => _openStockSheet(
                            allItems,
                            initialProduct: item,
                            mode: StockAdjustmentMode.stockReturn,
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InventoryProductCard extends StatelessWidget {
  const _InventoryProductCard({
    required this.item,
    required this.onEdit,
    required this.onStockIn,
    required this.onReturn,
  });

  final ProductWithUnits item;
  final VoidCallback onEdit;
  final VoidCallback onStockIn;
  final VoidCallback onReturn;

  @override
  Widget build(BuildContext context) {
    final p = item.product;
    final expiryStatus = InventoryRepository.evaluateExpiry(p.expiredDate);

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(NataRadius.card),
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.name, style: NataTextStyles.title),
                        const SizedBox(height: 4),
                        Text(
                          'Stok: ${item.formattedStockBreakdown} · Modal ${formatRupiah(p.costPrice)}',
                          style: NataTextStyles.caption,
                        ),
                        if (p.expiredDate != null &&
                            p.expiredDate!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            'Expired: ${p.expiredDate}',
                            style: NataTextStyles.caption.copyWith(
                              color: expiryStatus == ExpiryStatus.expired
                                  ? NataColors.danger
                                  : (expiryStatus == ExpiryStatus.nearExpiry
                                        ? NataColors.warning
                                        : NataColors.textSecondary),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      _StockStatusBadge(
                        stockQty: p.stockQty,
                        minStock: p.minStock,
                      ),
                      if (expiryStatus == ExpiryStatus.expired ||
                          expiryStatus == ExpiryStatus.nearExpiry) ...[
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: expiryStatus == ExpiryStatus.expired
                                ? NataColors.dangerBg
                                : NataColors.warningBg,
                            borderRadius: BorderRadius.circular(
                              NataRadius.pill,
                            ),
                          ),
                          child: Text(
                            expiryStatus == ExpiryStatus.expired
                                ? 'Expired'
                                : 'Segera Exp',
                            style: NataTextStyles.caption.copyWith(
                              color: expiryStatus == ExpiryStatus.expired
                                  ? NataColors.danger
                                  : NataColors.warning,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Jual: ${formatRupiah(p.sellPrice)}',
                      style: NataTextStyles.price,
                    ),
                  ),
                  if (item.units.length > 1)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: NataColors.primarySoft,
                        borderRadius: BorderRadius.circular(NataRadius.pill),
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
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Divider(),
              ),
              Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      onPressed: onStockIn,
                      icon: const Icon(LucideIcons.packagePlus, size: 15),
                      label: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Stok Masuk', maxLines: 1),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 4,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: NataColors.danger,
                        side: const BorderSide(color: NataColors.danger),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      onPressed: onReturn,
                      icon: const Icon(LucideIcons.rotateCcw, size: 15),
                      label: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Retur', maxLines: 1),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Edit Barang',
                    style: IconButton.styleFrom(
                      backgroundColor: NataColors.primarySoft,
                      foregroundColor: NataColors.primaryDark,
                    ),
                    onPressed: onEdit,
                    icon: const Icon(LucideIcons.pencil, size: 18),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StockStatusBadge extends StatelessWidget {
  const _StockStatusBadge({required this.stockQty, required this.minStock});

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
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(NataRadius.pill),
      ),
      child: Text(label, style: NataTextStyles.caption.copyWith(color: fg)),
    );
  }
}
