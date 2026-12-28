import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/nata_bottom_sheet.dart';
import '../../../../data/local/app_database.dart';
import '../../../../data/local/daos/product_dao.dart';
import '../../../../data/local/database_provider.dart';
import '../../../auth/providers/session_provider.dart';
import '../../../cloud/providers/cloud_sync_provider.dart';
import '../../../profile/providers/profile_providers.dart';
import '../../../transactions/providers/transactions_provider.dart';
import '../../data/inventory_repository.dart';
import '../../providers/product_search_provider.dart';

/// Mode modal mutasi stok manual (Stok Masuk vs Retur Barang).
enum StockAdjustmentMode { stockIn, stockReturn }

/// Modal Stok Masuk & Retur Barang (Rusak / Kedaluwarsa / Ke Supplier) dengan
/// standar Edge-to-Edge SafeArea (`showNataModalBottomSheet`).
Future<bool?> showStockAdjustmentSheet({
  required BuildContext context,
  required List<ProductWithUnits> products,
  ProductWithUnits? initialProduct,
  StockAdjustmentMode initialMode = StockAdjustmentMode.stockIn,
}) {
  return showNataModalBottomSheet<bool>(
    context: context,
    builder: (_) => _StockAdjustmentBody(
      products: products,
      initialProduct: initialProduct,
      initialMode: initialMode,
    ),
  );
}

class _StockAdjustmentBody extends ConsumerStatefulWidget {
  const _StockAdjustmentBody({
    required this.products,
    this.initialProduct,
    required this.initialMode,
  });

  final List<ProductWithUnits> products;
  final ProductWithUnits? initialProduct;
  final StockAdjustmentMode initialMode;

  @override
  ConsumerState<_StockAdjustmentBody> createState() =>
      _StockAdjustmentBodyState();
}

