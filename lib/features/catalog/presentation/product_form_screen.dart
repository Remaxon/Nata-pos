import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../../data/local/database_provider.dart';
import '../../auth/providers/session_provider.dart';
import '../data/inventory_repository.dart';
import '../providers/product_search_provider.dart';
import 'barcode_single_scan_screen.dart';

/// Layar 15 — Form Tambah & Edit Barang:
/// - Barcode opsional + tombol Scan untuk isi kode
/// - Kategori, HPP (Harga Beli), Harga Jual Dasar
/// - Tabel multi-satuan dinamis (Base Unit + Renceng/Paket/Dus)
/// - Stok Awal/Saat Ini, Min. Stok, Expired Date
/// - Aksi Arsipkan Produk (soft-delete `is_archived = true` dengan konfirmasi)
class ProductFormScreen extends ConsumerStatefulWidget {
  const ProductFormScreen({
    super.key,
    this.existing,
  });

  final ProductWithUnits? existing;

  @override
  ConsumerState<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _EditableExtraUnit {
  _EditableExtraUnit({
    this.unitId,
    String unitName = '',
    String conversionQty = '',
    String unitPrice = '',
  })  : nameController = TextEditingController(text: unitName),
        conversionController = TextEditingController(text: conversionQty),
        priceController = TextEditingController(text: unitPrice);

  final String? unitId;
  final TextEditingController nameController;
  final TextEditingController conversionController;
  final TextEditingController priceController;

  void dispose() {
    nameController.dispose();
    conversionController.dispose();
    priceController.dispose();
  }
}

class _ProductFormScreenState extends ConsumerState<ProductFormScreen> {
  static const List<String> _defaultCategories = [
    'Sembako',
    'Minuman',
    'Kebutuhan',
    'Makanan Ringan',
    'Umum',
  ];

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _barcodeController;
  late final TextEditingController _baseUnitController;
  late final TextEditingController _costController;
  late final TextEditingController _sellController;
  late final TextEditingController _stockController;
  late final TextEditingController _minStockController;
  late final TextEditingController _expiredController;
  final List<_EditableExtraUnit> _extraUnits = [];

  late String _category;
  bool _saving = false;
  String? _errorMsg;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final product = widget.existing?.product;
    final storeDefaultMin =
        ref.read(sessionProvider).store?.minStockDefault ??
            NataConstants.defaultMinStock;

    _nameController = TextEditingController(text: product?.name ?? '');
    _barcodeController = TextEditingController(text: product?.barcode ?? '');
    _baseUnitController =
        TextEditingController(text: product?.baseUnit ?? 'Pcs');
    _costController =
        TextEditingController(text: product != null ? '${product.costPrice}' : '');
    _sellController =
        TextEditingController(text: product != null ? '${product.sellPrice}' : '');
    _stockController = TextEditingController(
      text: product != null ? '${product.stockQty}' : '0',
    );
    _minStockController = TextEditingController(
      text: product != null ? '${product.minStock}' : '$storeDefaultMin',
    );
    _expiredController =
        TextEditingController(text: product?.expiredDate ?? '');
    _category = product?.category ?? 'Sembako';

    if (widget.existing != null) {
      for (final unit in widget.existing!.units) {
        if (!unit.isBase) {
          _extraUnits.add(
            _EditableExtraUnit(
              unitId: unit.unitId,
              unitName: unit.unitName,
              conversionQty: '${unit.conversionQty}',
              unitPrice: '${unit.unitPrice}',
            ),
          );
        }
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _barcodeController.dispose();
    _baseUnitController.dispose();
    _costController.dispose();
    _sellController.dispose();
    _stockController.dispose();
    _minStockController.dispose();
    _expiredController.dispose();
    for (final u in _extraUnits) {
      u.dispose();
    }
    super.dispose();
  }

  Future<void> _scanBarcode() async {
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => const BarcodeSingleScanScreen(),
      ),
    );
    if (!mounted || code == null || code.isEmpty) return;
    setState(() => _barcodeController.text = code);
  }

