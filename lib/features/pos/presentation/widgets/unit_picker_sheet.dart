import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/unit_converter.dart';
import '../../../../core/widgets/nata_bottom_sheet.dart';
import '../../../../data/local/app_database.dart';
import '../../../../data/local/daos/product_dao.dart';

/// Hasil pilihan satuan + jumlah pada modal Pilih Satuan Barang (Layar 08).
class UnitSelectionResult {
  const UnitSelectionResult({required this.unit, required this.qty});

  final ProductUnit unit;
  final int qty;
}

/// Layar 08 — Modal Pilih Satuan Barang (Pcs / Renceng / Paket / Dus) memakai
/// standar Edge-to-Edge SafeArea (`showNataModalBottomSheet`).
Future<UnitSelectionResult?> showUnitPickerSheet({
  required BuildContext context,
  required ProductWithUnits item,
  int alreadyUsedBaseUnits = 0,
}) {
  return showNataModalBottomSheet<UnitSelectionResult>(
    context: context,
    builder: (_) =>
        _UnitPickerBody(item: item, alreadyUsedBaseUnits: alreadyUsedBaseUnits),
  );
}

class _UnitPickerBody extends StatefulWidget {
  const _UnitPickerBody({
    required this.item,
    required this.alreadyUsedBaseUnits,
  });

  final ProductWithUnits item;
  final int alreadyUsedBaseUnits;

  @override
  State<_UnitPickerBody> createState() => _UnitPickerBodyState();
}

class _UnitPickerBodyState extends State<_UnitPickerBody> {
  late ProductUnit _selectedUnit;
  int _qty = 1;

  int get _remainingBaseStock {
    final rem = widget.item.product.stockQty - widget.alreadyUsedBaseUnits;
    return rem > 0 ? rem : 0;
  }

  int get _maxQtyForSelected => UnitConverter.maxSellableUnits(
    baseStockQty: _remainingBaseStock,
    conversionQty: _selectedUnit.conversionQty,
  );

  @override
  void initState() {
    super.initState();
    _selectedUnit = widget.item.baseUnitEntry ?? widget.item.units.first;
  }

