import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/nata_skeleton.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../auth/providers/session_provider.dart';
import '../../catalog/providers/product_search_provider.dart';
import '../../cloud/presentation/widgets/sync_status_badge.dart';
import '../../onboarding_tour/domain/tour_models.dart';
import '../../onboarding_tour/providers/onboarding_tour_provider.dart';
import '../domain/cart_models.dart';
import '../providers/cart_provider.dart';
import 'continuous_scan_screen.dart';
import 'widgets/checkout_sheet.dart';
import 'widgets/payment_success_sheet.dart';
import 'widgets/quick_add_product_sheet.dart';
import 'widgets/unit_picker_sheet.dart';

/// Tab 1 — Kasir POS Lengkap (Layar 06, 07, 08, & Tablet Split View >= 600dp).
///
/// Fitur:
/// - Header Biru Solid `#1D63ED` + tombol **Ganti Shift** & **Reset** (dengan konfirmasi).
/// - Search Bar Autocomplete FTS5 (`< 100ms`, `is_archived = 0`) + tombol Scan Barcode.
/// - Filter Kategori (`Semua`, `Sembako`, `Minuman`, `Kebutuhan`, dll.).
/// - Katalog Grid + Modal Pilih Satuan (`Pcs`/`Renceng`/`Paket`/`Dus`).
/// - Floating Checkout Bar (HP) / Split View Keranjang Langsung (Tablet `>= 600dp`).
class KasirTabScreen extends ConsumerStatefulWidget {
  const KasirTabScreen({super.key});

  @override
  ConsumerState<KasirTabScreen> createState() => _KasirTabScreenState();
}

