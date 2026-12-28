import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/local/database_provider.dart';
import '../../auth/providers/session_provider.dart';
import '../../cloud/providers/cloud_sync_provider.dart';
import '../../profile/providers/profile_providers.dart';
import '../providers/product_search_provider.dart';
import '../services/bulk_product_import_service.dart';

enum _PreviewFilter { all, valid, issues }

/// Layar Import Barang Massal dari file Excel (`.xlsx`) atau CSV (`.csv`).
///
/// - Dapat diakses oleh Master & Kasir dari Tab Barang (atau shortcut Form Barang).
/// - Menyediakan Template Excel `.xlsx` resmi (100% offline, dibagikan via Share Sheet).
/// - Menampilkan pratinjau & validasi per baris (Siap Impor / Duplikat / Error).
/// - Baris duplikat selalu dilewati tanpa menimpa data barang lama.
/// - Penyimpanan dilakukan dalam 1 transaksi ACID + audit log `BR-02`.
class BulkProductImportScreen extends ConsumerStatefulWidget {
  const BulkProductImportScreen({super.key, this.initialParseResult});

  /// Opsional untuk pengujian widget test agar pratinjau dapat langsung diuji.
  final BulkImportParseResult? initialParseResult;

  @override
  ConsumerState<BulkProductImportScreen> createState() =>
      _BulkProductImportScreenState();
}