  void _selectUnit(ProductUnit unit) {
    final maxForUnit = UnitConverter.maxSellableUnits(
      baseStockQty: _remainingBaseStock,
      conversionQty: unit.conversionQty,
    );
    setState(() {
      _selectedUnit = unit;
      if (maxForUnit < 1) {
        _qty = 1;
      } else if (_qty > maxForUnit) {
        _qty = maxForUnit;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.item.product;
    final basePrice = widget.item.baseUnitEntry?.unitPrice ?? product.sellPrice;
    final maxQty = _maxQtyForSelected;
    final canAdd = maxQty >= 1 && _qty <= maxQty;
    final totalPrice = _selectedUnit.unitPrice * _qty;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Pilih Satuan Barang',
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
        const Divider(),
        const SizedBox(height: 12),
        Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: NataColors.primarySoft,
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.center,
              child: const Icon(
                LucideIcons.layers,
                color: NataColors.primary,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(product.name, style: NataTextStyles.title),
                  const SizedBox(height: 2),
                  Text(
                    'Stok tersedia: ${widget.item.formattedStockBreakdown}',
                    style: NataTextStyles.caption,
                  ),
                  if (widget.alreadyUsedBaseUnits > 0)
                    Text(
                      'Di keranjang: ${widget.alreadyUsedBaseUnits} ${product.baseUnit} · Sisa: $_remainingBaseStock ${product.baseUnit}',
                      style: NataTextStyles.caption.copyWith(
                        color: NataColors.primaryDark,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        for (final unit in widget.item.units) ...[
          Builder(
            builder: (context) {
              final selected = unit.unitId == _selectedUnit.unitId;
              final availablePacks = UnitConverter.maxSellableUnits(
                baseStockQty: _remainingBaseStock,
                conversionQty: unit.conversionQty,
              );
              final savings = unit.conversionQty > 1
                  ? UnitConverter.calculateSavings(
                      baseUnitPrice: basePrice,
                      conversionQty: unit.conversionQty,
                      unitPrice: unit.unitPrice,
                    )
                  : 0;
              final unitLabel = unit.isBase
                  ? '${unit.unitName} (Dasar)'
                  : unit.unitName;

              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: InkWell(
                  key: Key('unit_option_${unit.unitName}'),
                  borderRadius: BorderRadius.circular(NataRadius.button),
                  onTap: availablePacks > 0 ? () => _selectUnit(unit) : null,
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: availablePacks <= 0
                          ? NataColors.background
                          : (selected
                                ? NataColors.primarySoft
                                : NataColors.surface),
                      borderRadius: BorderRadius.circular(NataRadius.button),
                      border: Border.all(
                        color: selected
                            ? NataColors.primary
                            : NataColors.border,
                        width: selected ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: selected
                                ? NataColors.primary
                                : NataColors.surface,
                            border: Border.all(
                              color: selected
                                  ? NataColors.primary
                                  : NataColors.textMuted,
                              width: 1.6,
                            ),
                          ),
                          child: selected
                              ? const Icon(
                                  LucideIcons.check,
                                  size: 13,
                                  color: NataColors.surface,
                                )
                              : null,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                unitLabel,
                                style: NataTextStyles.title.copyWith(
                                  fontSize: 14,
                                  color: availablePacks <= 0
                                      ? NataColors.textMuted
                                      : (selected
                                            ? NataColors.primaryDark
                                            : NataColors.textPrimary),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                availablePacks <= 0
                                    ? 'Stok tidak cukup (butuh ${unit.conversionQty} ${product.baseUnit})'
                                    : (savings > 0
                                          ? 'Isi: ${unit.conversionQty} ${product.baseUnit} · Hemat ${formatRupiah(savings)}'
                                          : 'Isi: ${unit.conversionQty} ${product.baseUnit}'),
                                style: NataTextStyles.caption.copyWith(
                                  color: availablePacks <= 0
                                      ? NataColors.danger
                                      : (savings > 0
                                            ? NataColors.success
                                            : NataColors.textSecondary),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formatRupiah(unit.unitPrice),
                          style: NataTextStyles.price.copyWith(
                            color: selected
                                ? NataColors.primaryDark
                                : NataColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Jumlah', style: NataTextStyles.title),
                  Text(
                    'Maks. $maxQty ${_selectedUnit.unitName}',
                    style: NataTextStyles.caption,
                  ),
                ],
              ),
            ),
            IconButton(
              key: const Key('unit_qty_minus'),
              style: IconButton.styleFrom(
                backgroundColor: NataColors.background,
                side: const BorderSide(color: NataColors.border),
              ),
              onPressed: _qty > 1 ? () => setState(() => _qty--) : null,
              icon: const Icon(LucideIcons.minus, size: 18),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Text(
                '$_qty',
                key: const Key('unit_qty_value'),
                style: NataTextStyles.headline.copyWith(
                  fontFeatures: NataTextStyles.tabularFigures,
                ),
              ),
            ),
            IconButton(
              key: const Key('unit_qty_plus'),
              style: IconButton.styleFrom(
                backgroundColor: NataColors.primary,
                foregroundColor: NataColors.surface,
              ),
              onPressed: _qty < maxQty ? () => setState(() => _qty++) : null,
              icon: const Icon(LucideIcons.plus, size: 18),
            ),
          ],
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          key: const Key('unit_add_to_cart_button'),
          onPressed: canAdd
              ? () => Navigator.of(context)
                    .pop(UnitSelectionResult(unit: _selectedUnit, qty: _qty))
              : null,
          icon: const Icon(LucideIcons.shoppingCart, size: 18),
          label: Text(
            canAdd
                ? 'Tambah ke Keranjang · ${formatRupiah(totalPrice)}'
                : 'Stok Tidak Mencukupi',
          ),
        ),
      ],
    );
  }
}