class _KasirTabScreenState extends ConsumerState<KasirTabScreen> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: ref.read(productSearchQueryProvider),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: isError ? NataColors.danger : NataColors.textPrimary,
        content: Text(message),
      ),
    );
  }

  Future<void> _confirmSwitchShift() async {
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

  Future<void> _confirmResetCart() async {
    final cart = ref.read(cartProvider);
    if (cart.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset Keranjang?'),
        content: Text(
          'Kosongkan ${cart.totalQty} item (${formatRupiah(cart.totalAmount)}) dari keranjang saat ini?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            key: const Key('confirm_reset_cart_button'),
            style: FilledButton.styleFrom(backgroundColor: NataColors.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Reset Keranjang'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      ref.read(cartProvider.notifier).clearCart();
    }
  }

  Future<void> _handleProductTap(ProductWithUnits item) async {
    if (item.product.stockQty <= 0) {
      _showSnack(
        'Stok ${item.product.name} habis (0 ${item.product.baseUnit}).',
        isError: true,
      );
      return;
    }

    final cart = ref.read(cartProvider);
    if (item.units.length > 1) {
      final selection = await showUnitPickerSheet(
        context: context,
        item: item,
        alreadyUsedBaseUnits: cart.baseUnitsInCartForProduct(
          item.product.productId,
        ),
      );
      if (selection == null) return;
      final res = ref
          .read(cartProvider.notifier)
          .addItem(
            product: item.product,
            unit: selection.unit,
            qty: selection.qty,
          );
      if (!res.isSuccess && res.errorMessage != null) {
        _showSnack(res.errorMessage!, isError: true);
      }
      return;
    }

    final baseUnit = item.baseUnitEntry;
    if (baseUnit == null) return;
    final res = ref
        .read(cartProvider.notifier)
        .addItem(product: item.product, unit: baseUnit, qty: 1);
    if (!res.isSuccess && res.errorMessage != null) {
      _showSnack(res.errorMessage!, isError: true);
    }
  }

  Future<void> _openScanner() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const ContinuousScanScreen()),
    );
  }

  Future<void> _openCheckout() async {
    final receipt = await showCheckoutSheet(context: context);
    if (!mounted || receipt == null) return;
    await showPaymentSuccessSheet(context: context, receipt: receipt);
  }

  Future<void> _openQuickAddFromSearch(String query) async {
    final created = await showQuickAddProductSheet(
      context: context,
      ref: ref,
      initialName: query.trim(),
    );
    if (!mounted || created == null) return;
    final baseUnit = created.baseUnitEntry;
    if (baseUnit != null) {
      ref
          .read(cartProvider.notifier)
          .addItem(product: created.product, unit: baseUnit, qty: 1);
      _clearSearch();
      _showSnack('${created.product.name} ditambahkan ke keranjang.');
    }
  }

  void _clearSearch() {
    _searchController.clear();
    ref.read(productSearchQueryProvider.notifier).clear();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final cart = ref.watch(cartProvider);
    final searchQuery = ref.watch(productSearchQueryProvider);
    final selectedCategory = ref.watch(productCategoryFilterProvider);
    final catalogAsync = ref.watch(storeCatalogProvider);
    final searchAsync = ref.watch(productSearchResultsProvider);
    final tourAnchors = ref.watch(tourTargetRegistryProvider);
    final isMaster = session.isMaster;

    final allItems = catalogAsync.value ?? const <ProductWithUnits>[];
    final categories = <String>{
      'Semua',
      'Sembako',
      'Minuman',
      'Kebutuhan',
      for (final item in allItems) item.product.category,
    }.toList();

    final categoryItems = selectedCategory == 'Semua'
        ? allItems
        : allItems
              .where((item) => item.product.category == selectedCategory)
              .toList();

    // Quick button / Grid Kasir hanya menampilkan barang yang masih punya stok (> 0).
    // Pengaturan barang stok 0 tetap utuh di Tab Barang & tetap muncul di Search Bar
    // dengan badge "Habis", dan otomatis muncul kembali di sini begitu stok > 0.
    final visibleGridItems = categoryItems
        .where((item) => item.product.stockQty > 0)
        .toList();

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: NataColors.statusBarLight,
      child: LayoutBuilder(
        builder: (context, outerConstraints) {
          final isSplitView =
              outerConstraints.maxWidth >= NataConstants.tabletBreakpoint;

          return SafeArea(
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
                                      'Kasir · ${session.store?.storeName ?? 'NATA POS'}',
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
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          '${session.activeUserName ?? '-'} (${isMaster ? 'Master' : 'Kasir'})',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: NataTextStyles.caption
                                              .copyWith(
                                                color: NataColors.primarySoft,
                                              ),
                                        ),
                                        const SyncStatusBadge(),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              // Pada Tablet Split View, tombol Reset tampil di panel Keranjang kanan
                              if (!isSplitView && cart.isNotEmpty) ...[
                                Tooltip(
                                  message: 'Reset Keranjang',
                                  child: OutlinedButton(
                                    key: const Key('reset_cart_button'),
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor: NataColors.primaryDark,
                                      foregroundColor: NataColors.surface,
                                      side: const BorderSide(
                                        color: NataColors.primaryBorder,
                                      ),
                                      minimumSize: const Size(48, 48),
                                      padding: EdgeInsets.zero,
                                    ),
                                    onPressed: _confirmResetCart,
                                    child: const Icon(
                                      LucideIcons.rotateCcw,
                                      size: 18,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],
                              // Tombol Ganti Shift di pojok kanan atas layar Kasir
                              KeyedSubtree(
                                key: tourAnchors.keyFor(
                                  TourTargetId.kasirGantiShift,
                                ),
                                child: FilledButton.icon(
                                  key: const Key('ganti_shift_button'),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: NataColors.surface,
                                    foregroundColor: NataColors.primaryDark,
                                    minimumSize: const Size(48, 48),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                  ),
                                  onPressed: _confirmSwitchShift,
                                  icon: const Icon(
                                    LucideIcons.arrowLeftRight,
                                    size: 16,
                                  ),
                                  label: const Text('Ganti Shift'),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),

                          // Search Bar FTS5 + Tombol Scan Barcode Berkelanjutan
                          KeyedSubtree(
                            key: tourAnchors.keyFor(
                              TourTargetId.kasirSearchAndScan,
                            ),
                            child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  key: const Key('kasir_search_field'),
                                  controller: _searchController,
                                  onChanged: (value) => ref
                                      .read(productSearchQueryProvider.notifier)
                                      .updateQuery(value),
                                  decoration: InputDecoration(
                                    hintText: 'Cari produk, barcode, atau kategori...',
                                    prefixIcon: const Icon(
                                      LucideIcons.search,
                                      size: 20,
                                      color: NataColors.textMuted,
                                    ),
                                    suffixIcon: searchQuery.isNotEmpty
                                        ? IconButton(
                                            tooltip: 'Hapus pencarian',
                                            onPressed: _clearSearch,
                                            icon: const Icon(
                                              LucideIcons.x,
                                              size: 18,
                                              color: NataColors.textMuted,
                                            ),
                                          )
                                        : null,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              FilledButton(
                                key: const Key('open_scanner_button'),
                                style: FilledButton.styleFrom(
                                  backgroundColor: NataColors.primaryDark,
                                  foregroundColor: NataColors.surface,
                                  minimumSize: const Size(52, 52),
                                  padding: EdgeInsets.zero,
                                ),
                                onPressed: _openScanner,
                                child: const Icon(
                                  LucideIcons.scanBarcode,
                                  size: 22,
                                ),
                              ),
                            ],
                          ),
                          ),
                          const SizedBox(height: 10),

                          // Filter Kategori
                          SizedBox(
                            height: 36,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: categories.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 8),
                              itemBuilder: (context, index) {
                                final category = categories[index];
                                final active = category == selectedCategory;
                                return InkWell(
                                  key: Key('category_chip_$category'),
                                  borderRadius: BorderRadius.circular(
                                    NataRadius.pill,
                                  ),
                                  onTap: () => ref
                                      .read(
                                        productCategoryFilterProvider.notifier,
                                      )
                                      .selectCategory(category),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      color: active
                                          ? NataColors.surface
                                          : NataColors.primaryDark,
                                      borderRadius: BorderRadius.circular(
                                        NataRadius.pill,
                                      ),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      category,
                                      style: NataTextStyles.caption.copyWith(
                                        color: active
                                            ? NataColors.primaryDark
                                            : NataColors.surface,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Konten Utama: Autocomplete Dropdown FTS5 + Grid / Split View Tablet
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final catalogPane = Stack(
                        children: [
                          Column(
                            children: [
                              // Dropdown Rekomendasi Autocomplete FTS5 saat mengetik (Layar 07)
                              if (searchQuery.trim().isNotEmpty)
                                _FtsAutocompletePanel(
                                  query: searchQuery,
                                  resultsAsync: searchAsync,
                                  onSelect: (item) async {
                                    await _handleProductTap(item);
                                  },
                                  onQuickAdd: () =>
                                      _openQuickAddFromSearch(searchQuery),
                                ),

                              // Grid Produk Kasir
                              Expanded(
                                child: catalogAsync.when(
                                  loading: () => KasirGridSkeleton(
                                    crossAxisCount:
                                        constraints.maxWidth >= 960 ? 3 : 2,
                                  ),
                                  error: (error, _) => Center(
                                    child: Text(
                                      'Gagal memuat katalog: $error',
                                      style: NataTextStyles.body.copyWith(
                                        color: NataColors.danger,
                                      ),
                                    ),
                                  ),
                                  data: (_) {
                                    if (visibleGridItems.isEmpty) {
                                      final allOutOfStockInCategory =
                                          categoryItems.isNotEmpty;
                                      return Center(
                                        child: Padding(
                                          padding: const EdgeInsets.all(24),
                                          child: KeyedSubtree(
                                            key: allOutOfStockInCategory
                                                ? tourAnchors.keyFor(
                                                    TourTargetId
                                                        .kasirProductArea,
                                                  )
                                                : null,
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                const Icon(
                                                  LucideIcons.packageOpen,
                                                  size: 40,
                                                  color: NataColors.textMuted,
                                                ),
                                                const SizedBox(height: 10),
                                                Text(
                                                  allItems.isEmpty
                                                      ? 'Belum ada barang di toko Anda'
                                                      : (allOutOfStockInCategory
                                                            ? (selectedCategory ==
                                                                      'Semua'
                                                                  ? 'Semua barang sedang habis stok'
                                                                  : 'Semua barang di kategori $selectedCategory sedang habis stok')
                                                            : 'Belum ada produk di kategori $selectedCategory'),
                                                  style: NataTextStyles.title,
                                                  textAlign: TextAlign.center,
                                                ),
                                                if (allOutOfStockInCategory) ...[
                                                  const SizedBox(height: 6),
                                                  Text(
                                                    'Pengaturan barang tetap tersimpan di Tab Barang. Isi stok agar otomatis muncul kembali di sini.',
                                                    style:
                                                        NataTextStyles.caption,
                                                    textAlign: TextAlign.center,
                                                  ),
                                                ] else ...[
                                                  const SizedBox(height: 12),
                                                  KeyedSubtree(
                                                    key: tourAnchors.keyFor(
                                                      TourTargetId
                                                          .kasirProductArea,
                                                    ),
                                                    child: FilledButton.icon(
                                                      onPressed: () =>
                                                          _openQuickAddFromSearch(
                                                            '',
                                                          ),
                                                      icon: const Icon(
                                                        LucideIcons.plus,
                                                        size: 18,
                                                      ),
                                                      label: const Text(
                                                        'Tambah Barang Pertama',
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                        ),
                                      );
                                    }

                                    final crossAxisCount =
                                        constraints.maxWidth >= 960 ? 3 : 2;
                                    final textScale =
                                        MediaQuery.textScalerOf(
                                          context,
                                        ).scale(14.0) /
                                        14.0;
                                    final tileMainAxisExtent =
                                        (184.0 * textScale).clamp(180.0, 232.0);
                                    return GridView.builder(
                                      padding: EdgeInsets.fromLTRB(
                                        16,
                                        14,
                                        16,
                                        (!isSplitView && cart.isNotEmpty)
                                            ? 92
                                            : 16,
                                      ),
                                      gridDelegate:
                                          SliverGridDelegateWithFixedCrossAxisCount(
                                            crossAxisCount: crossAxisCount,
                                            crossAxisSpacing: 12,
                                            mainAxisSpacing: 12,
                                            mainAxisExtent: tileMainAxisExtent,
                                          ),
                                      itemCount: visibleGridItems.length,
                                      itemBuilder: (context, index) {
                                        final item = visibleGridItems[index];
                                        final tile = _KasirProductTile(
                                          item: item,
                                          qtyInCart: cart.totalQtyForProduct(
                                            item.product.productId,
                                          ),
                                          onTap: () => _handleProductTap(item),
                                        );
                                        if (index == 0) {
                                          return KeyedSubtree(
                                            key: tourAnchors.keyFor(
                                              TourTargetId.kasirProductArea,
                                            ),
                                            child: tile,
                                          );
                                        }
                                        return tile;
                                      },
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),

                          // Floating Checkout Bar (Khusus HP < 600dp, elevation 2 halus)
                          if (!isSplitView && cart.isNotEmpty)
                            Positioned(
                              left: 16,
                              right: 16,
                              bottom: 12,
                              child: Material(
                                elevation: 2,
                                color: NataColors.primary,
                                borderRadius: BorderRadius.circular(
                                  NataRadius.card,
                                ),
                                child: InkWell(
                                  key: const Key('floating_checkout_bar'),
                                  borderRadius: BorderRadius.circular(
                                    NataRadius.card,
                                  ),
                                  onTap: _openCheckout,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 12,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                '${cart.totalQty} Item · Total',
                                                style: NataTextStyles.caption
                                                    .copyWith(
                                                      color: NataColors
                                                          .primarySoft,
                                                    ),
                                              ),
                                              Text(
                                                formatRupiah(cart.totalAmount),
                                                style: NataTextStyles.headline
                                                    .copyWith(
                                                      color: NataColors.surface,
                                                      fontFeatures:
                                                          NataTextStyles
                                                              .tabularFigures,
                                                    ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 10,
                                          ),
                                          decoration: BoxDecoration(
                                            color: NataColors.surface,
                                            borderRadius: BorderRadius.circular(
                                              NataRadius.button,
                                            ),
                                          ),
                                          child: Text(
                                            'Checkout >',
                                            style: NataTextStyles.title
                                                .copyWith(
                                                  fontSize: 14,
                                                  color: NataColors.primaryDark,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );

                      if (!isSplitView) {
                        return catalogPane;
                      }

                      // Tablet Split View (>= 600dp): Katalog kiri, Keranjang langsung kanan
                      return Row(
                        children: [
                          Expanded(flex: 3, child: catalogPane),
                          const VerticalDivider(width: 1, thickness: 1),
                          Expanded(
                            flex: 2,
                            child: _TabletCartPanel(
                              cart: cart,
                              onReset: _confirmResetCart,
                              onCheckout: _openCheckout,
                              onQtyError: (msg) =>
                                  _showSnack(msg, isError: true),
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
        },
      ),
    );
  }
}

/// Panel Rekomendasi Autocomplete FTS5 tepat di bawah Search Bar (Layar 07).
class _FtsAutocompletePanel extends StatelessWidget {
  const _FtsAutocompletePanel({
    required this.query,
    required this.resultsAsync,
    required this.onSelect,
    required this.onQuickAdd,
  });

  final String query;
  final AsyncValue<List<ProductWithUnits>> resultsAsync;
  final ValueChanged<ProductWithUnits> onSelect;
  final VoidCallback onQuickAdd;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      constraints: const BoxConstraints(maxHeight: 260),
      decoration: BoxDecoration(
        color: NataColors.surface,
        borderRadius: BorderRadius.circular(NataRadius.card),
        border: Border.all(color: NataColors.primaryBorder, width: 1.2),
      ),
      child: resultsAsync.when(
        loading: () => const Padding(
          padding: EdgeInsets.all(16),
          child: Center(
            child: CircularProgressIndicator(color: NataColors.primary),
          ),
        ),
        error: (err, _) => Padding(
          padding: const EdgeInsets.all(14),
          child: Text(
            'Gagal mencari: $err',
            style: NataTextStyles.caption.copyWith(color: NataColors.danger),
          ),
        ),
        data: (items) {
          if (items.isEmpty) {
            return Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Barang "$query" tidak ditemukan',
                    style: NataTextStyles.title.copyWith(fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: onQuickAdd,
                    icon: const Icon(LucideIcons.plus, size: 16),
                    label: const Text('Tambah sebagai Barang Baru'),
                  ),
                ],
              ),
            );
          }

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                child: Text(
                  'Rekomendasi Produk (${items.length})',
                  style: NataTextStyles.caption.copyWith(
                    color: NataColors.textSecondary,
                  ),
                ),
              ),
              const Divider(),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const Divider(),
                  itemBuilder: (context, index) {
                    final item = items[index];
                    final p = item.product;
                    final isOutOfStock = p.stockQty <= 0;
                    return InkWell(
                      onTap: () => onSelect(item),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          p.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: NataTextStyles.title.copyWith(
                                            fontSize: 14,
                                            color: isOutOfStock
                                                ? NataColors.textSecondary
                                                : NataColors.textPrimary,
                                          ),
                                        ),
                                      ),
                                      if (isOutOfStock) ...[
                                        const SizedBox(width: 6),
                                        Container(
                                          key: Key(
                                            'search_out_of_stock_badge_${p.name}',
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: NataColors.dangerBg,
                                            borderRadius: BorderRadius.circular(
                                              NataRadius.pill,
                                            ),
                                          ),
                                          child: Text(
                                            'Habis',
                                            style: NataTextStyles.caption
                                                .copyWith(
                                                  color: NataColors.danger,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  Text(
                                    '${p.barcode ?? 'Non-barcode'} · Stok: ${p.stockQty} ${p.baseUnit}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: NataTextStyles.caption,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              formatRupiah(p.sellPrice),
                              style: NataTextStyles.price.copyWith(
                                color: isOutOfStock
                                    ? NataColors.textMuted
                                    : NataColors.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: isOutOfStock
                                    ? NataColors.border
                                    : NataColors.primary,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                LucideIcons.plus,
                                size: 16,
                                color: isOutOfStock
                                    ? NataColors.textMuted
                                    : NataColors.surface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _KasirProductTile extends StatelessWidget {
  const _KasirProductTile({
    required this.item,
    required this.qtyInCart,
    required this.onTap,
  });

  final ProductWithUnits item;
  final int qtyInCart;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final product = item.product;
    final isOutOfStock = product.stockQty <= 0;
    final isLow = !isOutOfStock && product.stockQty <= product.minStock;
    final inCart = qtyInCart > 0;

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(NataRadius.card),
        side: BorderSide(
          color: inCart ? NataColors.primary : NataColors.border,
          width: inCart ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        key: Key('product_card_${product.name}'),
        borderRadius: BorderRadius.circular(NataRadius.card),
        onTap: onTap,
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
                  if (isOutOfStock || isLow) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: isOutOfStock
                            ? NataColors.dangerBg
                            : NataColors.warningBg,
                        borderRadius: BorderRadius.circular(NataRadius.pill),
                      ),
                      child: Text(
                        isOutOfStock ? 'Habis' : 'Tipis',
                        style: NataTextStyles.caption.copyWith(
                          color: isOutOfStock
                              ? NataColors.danger
                              : NataColors.warning,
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
              Row(
                children: [
                  Expanded(
                    child: Text(
                      formatRupiah(product.sellPrice),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NataTextStyles.price,
                    ),
                  ),
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: isOutOfStock
                          ? NataColors.border
                          : NataColors.primary,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: inCart
                        ? Text(
                            '$qtyInCart',
                            style: NataTextStyles.caption.copyWith(
                              color: NataColors.surface,
                              fontFeatures: NataTextStyles.tabularFigures,
                            ),
                          )
                        : Icon(
                            LucideIcons.plus,
                            size: 16,
                            color: isOutOfStock
                                ? NataColors.textMuted
                                : NataColors.surface,
                          ),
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

/// Panel Keranjang Langsung untuk Tablet Split View (`>= 600dp`).
class _TabletCartPanel extends ConsumerWidget {
  const _TabletCartPanel({
    required this.cart,
    required this.onReset,
    required this.onCheckout,
    required this.onQtyError,
  });

  final CartState cart;
  final VoidCallback onReset;
  final VoidCallback onCheckout;
  final ValueChanged<String> onQtyError;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      key: const Key('tablet_cart_panel'),
      color: NataColors.surface,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Keranjang (${cart.totalQty})',
                  style: NataTextStyles.headline,
                ),
              ),
              if (cart.isNotEmpty)
                TextButton(
                  key: const Key('tablet_reset_cart_button'),
                  onPressed: onReset,
                  child: const Text('Reset'),
                ),
            ],
          ),
          const Divider(),
          Expanded(
            child: cart.isEmpty
                ? Center(
                    child: Text(
                      'Ketuk produk di sebelah kiri atau scan barcode untuk memulai transaksi.',
                      textAlign: TextAlign.center,
                      style: NataTextStyles.caption,
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    itemCount: cart.items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final item = cart.items[index];
                      return Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: NataColors.background,
                          borderRadius: BorderRadius.circular(
                            NataRadius.button,
                          ),
                          border: Border.all(color: NataColors.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.product.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: NataTextStyles.title.copyWith(
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  Text(
                                    '${item.unit.unitName} · ${formatRupiah(item.lineSubtotal)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: NataTextStyles.caption,
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              onPressed: () => ref
                                  .read(cartProvider.notifier)
                                  .updateItemQty(item.key, item.qty - 1),
                              icon: const Icon(LucideIcons.minus, size: 16),
                            ),
                            Text(
                              '${item.qty}',
                              style: NataTextStyles.bodyTabular.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            IconButton(
                              onPressed: () {
                                final res = ref
                                    .read(cartProvider.notifier)
                                    .updateItemQty(item.key, item.qty + 1);
                                if (!res.isSuccess &&
                                    res.errorMessage != null) {
                                  onQtyError(res.errorMessage!);
                                }
                              },
                              icon: const Icon(
                                LucideIcons.plus,
                                size: 16,
                                color: NataColors.primary,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          const Divider(),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Total', style: NataTextStyles.title),
              const SizedBox(width: 8),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    formatRupiah(cart.totalAmount),
                    style: NataTextStyles.displayTotal,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: cart.isEmpty ? null : onCheckout,
            child: const Text('Checkout & Bayar'),
          ),
        ],
      ),
    );
  }
}