class _StockAdjustmentBodyState extends ConsumerState<_StockAdjustmentBody> {
  late StockAdjustmentMode _mode;
  late ProductWithUnits _selectedProduct;
  late ProductUnit _selectedUnit;
  ReturnReason _returnReason = ReturnReason.damaged;
  final _qtyController = TextEditingController(text: '1');
  final _noteController = TextEditingController();
  bool _submitting = false;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _selectedProduct = widget.initialProduct ?? widget.products.first;
    _selectedUnit =
        _selectedProduct.baseUnitEntry ?? _selectedProduct.units.first;
  }

  @override
  void dispose() {
    _qtyController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _onProductChanged(String productId) {
    final next = widget.products.firstWhere(
      (p) => p.product.productId == productId,
    );
    setState(() {
      _selectedProduct = next;
      _selectedUnit = next.baseUnitEntry ?? next.units.first;
      _errorMsg = null;
    });
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final session = ref.read(sessionProvider);
    if (session.storeId == null || session.activeUserId == null) return;

    final qty = int.tryParse(_qtyController.text.trim()) ?? 0;
    if (qty < 1) {
      setState(() => _errorMsg = 'Jumlah minimal 1.');
      return;
    }

    setState(() {
      _submitting = true;
      _errorMsg = null;
    });

    try {
      final repo = ref.read(inventoryRepositoryProvider);
      if (_mode == StockAdjustmentMode.stockIn) {
        await repo.recordStockIn(
          storeId: session.storeId!,
          productId: _selectedProduct.product.productId,
          qty: qty,
          conversionQty: _selectedUnit.conversionQty,
          unitName: _selectedUnit.unitName,
          actorUserId: session.activeUserId!,
          actorRole: session.activeRole,
          note: _noteController.text,
        );
      } else {
        await repo.recordStockReturn(
          storeId: session.storeId!,
          productId: _selectedProduct.product.productId,
          qty: qty,
          conversionQty: _selectedUnit.conversionQty,
          unitName: _selectedUnit.unitName,
          reason: _returnReason,
          actorUserId: session.activeUserId!,
          actorRole: session.activeRole,
          note: _noteController.text,
        );
      }

      ref.invalidate(storeCatalogProvider);
      ref.invalidate(productSearchResultsProvider);
      // Retur Barang ikut tampil di Riwayat Transaksi, log audit & laporan stok.
      ref.invalidate(stockReturnHistoryProvider);
      ref.invalidate(activityLogsProvider);
      ref.invalidate(monthlyProfitLossProvider);
      await ref.read(cloudSyncProvider.notifier).refreshStatus();

      if (mounted) Navigator.of(context).pop(true);
    } on InventoryValidationException catch (e) {
      if (mounted) setState(() => _errorMsg = e.message);
    } catch (e) {
      if (mounted) setState(() => _errorMsg = 'Gagal mencatat mutasi stok: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isReturn = _mode == StockAdjustmentMode.stockReturn;
    final qtyParsed = int.tryParse(_qtyController.text.trim()) ?? 0;
    final baseDelta = qtyParsed * _selectedUnit.conversionQty;
    final currentStock = _selectedProduct.product.stockQty;
    final projectedStock = isReturn
        ? currentStock - baseDelta
        : currentStock + baseDelta;
    final baseUnitName = _selectedProduct.product.baseUnit;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                isReturn ? 'Catat Retur Barang' : 'Catat Stok Masuk',
                style: NataTextStyles.headline,
              ),
            ),
            IconButton(
              tooltip: 'Tutup',
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(LucideIcons.x, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SegmentedButton<StockAdjustmentMode>(
          key: const Key('stock_mode_segmented'),
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
              value: StockAdjustmentMode.stockIn,
              label: Text('Stok Masuk'),
            ),
            ButtonSegment(
              value: StockAdjustmentMode.stockReturn,
              label: Text('Retur Barang'),
            ),
          ],
          selected: {_mode},
          onSelectionChanged: (sel) => setState(() {
            _mode = sel.first;
            _errorMsg = null;
          }),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          initialValue: _selectedProduct.product.productId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Pilih Produk *'),
          items: widget.products
              .map(
                (item) => DropdownMenuItem<String>(
                  value: item.product.productId,
                  child: Text(
                    '${item.product.name} (Stok: ${item.product.stockQty} ${item.product.baseUnit})',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: (v) {
            if (v != null) _onProductChanged(v);
          },
        ),
        if (isReturn) ...[
          const SizedBox(height: 12),
          Text(
            'Jenis Retur',
            style: NataTextStyles.title.copyWith(fontSize: 14),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < ReturnReason.values.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: InkWell(
                    key: Key('return_reason_${ReturnReason.values[i].name}'),
                    borderRadius: BorderRadius.circular(NataRadius.input),
                    onTap: () =>
                        setState(() => _returnReason = ReturnReason.values[i]),
                    child: Container(
                      height: 44,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        color: _returnReason == ReturnReason.values[i]
                            ? NataColors.danger
                            : NataColors.surface,
                        borderRadius: BorderRadius.circular(NataRadius.input),
                        border: Border.all(
                          color: _returnReason == ReturnReason.values[i]
                              ? NataColors.danger
                              : NataColors.border,
                        ),
                      ),
                      child: Text(
                        ReturnReason.values[i].label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NataTextStyles.caption.copyWith(
                          color: _returnReason == ReturnReason.values[i]
                              ? NataColors.surface
                              : NataColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                key: const Key('stock_adjust_qty'),
                controller: _qtyController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => setState(() => _errorMsg = null),
                decoration: InputDecoration(
                  labelText: isReturn ? 'Jumlah Retur *' : 'Jumlah Masuk *',
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey(
                  'stock_unit_${_selectedProduct.product.productId}_${_selectedUnit.unitId}',
                ),
                initialValue: _selectedUnit.unitId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Satuan'),
                items: _selectedProduct.units
                    .map(
                      (u) => DropdownMenuItem<String>(
                        value: u.unitId,
                        child: Text(
                          u.conversionQty > 1
                              ? '${u.unitName} (${u.conversionQty} $baseUnitName)'
                              : '${u.unitName} (Dasar)',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v == null) return;
                  final unit = _selectedProduct.units.firstWhere(
                    (u) => u.unitId == v,
                  );
                  setState(() => _selectedUnit = unit);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('stock_adjust_note'),
          controller: _noteController,
          maxLines: 2,
          decoration: InputDecoration(
            labelText: isReturn
                ? 'Catatan / Keterangan Retur'
                : 'Catatan Stok Masuk (Opsional)',
            hintText: isReturn
                ? 'Contoh: Kemasan bocor / robek saat pengiriman'
                : 'Contoh: Belanja dari Agen Sembako Jaya',
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: NataColors.primarySoft,
            border: Border.all(color: NataColors.primaryBorder),
            borderRadius: BorderRadius.circular(NataRadius.button),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Perkiraan Perubahan Stok',
                style: NataTextStyles.caption.copyWith(
                  color: NataColors.primaryDark,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Stok: $currentStock $baseUnitName → $projectedStock $baseUnitName (${isReturn ? '-$baseDelta' : '+$baseDelta'})',
                style: NataTextStyles.bodyTabular.copyWith(
                  fontWeight: FontWeight.w700,
                  color: projectedStock < 0
                      ? NataColors.danger
                      : NataColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
        if (_errorMsg != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: NataColors.dangerBg,
              borderRadius: BorderRadius.circular(NataRadius.input),
            ),
            child: Text(
              _errorMsg!,
              style: NataTextStyles.caption.copyWith(color: NataColors.danger),
            ),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          key: const Key('stock_adjust_submit_button'),
          style: isReturn
              ? FilledButton.styleFrom(backgroundColor: NataColors.danger)
              : null,
          onPressed: _submitting ? null : _submit,
          icon: Icon(
            isReturn ? LucideIcons.rotateCcw : LucideIcons.packagePlus,
            size: 18,
          ),
          label: Text(
            _submitting
                ? 'Menyimpan...'
                : (isReturn ? 'Simpan Retur Barang' : 'Simpan Stok Masuk'),
          ),
        ),
      ],
    );
  }
}
