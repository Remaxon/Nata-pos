import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/nata_bottom_sheet.dart';
import '../../../../data/local/daos/product_dao.dart';
import '../../../../data/local/database_provider.dart';
import '../../../auth/providers/session_provider.dart';
import '../../../catalog/providers/product_search_provider.dart';
import '../../../cloud/providers/cloud_sync_provider.dart';

/// Modal bottom sheet "Tambah Produk Cepat" (Edge-to-Edge SafeArea Android 15/16).
///
/// Dipanggil dari tombol cepat **"Tambah Produk Ini"** saat barcode belum
/// terdaftar di Mode Scan Berkelanjutan, atau **"Tambah sebagai Barang Baru"**
/// saat pencarian nihil di Search Bar Kasir.
Future<ProductWithUnits?> showQuickAddProductSheet({
  required BuildContext context,
  required WidgetRef ref,
  String? initialBarcode,
  String? initialName,
}) {
  return showNataModalBottomSheet<ProductWithUnits>(
    context: context,
    builder: (_) => _QuickAddProductBody(
      initialBarcode: initialBarcode,
      initialName: initialName,
    ),
  );
}

class _QuickAddProductBody extends ConsumerStatefulWidget {
  const _QuickAddProductBody({this.initialBarcode, this.initialName});

  final String? initialBarcode;
  final String? initialName;

  @override
  ConsumerState<_QuickAddProductBody> createState() =>
      _QuickAddProductBodyState();
}

class _QuickAddProductBodyState extends ConsumerState<_QuickAddProductBody> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _barcodeController;
  final _costController = TextEditingController();
  final _sellController = TextEditingController();
  final _stockController = TextEditingController(text: '10');
  final _baseUnitController = TextEditingController(text: 'Pcs');
  String _category = 'Sembako';
  bool _saving = false;
  String? _errorMsg;

  static const _categories = ['Sembako', 'Minuman', 'Kebutuhan', 'Umum'];

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName ?? '');
    _barcodeController = TextEditingController(
      text: widget.initialBarcode ?? '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _barcodeController.dispose();
    _costController.dispose();
    _sellController.dispose();
    _stockController.dispose();
    _baseUnitController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _saving) return;
    final session = ref.read(sessionProvider);
    if (session.storeId == null || session.activeUserId == null) return;

    setState(() {
      _saving = true;
      _errorMsg = null;
    });

    try {
      final created = await ref
          .read(checkoutRepositoryProvider)
          .createQuickProduct(
            storeId: session.storeId!,
            actorUserId: session.activeUserId!,
            actorRole: session.activeRole,
            name: _nameController.text,
            barcode: _barcodeController.text,
            category: _category,
            baseUnit: _baseUnitController.text,
            costPrice: int.parse(_costController.text.trim()),
            sellPrice: int.parse(_sellController.text.trim()),
            stockQty: int.parse(_stockController.text.trim()),
          );
      ref.invalidate(storeCatalogProvider);
      ref.invalidate(productSearchResultsProvider);
      await ref.read(cloudSyncProvider.notifier).refreshStatus();
      if (mounted) Navigator.of(context).pop(created);
    } catch (e) {
      if (mounted) {
        setState(() => _errorMsg = e.toString());
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Tambah Produk Cepat', style: NataTextStyles.headline),
          const SizedBox(height: 4),
          Text(
            'Produk langsung tersimpan di katalog dan siap dijual.',
            style: NataTextStyles.caption,
          ),
          const SizedBox(height: 14),
          if (_errorMsg != null) ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: NataColors.dangerBg,
                borderRadius: BorderRadius.circular(NataRadius.input),
              ),
              child: Text(
                _errorMsg!,
                style: NataTextStyles.caption.copyWith(
                  color: NataColors.danger,
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          TextFormField(
            key: const Key('quick_product_name'),
            controller: _nameController,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Nama Produk *',
              hintText: 'Contoh: Kecap Bango 520ml',
            ),
            validator: (v) => (v == null || v.trim().length < 2)
                ? 'Nama produk minimal 2 karakter'
                : null,
          ),
          const SizedBox(height: 10),
          TextFormField(
            key: const Key('quick_product_barcode'),
            controller: _barcodeController,
            decoration: const InputDecoration(
              labelText: 'Barcode (Opsional)',
              hintText: 'Kosongkan untuk barang non-barcode',
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _category,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Kategori'),
                  items: _categories
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _category = v);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextFormField(
                  controller: _baseUnitController,
                  decoration: const InputDecoration(
                    labelText: 'Satuan Dasar *',
                    hintText: 'Pcs / Botol',
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Wajib diisi' : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  key: const Key('quick_product_cost'),
                  controller: _costController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Harga Modal (Rp) *',
                  ),
                  validator: (v) =>
                      int.tryParse(v ?? '') == null ? 'Angka valid' : null,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextFormField(
                  key: const Key('quick_product_sell'),
                  controller: _sellController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Harga Jual (Rp) *',
                  ),
                  validator: (v) =>
                      int.tryParse(v ?? '') == null ? 'Angka valid' : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextFormField(
            key: const Key('quick_product_stock'),
            controller: _stockController,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(labelText: 'Stok Awal *'),
            validator: (v) =>
                int.tryParse(v ?? '') == null ? 'Masukkan stok awal' : null,
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('quick_product_save_button'),
            onPressed: _saving ? null : _submit,
            child: Text(
              _saving ? 'Menyimpan...' : 'Simpan & Tambah ke Keranjang',
            ),
          ),
        ],
      ),
    );
  }
}