  Future<void> _pickExpiredDate() async {
    final now = DateTime.now();
    final initial = DateTime.tryParse(_expiredController.text.trim()) ??
        now.add(const Duration(days: 180));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 10),
    );
    if (!mounted || picked == null) return;
    final yyyy = picked.year.toString().padLeft(4, '0');
    final mm = picked.month.toString().padLeft(2, '0');
    final dd = picked.day.toString().padLeft(2, '0');
    setState(() => _expiredController.text = '$yyyy-$mm-$dd');
  }

  void _addExtraUnitRow() {
    setState(() {
      _extraUnits.add(_EditableExtraUnit());
    });
  }

  void _removeExtraUnitRow(int index) {
    setState(() {
      final removed = _extraUnits.removeAt(index);
      removed.dispose();
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _saving) return;
    final session = ref.read(sessionProvider);
    if (session.storeId == null || session.activeUserId == null) return;

    final drafts = <ProductUnitDraft>[];
    for (var i = 0; i < _extraUnits.length; i++) {
      final row = _extraUnits[i];
      final uName = row.nameController.text.trim();
      final conv = int.tryParse(row.conversionController.text.trim());
      final price = int.tryParse(row.priceController.text.trim());
      if (uName.isEmpty || conv == null || conv < 2 || price == null) {
        setState(() {
          _errorMsg =
              'Periksa baris satuan tambahan #${i + 1}: isi nama, konversi (>= 2), dan harga jual.';
        });
        return;
      }
      drafts.add(
        ProductUnitDraft(
          unitId: row.unitId,
          unitName: uName,
          conversionQty: conv,
          unitPrice: price,
        ),
      );
    }

    setState(() {
      _saving = true;
      _errorMsg = null;
    });

    try {
      await ref.read(inventoryRepositoryProvider).saveProduct(
            SaveProductInput(
              storeId: session.storeId!,
              actorUserId: session.activeUserId!,
              actorRole: session.activeRole,
              productId: widget.existing?.product.productId,
              name: _nameController.text,
              barcode: _barcodeController.text,
              category: _category,
              baseUnit: _baseUnitController.text,
              costPrice: int.parse(_costController.text.trim()),
              sellPrice: int.parse(_sellController.text.trim()),
              stockQty: int.parse(_stockController.text.trim()),
              minStock: int.parse(_minStockController.text.trim()),
              expiredDate: _expiredController.text,
              extraUnits: drafts,
            ),
          );

      ref.invalidate(storeCatalogProvider);
      ref.invalidate(productSearchResultsProvider);

      if (mounted) Navigator.of(context).pop(true);
    } on InventoryValidationException catch (e) {
      if (mounted) setState(() => _errorMsg = e.message);
    } catch (e) {
      if (mounted) setState(() => _errorMsg = 'Gagal menyimpan barang: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _confirmArchive() async {
    final product = widget.existing?.product;
    final storeId = ref.read(sessionProvider).storeId;
    if (product == null || storeId == null || _saving) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Arsipkan Produk?'),
        content: Text(
          '"${product.name}" akan disembunyikan dari katalog Kasir & pencarian FTS5, tetapi riwayat transaksi & laporan laba lama tetap utuh.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            key: const Key('confirm_archive_product_button'),
            style: FilledButton.styleFrom(
              backgroundColor: NataColors.danger,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Arsipkan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);
    try {
      await ref.read(inventoryRepositoryProvider).archiveProduct(
            storeId: storeId,
            productId: product.productId,
          );
      ref.invalidate(storeCatalogProvider);
      ref.invalidate(productSearchResultsProvider);
      if (mounted) Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = <String>{..._defaultCategories, _category}.toList();
    final sellPreview = int.tryParse(_sellController.text.trim()) ?? 0;

    return Scaffold(
      backgroundColor: NataColors.background,
      appBar: AppBar(
        title: Text(_isEdit ? 'Edit Barang' : 'Tambah Barang'),
      ),
      body: SafeArea(
        top: false,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              MediaQuery.viewInsetsOf(context).bottom + 24,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_errorMsg != null) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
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
                      const SizedBox(height: 12),
                    ],
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('Informasi Produk', style: NataTextStyles.title),
                            const SizedBox(height: 12),
                            TextFormField(
                              key: const Key('product_form_name'),
                              controller: _nameController,
                              textCapitalization: TextCapitalization.words,
                              decoration: const InputDecoration(
                                labelText: 'Nama Barang *',
                                hintText: 'Contoh: Minyak Goreng 2L',
                              ),
                              validator: (v) => (v == null || v.trim().length < 2)
                                  ? 'Nama barang minimal 2 karakter'
                                  : null,
                            ),
                            const SizedBox(height: 12),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    key: const Key('product_form_barcode'),
                                    controller: _barcodeController,
                                    decoration: const InputDecoration(
                                      labelText: 'Barcode (Opsional)',
                                      hintText: 'Kosongkan jika non-barcode',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                FilledButton(
                                  key: const Key('product_form_scan_barcode'),
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(52, 52),
                                    padding: EdgeInsets.zero,
                                  ),
                                  onPressed: _scanBarcode,
                                  child: const Icon(
                                    LucideIcons.scanBarcode,
                                    size: 20,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: DropdownButtonFormField<String>(
                                    initialValue: _category,
                                    isExpanded: true,
                                    decoration: const InputDecoration(
                                      labelText: 'Kategori',
                                    ),
                                    items: categories
                                        .map(
                                          (c) => DropdownMenuItem(
                                            value: c,
                                            child: Text(c),
                                          ),
                                        )
                                        .toList(),
                                    onChanged: (v) {
                                      if (v != null) {
                                        setState(() => _category = v);
                                      }
                                    },
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextFormField(
                                    key: const Key('product_form_base_unit'),
                                    controller: _baseUnitController,
                                    onChanged: (_) => setState(() {}),
                                    decoration: const InputDecoration(
                                      labelText: 'Satuan Dasar *',
                                      hintText: 'Pcs / Botol / Karung',
                                    ),
                                    validator: (v) => (v == null || v.trim().isEmpty)
                                        ? 'Wajib diisi'
                                        : null,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    key: const Key('product_form_cost_price'),
                                    controller: _costController,
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    decoration: const InputDecoration(
                                      labelText: 'Harga Beli / HPP (Rp) *',
                                    ),
                                    validator: (v) => int.tryParse(v ?? '') == null
                                        ? 'Isi angka valid'
                                        : null,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextFormField(
                                    key: const Key('product_form_sell_price'),
                                    controller: _sellController,
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    onChanged: (_) => setState(() {}),
                                    decoration: const InputDecoration(
                                      labelText: 'Harga Jual (Rp) *',
                                    ),
                                    validator: (v) => int.tryParse(v ?? '') == null
                                        ? 'Isi angka valid'
                                        : null,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Tabel Multi-Satuan Dinamis
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Satuan & Harga Bertingkat',
                                    style: NataTextStyles.title,
                                  ),
                                ),
                                TextButton.icon(
                                  key: const Key('add_extra_unit_button'),
                                  onPressed: _addExtraUnitRow,
                                  icon: const Icon(LucideIcons.plus, size: 16),
                                  label: const Text('Tambah Satuan'),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: NataColors.primarySoft,
                                borderRadius:
                                    BorderRadius.circular(NataRadius.input),
                                border:
                                    Border.all(color: NataColors.primaryBorder),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: Text(
                                      '${_baseUnitController.text.trim().isEmpty ? 'Pcs' : _baseUnitController.text.trim()} (Dasar)',
                                      style: NataTextStyles.body.copyWith(
                                        fontWeight: FontWeight.w700,
                                        color: NataColors.primaryDark,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 2,
                                    child: Text(
                                      'Isi: 1',
                                      style: NataTextStyles.caption.copyWith(
                                        color: NataColors.primaryDark,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    formatRupiah(sellPreview),
                                    style: NataTextStyles.price.copyWith(
                                      color: NataColors.primaryDark,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (_extraUnits.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              for (var i = 0; i < _extraUnits.length; i++) ...[
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        flex: 3,
                                        child: TextFormField(
                                          key: Key('extra_unit_name_$i'),
                                          controller:
                                              _extraUnits[i].nameController,
                                          decoration: const InputDecoration(
                                            labelText: 'Satuan',
                                            hintText: 'Renceng / Dus',
                                            isDense: true,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        flex: 2,
                                        child: TextFormField(
                                          key: Key('extra_unit_conv_$i'),
                                          controller: _extraUnits[i]
                                              .conversionController,
                                          keyboardType: TextInputType.number,
                                          inputFormatters: [
                                            FilteringTextInputFormatter
                                                .digitsOnly,
                                          ],
                                          decoration: const InputDecoration(
                                            labelText: 'Isi',
                                            hintText: '12',
                                            isDense: true,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        flex: 3,
                                        child: TextFormField(
                                          key: Key('extra_unit_price_$i'),
                                          controller:
                                              _extraUnits[i].priceController,
                                          keyboardType: TextInputType.number,
                                          inputFormatters: [
                                            FilteringTextInputFormatter
                                                .digitsOnly,
                                          ],
                                          decoration: const InputDecoration(
                                            labelText: 'Harga (Rp)',
                                            hintText: '390000',
                                            isDense: true,
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Hapus satuan',
                                        onPressed: () =>
                                            _removeExtraUnitRow(i),
                                        icon: const Icon(
                                          LucideIcons.trash2,
                                          size: 18,
                                          color: NataColors.danger,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Stok, Min Stok, & Tanggal Expired
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Stok & Kedaluwarsa',
                              style: NataTextStyles.title,
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    key: const Key('product_form_stock'),
                                    controller: _stockController,
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    decoration: InputDecoration(
                                      labelText:
                                          _isEdit ? 'Stok Saat Ini *' : 'Stok Awal *',
                                    ),
                                    validator: (v) => int.tryParse(v ?? '') == null
                                        ? 'Angka valid'
                                        : null,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextFormField(
                                    key: const Key('product_form_min_stock'),
                                    controller: _minStockController,
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    decoration: const InputDecoration(
                                      labelText: 'Min. Stok *',
                                    ),
                                    validator: (v) => int.tryParse(v ?? '') == null
                                        ? 'Angka valid'
                                        : null,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              key: const Key('product_form_expired'),
                              controller: _expiredController,
                              readOnly: true,
                              onTap: _pickExpiredDate,
                              decoration: InputDecoration(
                                labelText: 'Tanggal Expired (Opsional)',
                                hintText: 'Pilih tanggal YYYY-MM-DD',
                                prefixIcon: const Icon(
                                  LucideIcons.calendar,
                                  size: 18,
                                  color: NataColors.textMuted,
                                ),
                                suffixIcon: _expiredController.text.isNotEmpty
                                    ? IconButton(
                                        tooltip: 'Hapus tanggal',
                                        onPressed: () => setState(
                                          () => _expiredController.clear(),
                                        ),
                                        icon: const Icon(
                                          LucideIcons.x,
                                          size: 18,
                                          color: NataColors.textMuted,
                                        ),
                                      )
                                    : null,
                              ),
                            ),
                          ],
                        ),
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
                      child: Row(
                        children: [
                          const Icon(
                            LucideIcons.shieldCheck,
                            size: 18,
                            color: NataColors.primaryDark,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Semua perubahan harga & stok oleh Master maupun Kasir otomatis direkam ke stock_price_logs (BR-02).',
                              style: NataTextStyles.caption.copyWith(
                                color: NataColors.primaryDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      key: const Key('product_form_save_button'),
                      onPressed: _saving ? null : _save,
                      icon: const Icon(LucideIcons.check, size: 18),
                      label: Text(_saving ? 'Menyimpan...' : 'Simpan Barang'),
                    ),
                    if (_isEdit) ...[
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        key: const Key('product_form_archive_button'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: NataColors.danger,
                          backgroundColor: NataColors.dangerBg,
                          side: const BorderSide(color: NataColors.danger),
                        ),
                        onPressed: _saving ? null : _confirmArchive,
                        icon: const Icon(LucideIcons.archive, size: 18),
                        label: const Text('Arsipkan Produk (Soft-Delete)'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
