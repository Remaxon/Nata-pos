import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/local/daos/product_dao.dart';
import '../../../data/local/database_provider.dart';
import '../../auth/providers/session_provider.dart';
import '../../cloud/providers/cloud_sync_provider.dart';
import '../../profile/providers/profile_providers.dart';
import '../data/inventory_repository.dart';
import '../providers/product_search_provider.dart';
import 'barcode_single_scan_screen.dart';
import 'bulk_product_import_screen.dart';

/// Layar 15 — Form Tambah & Edit Barang:
/// - Barcode opsional + tombol Scan untuk isi kode
/// - Kategori, HPP (Harga Beli), Harga Jual Dasar
/// - Tabel multi-satuan dinamis (Base Unit + Renceng/Paket/Dus)
/// - Stok Awal/Saat Ini, Min. Stok, Expired Date
/// - Aksi Arsipkan Produk (soft-delete `is_archived = true` dengan konfirmasi)
class ProductFormScreen extends ConsumerStatefulWidget {
  const ProductFormScreen({super.key, this.existing});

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
  }) : nameController = TextEditingController(text: unitName),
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
  final _scrollController = ScrollController();
  final _nameFocusNode = FocusNode();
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
  int _savedInSessionCount = 0;
  String? _lastSavedProductName;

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
    _baseUnitController = TextEditingController(
      text: product?.baseUnit ?? 'Pcs',
    );
    _costController = TextEditingController(
      text: product != null ? '${product.costPrice}' : '',
    );
    _sellController = TextEditingController(
      text: product != null ? '${product.sellPrice}' : '',
    );
    _stockController = TextEditingController(
      text: product != null ? '${product.stockQty}' : '0',
    );
    _minStockController = TextEditingController(
      text: product != null ? '${product.minStock}' : '$storeDefaultMin',
    );
    _expiredController = TextEditingController(
      text: product?.expiredDate ?? '',
    );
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
    _scrollController.dispose();
    _nameFocusNode.dispose();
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
    final initial =
        DateTime.tryParse(_expiredController.text.trim()) ??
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
    final removed = _extraUnits[index];
    setState(() {
      _extraUnits.removeAt(index);
    });
    // Tunda dispose sampai frame rebuild selesai agar TextFormField tidak
    // memakai controller yang sudah didispose saat unmount.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      removed.dispose();
    });
  }

  void _resetFormForNextProduct(String savedName) {
    final oldExtras = List<_EditableExtraUnit>.from(_extraUnits);
    final keptCategory = _category;
    final keptBaseUnit = _baseUnitController.text.trim().isEmpty
        ? 'Pcs'
        : _baseUnitController.text.trim();
    final keptMinStock = _minStockController.text.trim();

    // Bersihkan status validasi form dulu, lalu pulihkan nilai yang ingin dipertahankan
    // agar FormState.reset() tidak mengembalikan controller ke teks awal initState.
    _formKey.currentState?.reset();

    setState(() {
      _savedInSessionCount++;
      _lastSavedProductName = savedName;
      _errorMsg = null;
      _category = keptCategory;
      _nameController.clear();
      _barcodeController.clear();
      _baseUnitController.text = keptBaseUnit;
      _costController.clear();
      _sellController.clear();
      _stockController.text = '0';
      _minStockController.text = keptMinStock;
      _expiredController.clear();
      _extraUnits.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final u in oldExtras) {
        u.dispose();
      }
      if (!mounted) return;
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
      _nameFocusNode.requestFocus();
    });
  }

  Future<void> _openBulkImport() async {
    final imported = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => const BulkProductImportScreen(),
      ),
    );
    if (imported == true && mounted) {
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _save({bool stayOnForm = false}) async {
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
      final savedName = _nameController.text.trim();
      await ref
          .read(inventoryRepositoryProvider)
          .saveProduct(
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
      ref.invalidate(activityLogsProvider);
      ref.invalidate(monthlyProfitLossProvider);
      await ref.read(cloudSyncProvider.notifier).refreshStatus();

      if (!mounted) return;
      if (stayOnForm && !_isEdit) {
        _resetFormForNextProduct(savedName);
      } else {
        Navigator.of(context).pop(true);
      }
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
          '"${product.name}" akan disembunyikan dari katalog Kasir & pencarian produk, tetapi riwayat transaksi & laporan laba lama tetap utuh.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            key: const Key('confirm_archive_product_button'),
            style: FilledButton.styleFrom(backgroundColor: NataColors.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Arsipkan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);
    try {
      await ref
          .read(inventoryRepositoryProvider)
          .archiveProduct(storeId: storeId, productId: product.productId);
      ref.invalidate(storeCatalogProvider);
      ref.invalidate(productSearchResultsProvider);
      ref.invalidate(activityLogsProvider);
      ref.invalidate(monthlyProfitLossProvider);
      await ref.read(cloudSyncProvider.notifier).refreshStatus();
      if (mounted) Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = <String>{..._defaultCategories, _category}.toList();

    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop(_savedInSessionCount > 0);
        }
      },
      child: Scaffold(
        backgroundColor: NataColors.background,
        appBar: AppBar(
          title: Text(_isEdit ? 'Edit Barang' : 'Tambah Barang'),
          actions: [
            if (!_isEdit)
              TextButton.icon(
                key: const Key('product_form_import_excel_button'),
                style: TextButton.styleFrom(
                  foregroundColor: NataColors.surface,
                ),
                onPressed: _saving ? null : _openBulkImport,
                icon: const Icon(LucideIcons.fileSpreadsheet, size: 18),
                label: const Text('Import'),
              ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              controller: _scrollController,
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
                      if (_savedInSessionCount > 0) ...[
                        Container(
                          key: const Key('product_form_session_saved_banner'),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: NataColors.successBg,
                            border: Border.all(color: NataColors.success),
                            borderRadius: BorderRadius.circular(
                              NataRadius.button,
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                LucideIcons.circleCheck,
                                size: 18,
                                color: NataColors.success,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '$_savedInSessionCount barang tersimpan di sesi ini · Terakhir: ${_lastSavedProductName ?? '-'}',
                                  style: NataTextStyles.caption.copyWith(
                                    color: NataColors.success,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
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
                            Text(
                              'Informasi Produk',
                              style: NataTextStyles.title,
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              key: const Key('product_form_name'),
                              focusNode: _nameFocusNode,
                              controller: _nameController,
                              textCapitalization: TextCapitalization.words,
                              decoration: const InputDecoration(
                                labelText: 'Nama Barang *',
                                hintText: 'Contoh: Minyak Goreng 2L',
                              ),
                              validator: (v) =>
                                  (v == null || v.trim().length < 2)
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
                                    decoration: const InputDecoration(
                                      labelText: 'Satuan Dasar *',
                                      hintText: 'Pcs / Botol / Karung',
                                    ),
                                    validator: (v) =>
                                        (v == null || v.trim().isEmpty)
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
                                    validator: (v) =>
                                        int.tryParse(v ?? '') == null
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
                                    decoration: const InputDecoration(
                                      labelText: 'Harga Jual (Rp) *',
                                    ),
                                    validator: (v) =>
                                        int.tryParse(v ?? '') == null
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
                            Text(
                              'Satuan & Harga Bertingkat',
                              style: NataTextStyles.title,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Satuan dasar mengikuti input di atas. Tambahkan satuan jual lain (mis. Renceng, Pack, atau Dus) bila ada.',
                              style: NataTextStyles.caption,
                            ),
                            if (_extraUnits.isNotEmpty) ...[
                              const SizedBox(height: 12),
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
                                        onPressed: () => _removeExtraUnitRow(i),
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
                            ] else
                              const SizedBox(height: 12),
                            OutlinedButton.icon(
                              key: const Key('add_extra_unit_button'),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: NataColors.primarySoft,
                                foregroundColor: NataColors.primaryDark,
                                side: const BorderSide(
                                  color: NataColors.primaryBorder,
                                  width: 1.2,
                                ),
                                minimumSize: const Size(
                                  double.infinity,
                                  NataConstants.minTouchTarget,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                              ),
                              onPressed: _addExtraUnitRow,
                              icon: const Icon(LucideIcons.plus, size: 18),
                              label: const Text('Tambah Satuan Bertingkat'),
                            ),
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
                                      labelText: _isEdit
                                          ? 'Stok Saat Ini *'
                                          : 'Stok Awal *',
                                    ),
                                    validator: (v) =>
                                        int.tryParse(v ?? '') == null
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
                                    validator: (v) =>
                                        int.tryParse(v ?? '') == null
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
                              'Setiap perubahan harga dan stok tercatat otomatis di log aktivitas toko.',
                              style: NataTextStyles.caption.copyWith(
                                color: NataColors.primaryDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (!_isEdit) ...[
                      FilledButton.icon(
                        key: const Key('product_form_save_and_add_more_button'),
                        onPressed: _saving
                            ? null
                            : () => _save(stayOnForm: true),
                        icon: const Icon(LucideIcons.plus, size: 18),
                        label: Text(
                          _saving ? 'Menyimpan...' : 'Simpan & Tambah Lagi',
                        ),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        key: const Key('product_form_save_button'),
                        onPressed: _saving
                            ? null
                            : () => _save(stayOnForm: false),
                        icon: const Icon(LucideIcons.check, size: 18),
                        label: Text(
                          _saving ? 'Menyimpan...' : 'Simpan & Selesai',
                        ),
                      ),
                    ] else ...[
                      FilledButton.icon(
                        key: const Key('product_form_save_button'),
                        onPressed: _saving
                            ? null
                            : () => _save(stayOnForm: false),
                        icon: const Icon(LucideIcons.check, size: 18),
                        label: Text(_saving ? 'Menyimpan...' : 'Simpan Barang'),
                      ),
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
                        label: const Text('Arsipkan Produk'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }
}