class _BulkProductImportScreenState
    extends ConsumerState<BulkProductImportScreen> {
  BulkImportParseResult? _parseResult;
  _PreviewFilter _filter = _PreviewFilter.all;
  bool _sharingTemplate = false;
  bool _pickingFile = false;
  bool _committing = false;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    _parseResult = widget.initialParseResult;
  }

  Future<void> _downloadTemplate() async {
    if (_sharingTemplate) return;
    setState(() {
      _sharingTemplate = true;
      _statusMessage = null;
    });

    try {
      final defaultMin =
          ref.read(sessionProvider).store?.minStockDefault ??
          NataConstants.defaultMinStock;
      await BulkProductImportService.shareTemplateExcel(
        defaultMinStock: defaultMin,
      );
      if (!mounted) return;
      setState(() {
        _statusMessage =
            'Template Excel siap. Simpan atau buka di Excel/WPS/Google Sheets, lalu pilih kembali di bawah.';
        _statusIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Gagal menyiapkan template Excel: $e';
        _statusIsError = true;
      });
    } finally {
      if (mounted) setState(() => _sharingTemplate = false);
    }
  }

  Future<void> _pickFile() async {
    if (_pickingFile || _committing) return;
    final session = ref.read(sessionProvider);
    final storeId = session.storeId;
    if (storeId == null) return;

    setState(() {
      _pickingFile = true;
      _statusMessage = null;
    });

    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['xlsx', 'csv'],
      );
      if (picked.isEmpty) {
        if (mounted) setState(() => _pickingFile = false);
        return;
      }

      final file = picked.single;
      final filePath = file.path;
      if (filePath == null || filePath.trim().isEmpty) {
        if (!mounted) return;
        setState(() {
          _statusMessage = 'Lokasi file tidak dapat dibaca oleh perangkat.';
          _statusIsError = true;
        });
        return;
      }
      final bytes = await File(filePath).readAsBytes();
      if (bytes.isEmpty) {
        if (!mounted) return;
        setState(() {
          _statusMessage = 'Isi file tidak dapat dibaca atau kosong.';
          _statusIsError = true;
        });
        return;
      }

      final existingProducts = await ref
          .read(productDaoProvider)
          .getActiveProducts(storeId);
      final defaultMin =
          session.store?.minStockDefault ?? NataConstants.defaultMinStock;

      final result = BulkProductImportService.parseBytes(
        bytes: bytes,
        fileName: file.name,
        existingActiveProducts: existingProducts,
        defaultMinStock: defaultMin,
      );

      if (!mounted) return;
      setState(() {
        _parseResult = result;
        _filter = _PreviewFilter.all;
        if (result.fatalError != null) {
          _statusMessage = result.fatalError;
          _statusIsError = true;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Gagal membaca file: $e';
        _statusIsError = true;
      });
    } finally {
      if (mounted) setState(() => _pickingFile = false);
    }
  }

  Future<void> _commitImport() async {
    final parsed = _parseResult;
    if (parsed == null || parsed.validDrafts.isEmpty || _committing) return;
    final session = ref.read(sessionProvider);
    if (session.storeId == null || session.activeUserId == null) return;

    setState(() {
      _committing = true;
      _statusMessage = null;
    });

    try {
      final result = await ref
          .read(inventoryRepositoryProvider)
          .importProductsBatch(
            storeId: session.storeId!,
            actorUserId: session.activeUserId!,
            actorRole: session.activeRole,
            drafts: parsed.validDrafts,
          );

      ref.invalidate(storeCatalogProvider);
      ref.invalidate(productSearchResultsProvider);
      ref.invalidate(activityLogsProvider);
      ref.invalidate(monthlyProfitLossProvider);
      await ref.read(cloudSyncProvider.notifier).refreshStatus();

      if (!mounted) return;
      final totalDuplicate =
          parsed.duplicateCount + result.skippedDuplicateCount;

      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Impor Barang Selesai'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${result.importedCount} barang baru berhasil ditambahkan ke katalog.',
                style: NataTextStyles.body,
              ),
              if (totalDuplicate > 0) ...[
                const SizedBox(height: 6),
                Text(
                  '$totalDuplicate baris dilewati karena duplikat (data lama tetap aman).',
                  style: NataTextStyles.caption.copyWith(
                    color: NataColors.warning,
                  ),
                ),
              ],
              if (parsed.invalidCount > 0) ...[
                const SizedBox(height: 4),
                Text(
                  '${parsed.invalidCount} baris dilewati karena format tidak valid.',
                  style: NataTextStyles.caption.copyWith(
                    color: NataColors.danger,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            FilledButton(
              key: const Key('bulk_import_done_dialog_button'),
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Selesai'),
            ),
          ],
        ),
      );

      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Gagal menyimpan impor barang: $e';
        _statusIsError = true;
      });
    } finally {
      if (mounted) setState(() => _committing = false);
    }
  }

  List<BulkImportPreviewRow> _filteredRows(BulkImportParseResult parsed) {
    return switch (_filter) {
      _PreviewFilter.all => parsed.rows,
      _PreviewFilter.valid => parsed.validRows,
      _PreviewFilter.issues => parsed.rows
          .where((r) => r.status != BulkImportRowStatus.valid)
          .toList(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final parsed = _parseResult;
    final visibleRows = parsed == null
        ? const <BulkImportPreviewRow>[]
        : _filteredRows(parsed);

    return Scaffold(
      backgroundColor: NataColors.background,
      appBar: AppBar(title: const Text('Import Barang Massal')),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount:
                    1 +
                    (parsed != null && parsed.fatalError == null
                        ? (visibleRows.isEmpty ? 1 : visibleRows.length)
                        : 0),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_statusMessage != null) ...[
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: _statusIsError
                                  ? NataColors.dangerBg
                                  : NataColors.primarySoft,
                              borderRadius: BorderRadius.circular(
                                NataRadius.button,
                              ),
                              border: Border.all(
                                color: _statusIsError
                                    ? NataColors.danger
                                    : NataColors.primaryBorder,
                              ),
                            ),
                            child: Text(
                              _statusMessage!,
                              style: NataTextStyles.caption.copyWith(
                                color: _statusIsError
                                    ? NataColors.danger
                                    : NataColors.primaryDark,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],

                        // Kartu Panduan & Aksi Template + Pilih File
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        color: NataColors.primarySoft,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      alignment: Alignment.center,
                                      child: const Icon(
                                        LucideIcons.fileSpreadsheet,
                                        color: NataColors.primary,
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
                                            'Impor dari Excel (.xlsx) atau CSV',
                                            style: NataTextStyles.title,
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            'Tambah puluhan hingga ratusan barang sekaligus. Barang duplikat otomatis dilewati.',
                                            style: NataTextStyles.caption,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 14),
                                OutlinedButton.icon(
                                  key: const Key('bulk_import_template_button'),
                                  onPressed: _sharingTemplate
                                      ? null
                                      : _downloadTemplate,
                                  icon: const Icon(
                                    LucideIcons.download,
                                    size: 18,
                                  ),
                                  label: Text(
                                    _sharingTemplate
                                        ? 'Menyiapkan Template...'
                                        : 'Unduh / Bagikan Template Excel',
                                  ),
                                ),
                                const SizedBox(height: 10),
                                FilledButton.icon(
                                  key: const Key(
                                    'bulk_import_pick_file_button',
                                  ),
                                  onPressed: (_pickingFile || _committing)
                                      ? null
                                      : _pickFile,
                                  icon: const Icon(
                                    LucideIcons.upload,
                                    size: 18,
                                  ),
                                  label: Text(
                                    _pickingFile
                                        ? 'Membaca File...'
                                        : (parsed == null
                                              ? 'Pilih File Excel / CSV'
                                              : 'Ganti File Excel / CSV'),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'Kolom wajib: Nama, Harga Beli, Harga Jual, Stok Awal. Kolom opsional: Satuan Dasar, Kategori, Barcode, Min. Stok, Expired (YYYY-MM-DD).',
                                  style: NataTextStyles.caption,
                                ),
                              ],
                            ),
                          ),
                        ),

                        if (parsed != null && parsed.fatalError == null) ...[
                          const SizedBox(height: 14),
                          Text(
                            'Pratinjau: ${parsed.fileName}',
                            style: NataTextStyles.title,
                          ),
                          const SizedBox(height: 8),

                          // Ringkasan 3 Status
                          Row(
                            children: [
                              Expanded(
                                child: _SummaryStatBox(
                                  key: const Key('bulk_import_stat_valid'),
                                  label: 'Siap Impor',
                                  value: '${parsed.validCount}',
                                  bg: NataColors.successBg,
                                  fg: NataColors.success,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _SummaryStatBox(
                                  key: const Key('bulk_import_stat_duplicate'),
                                  label: 'Duplikat',
                                  value: '${parsed.duplicateCount}',
                                  bg: NataColors.warningBg,
                                  fg: NataColors.warning,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _SummaryStatBox(
                                  key: const Key('bulk_import_stat_invalid'),
                                  label: 'Error',
                                  value: '${parsed.invalidCount}',
                                  bg: NataColors.dangerBg,
                                  fg: NataColors.danger,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),

                          // Filter Pratinjau
                          SegmentedButton<_PreviewFilter>(
                            showSelectedIcon: false,
                            segments: [
                              ButtonSegment<_PreviewFilter>(
                                value: _PreviewFilter.all,
                                label: Text('Semua (${parsed.totalRows})'),
                              ),
                              ButtonSegment<_PreviewFilter>(
                                value: _PreviewFilter.valid,
                                label: Text('Valid (${parsed.validCount})'),
                              ),
                              ButtonSegment<_PreviewFilter>(
                                value: _PreviewFilter.issues,
                                label: Text(
                                  'Lewati (${parsed.duplicateCount + parsed.invalidCount})',
                                ),
                              ),
                            ],
                            selected: {_filter},
                            onSelectionChanged: (sel) =>
                                setState(() => _filter = sel.first),
                          ),
                          const SizedBox(height: 12),
                        ],
                      ],
                    );
                  }

                  if (visibleRows.isEmpty) {
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          'Tidak ada baris pada filter ini.',
                          textAlign: TextAlign.center,
                          style: NataTextStyles.caption,
                        ),
                      ),
                    );
                  }

                  final row = visibleRows[index - 1];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _PreviewRowCard(row: row),
                  );
                },
              ),
            ),

            // Sticky Bottom Bar Konfirmasi Impor (Edge-to-Edge SafeArea)
            if (parsed != null && parsed.fatalError == null)
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                decoration: const BoxDecoration(
                  color: NataColors.surface,
                  border: Border(top: BorderSide(color: NataColors.border)),
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const Key('bulk_import_commit_button'),
                    onPressed: (parsed.validCount == 0 || _committing)
                        ? null
                        : _commitImport,
                    icon: const Icon(LucideIcons.check, size: 18),
                    label: Text(
                      _committing
                          ? 'Menyimpan ke Katalog...'
                          : (parsed.validCount == 0
                                ? 'Tidak Ada Barang Valid untuk Diimpor'
                                : 'Impor ${parsed.validCount} Barang Valid'),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SummaryStatBox extends StatelessWidget {
  const _SummaryStatBox({
    super.key,
    required this.label,
    required this.value,
    required this.bg,
    required this.fg,
  });

  final String label;
  final String value;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(NataRadius.button),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: NataTextStyles.headline.copyWith(
              color: fg,
              fontFeatures: NataTextStyles.tabularFigures,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: NataTextStyles.caption.copyWith(color: fg),
          ),
        ],
      ),
    );
  }
}

class _PreviewRowCard extends StatelessWidget {
  const _PreviewRowCard({required this.row});

  final BulkImportPreviewRow row;

  @override
  Widget build(BuildContext context) {
    final (badgeLabel, bg, fg) = switch (row.status) {
      BulkImportRowStatus.valid => (
        'Siap Impor',
        NataColors.successBg,
        NataColors.success,
      ),
      BulkImportRowStatus.duplicate => (
        'Duplikat',
        NataColors.warningBg,
        NataColors.warning,
      ),
      BulkImportRowStatus.invalid => (
        'Error',
        NataColors.dangerBg,
        NataColors.danger,
      ),
    };
    final draft = row.draft;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    'Baris #${row.rowNumber} · ${row.rawName}',
                    style: NataTextStyles.title,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(NataRadius.pill),
                  ),
                  child: Text(
                    badgeLabel,
                    style: NataTextStyles.caption.copyWith(color: fg),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            if (draft != null)
              Text(
                'Beli ${formatRupiah(draft.costPrice)} · Jual ${formatRupiah(draft.sellPrice)} · Stok ${draft.stockQty} ${draft.baseUnit} · ${draft.category}',
                style: NataTextStyles.caption,
              )
            else
              Text(
                row.message,
                style: NataTextStyles.caption.copyWith(color: fg),
              ),
            if (draft != null && draft.barcode != null) ...[
              const SizedBox(height: 2),
              Text(
                'Barcode: ${draft.barcode}',
                style: NataTextStyles.caption.copyWith(
                  color: NataColors.textMuted,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
