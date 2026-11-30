import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/nata_bottom_sheet.dart';
import '../../../../data/local/database_provider.dart';
import '../../../auth/domain/rbac_guard.dart';
import '../../../auth/providers/session_provider.dart';
import '../../../catalog/providers/product_search_provider.dart';
import '../../../pos/services/receipt_formatter.dart';
import '../../data/transaction_repository.dart';
import '../../providers/transactions_provider.dart';

/// Modal Detail Transaksi (Edge-to-Edge SafeArea Android 15/16).
///
/// - **Role Kasir**: murni Read-Only (rincian item, cetak ulang struk, kirim WA;
///   tanpa tombol atau form Void).
/// - **Role Master**: seluruh fitur Kasir + rincian HPP Snapshot + aksi
///   **Batalkan Transaksi (Void)** dengan alasan wajib min. 5 karakter &
///   proteksi anti-double-void.
Future<bool?> showTransactionDetailSheet({
  required BuildContext context,
  required String trxId,
}) {
  return showNataModalBottomSheet<bool>(
    context: context,
    builder: (_) => _TransactionDetailSheetBody(trxId: trxId),
  );
}

class _TransactionDetailSheetBody extends ConsumerStatefulWidget {
  const _TransactionDetailSheetBody({required this.trxId});

  final String trxId;

  @override
  ConsumerState<_TransactionDetailSheetBody> createState() =>
      _TransactionDetailSheetBodyState();
}

class _TransactionDetailSheetBodyState
    extends ConsumerState<_TransactionDetailSheetBody> {
  final _voidReasonController = TextEditingController();

  TransactionDetail? _detail;
  bool _loading = true;
  String? _loadError;

  bool _printing = false;
  bool _sharing = false;
  String? _printError;
  String? _printSuccess;

  bool _voiding = false;
  String? _voidError;

  @override
  void initState() {
    super.initState();
    _loadDetail();
  }

  @override
  void dispose() {
    _voidReasonController.dispose();
    super.dispose();
  }

  Future<void> _loadDetail() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final detail = await ref
          .read(transactionRepositoryProvider)
          .getTransactionDetail(widget.trxId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
        if (detail == null) {
          _loadError = 'Data transaksi tidak ditemukan.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'Gagal memuat detail transaksi: $e';
      });
    }
  }

  Future<void> _handleReprint() async {
    final detail = _detail;
    if (detail == null || _printing) return;
    setState(() {
      _printing = true;
      _printError = null;
      _printSuccess = null;
    });

    final result = await ref
        .read(receiptOutputServiceProvider)
        .printThermalReceipt(detail.toCheckoutReceipt());

    if (!mounted) return;
    setState(() {
      _printing = false;
      if (result.isSuccess) {
        _printSuccess = 'Struk berhasil dikirim ke printer Bluetooth.';
      } else {
        _printError = result.errorMessage;
      }
    });
  }

  Future<void> _handleShareWa() async {
    final detail = _detail;
    if (detail == null || _sharing) return;
    setState(() => _sharing = true);
    try {
      await ref
          .read(receiptOutputServiceProvider)
          .shareReceiptToWhatsApp(detail.toCheckoutReceipt());
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Future<void> _handleVoidTransaction() async {
    final detail = _detail;
    final session = ref.read(sessionProvider);
    if (detail == null || _voiding) return;

    final reason = _voidReasonController.text.trim();
    if (reason.length < NataConstants.minVoidReasonLength) {
      setState(() {
        _voidError =
            'Alasan pembatalan (Void) wajib diisi minimal ${NataConstants.minVoidReasonLength} karakter.';
      });
      return;
    }

    final actorId = session.activeUserId;
    if (actorId == null || !RbacGuard.canVoidTransaction(session.activeRole)) {
      setState(() {
        _voidError = 'Akses ditolak: hanya Master yang dapat membatalkan transaksi.';
      });
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Konfirmasi Void Transaksi'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Anda yakin membatalkan nota ${detail.transaction.invoiceNo} senilai ${formatRupiah(detail.transaction.totalAmount)}?',
              style: NataTextStyles.body,
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: NataColors.dangerBg,
                borderRadius: BorderRadius.circular(NataRadius.input),
              ),
              child: Text(
                '• Status nota diubah permanen menjadi VOID (tidak dihapus).\n'
                '• Stok barang otomatis dikembalikan ke gudang (+log VOID_RESTORE).\n'
                '${detail.kasbon != null ? '• Piutang kasbon pelanggan terkait ikut menjadi VOID.\n' : ''}'
                '• Alasan: "$reason"',
                style: NataTextStyles.caption.copyWith(
                  color: NataColors.danger,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            key: const Key('confirm_void_dialog_button'),
            style: FilledButton.styleFrom(
              backgroundColor: NataColors.danger,
              foregroundColor: NataColors.surface,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Ya, Void Sekarang'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _voiding = true;
      _voidError = null;
    });

    try {
      await ref.read(transactionRepositoryProvider).voidTransaction(
            trxId: detail.transaction.trxId,
            actorUserId: actorId,
            actorRole: session.activeRole,
            reason: reason,
          );

      // Segarkan riwayat, buku kasbon, & katalog stok barang.
      ref.invalidate(transactionHistoryProvider);
      ref.invalidate(kasbonListProvider);
      ref.invalidate(storeCatalogProvider);
      ref.invalidate(productSearchResultsProvider);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Transaksi ${detail.transaction.invoiceNo} berhasil di-VOID & stok dikembalikan.',
          ),
        ),
      );
      Navigator.of(context).pop(true);
    } on TransactionActionException catch (e) {
      if (!mounted) return;
      setState(() {
        _voiding = false;
        _voidError = e.message;
      });
    } on UnauthorizedRoleException catch (e) {
      if (!mounted) return;
      setState(() {
        _voiding = false;
        _voidError = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _voiding = false;
        _voidError = 'Gagal melakukan Void transaksi: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final canVoid = RbacGuard.canVoidTransaction(session.activeRole);

    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_loadError != null || _detail == null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _loadError ?? 'Detail transaksi tidak tersedia.',
            style: NataTextStyles.body.copyWith(color: NataColors.danger),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Tutup'),
          ),
        ],
      );
    }

    final detail = _detail!;
    final trx = detail.transaction;
    final kasbon = detail.kasbon;
    final isVoided = trx.status == TransactionStatus.voided;
    final totalItemDiscounts = detail.items.fold<int>(
      0,
      (sum, item) => sum + item.itemDiscount,
    );
    final totalDiscounts = trx.discountAmount + totalItemDiscounts;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Detail Transaksi', style: NataTextStyles.headline),
                  const SizedBox(height: 2),
                  Text(
                    trx.invoiceNo,
                    style: NataTextStyles.caption.copyWith(
                      color: NataColors.primaryDark,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            _StatusBadge(
              label: isVoided ? 'VOID' : 'SELESAI',
              backgroundColor:
                  isVoided ? NataColors.dangerBg : NataColors.successBg,
              foregroundColor:
                  isVoided ? NataColors.danger : NataColors.success,
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: 'Tutup',
              onPressed: () => Navigator.of(context).pop(false),
              icon: const Icon(LucideIcons.x, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Info Transaksi
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: NataColors.background,
            borderRadius: BorderRadius.circular(NataRadius.card),
            border: Border.all(color: NataColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _DetailInfoRow(
                label: 'Waktu',
                value: ReceiptFormatter.formatReceiptTimestamp(trx.trxDate),
              ),
              _DetailInfoRow(label: 'Kasir', value: detail.cashierName),
              _DetailInfoRow(label: 'Metode Bayar', value: trx.paymentMethod),
              if (kasbon != null) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Divider(),
                ),
                _DetailInfoRow(
                  label: 'Pelanggan Kasbon',
                  value: kasbon.customerName,
                ),
                if (kasbon.customerPhone != null &&
                    kasbon.customerPhone!.trim().isNotEmpty)
                  _DetailInfoRow(
                    label: 'No. WhatsApp',
                    value: kasbon.customerPhone!,
                  ),
                if (kasbon.customerAddress != null &&
                    kasbon.customerAddress!.trim().isNotEmpty)
                  _DetailInfoRow(
                    label: 'Alamat',
                    value: kasbon.customerAddress!,
                  ),
                _DetailInfoRow(
                  label: 'Status Kasbon',
                  value: switch (kasbon.status) {
                    KasbonStatus.lunas => 'LUNAS',
                    KasbonStatus.voided => 'VOID (Dibatalkan)',
                    _ =>
                      'Belum Lunas (Sisa ${formatRupiah(kasbon.totalDebt - kasbon.paidDebt)})',
                  },
                  valueColor: switch (kasbon.status) {
                    KasbonStatus.lunas => NataColors.success,
                    KasbonStatus.voided => NataColors.danger,
                    _ => NataColors.warning,
                  },
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Daftar Item
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: NataColors.surface,
            borderRadius: BorderRadius.circular(NataRadius.card),
            border: Border.all(color: NataColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Rincian Barang (${detail.items.length})',
                style: NataTextStyles.title,
              ),
              const SizedBox(height: 10),
              for (final item in detail.items) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              item.productNameSnapshot,
                              style: NataTextStyles.body.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            formatRupiah(item.lineSubtotal),
                            style: NataTextStyles.bodyTabular.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${item.qty} ${item.unitNameSnapshot} × ${formatRupiah(item.sellPriceSnapshot)}'
                        '${item.itemDiscount > 0 ? ' · Diskon -${formatRupiah(item.itemDiscount)}' : ''}',
                        style: NataTextStyles.caption,
                      ),
                      if (canVoid) ...[
                        const SizedBox(height: 2),
                        Text(
                          'HPP Snapshot: ${formatRupiah(item.costPriceSnapshot)} / ${item.unitNameSnapshot} '
                          '(Konversi: ${item.conversionQtySnapshot} base)',
                          style: NataTextStyles.caption.copyWith(
                            color: NataColors.textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              const Divider(),
              const SizedBox(height: 8),
              _DetailInfoRow(
                label: 'Subtotal',
                value: formatRupiah(trx.subtotal),
                isTabular: true,
              ),
              if (totalDiscounts > 0)
                _DetailInfoRow(
                  label: 'Total Diskon',
                  value: '-${formatRupiah(totalDiscounts)}',
                  valueColor: NataColors.danger,
                  isTabular: true,
                ),
              _DetailInfoRow(
                label: 'Total Tagihan',
                value: formatRupiah(trx.totalAmount),
                isBold: true,
                isTabular: true,
              ),
              if (trx.paymentMethod == PaymentMethod.tunai) ...[
                _DetailInfoRow(
                  label: 'Uang Diterima',
                  value: formatRupiah(trx.paidAmount),
                  isTabular: true,
                ),
                _DetailInfoRow(
                  label: 'Kembalian',
                  value: formatRupiah(trx.changeAmount),
                  valueColor: NataColors.success,
                  isBold: true,
                  isTabular: true,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Status Cetak Printer
        if (_printError != null) ...[
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: NataColors.dangerBg,
              borderRadius: BorderRadius.circular(NataRadius.input),
            ),
            child: Text(
              _printError!,
              softWrap: true,
              style: NataTextStyles.caption.copyWith(color: NataColors.danger),
            ),
          ),
          const SizedBox(height: 10),
        ] else if (_printSuccess != null) ...[
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: NataColors.successBg,
              borderRadius: BorderRadius.circular(NataRadius.input),
            ),
            child: Text(
              _printSuccess!,
              softWrap: true,
              style: NataTextStyles.caption.copyWith(color: NataColors.success),
            ),
          ),
          const SizedBox(height: 10),
        ],

        // Aksi Cetak Ulang & Kirim WA (tersedia untuk Master & Kasir)
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('detail_reprint_button'),
                onPressed: _printing ? null : _handleReprint,
                icon: _printing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(LucideIcons.printer, size: 18),
                label: Text(
                  _printError != null ? 'Coba Lagi' : 'Cetak Ulang',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('detail_share_wa_button'),
                onPressed: _sharing ? null : _handleShareWa,
                icon: const Icon(LucideIcons.share2, size: 18),
                label: const Text(
                  'Nota WA',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Bagian Status VOID atau Form Void Master
        if (isVoided) ...[
          Container(
            key: const Key('voided_info_banner'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: NataColors.dangerBg,
              borderRadius: BorderRadius.circular(NataRadius.card),
              border: Border.all(color: NataColors.danger),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      LucideIcons.ban,
                      size: 18,
                      color: NataColors.danger,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Transaksi Sudah Dibatalkan (VOID)',
                        style: NataTextStyles.title.copyWith(
                          color: NataColors.danger,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Alasan: ${trx.voidReason ?? '-'}',
                  softWrap: true,
                  style: NataTextStyles.body.copyWith(
                    color: NataColors.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Oleh: ${detail.voidByUserName ?? 'Master'}'
                  '${trx.voidAt != null ? ' · ${ReceiptFormatter.formatReceiptTimestamp(trx.voidAt!)}' : ''}',
                  softWrap: true,
                  style: NataTextStyles.caption.copyWith(
                    color: NataColors.danger,
                  ),
                ),
              ],
            ),
          ),
        ] else if (canVoid) ...[
          Container(
            key: const Key('master_void_section'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: NataColors.dangerBg,
              borderRadius: BorderRadius.circular(NataRadius.card),
              border: Border.all(color: NataColors.danger),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      LucideIcons.shieldAlert,
                      size: 18,
                      color: NataColors.danger,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Batalkan Transaksi (Void)',
                        style: NataTextStyles.title.copyWith(
                          color: NataColors.danger,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: NataColors.danger,
                        borderRadius: BorderRadius.circular(NataRadius.pill),
                      ),
                      child: Text(
                        'MASTER',
                        style: NataTextStyles.caption.copyWith(
                          color: NataColors.surface,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Pembatalan tidak menghapus riwayat nota. Stok barang otomatis dikembalikan ke gudang & kasbon terkait berubah menjadi VOID.',
                  softWrap: true,
                  style: NataTextStyles.caption.copyWith(
                    color: NataColors.danger,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('void_reason_field'),
                  controller: _voidReasonController,
                  minLines: 2,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) {
                    if (_voidError != null) {
                      setState(() => _voidError = null);
                    }
                  },
                  decoration: const InputDecoration(
                    labelText: 'Alasan Pembatalan (Wajib, min. 5 karakter) *',
                    hintText: 'Contoh: Pelanggan batal membeli / salah input metode',
                    fillColor: NataColors.surface,
                  ),
                ),
                if (_voidError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _voidError!,
                    key: const Key('void_error_text'),
                    softWrap: true,
                    style: NataTextStyles.caption.copyWith(
                      color: NataColors.danger,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const Key('void_submit_button'),
                  style: FilledButton.styleFrom(
                    backgroundColor: NataColors.danger,
                    foregroundColor: NataColors.surface,
                  ),
                  onPressed: _voiding ? null : _handleVoidTransaction,
                  icon: _voiding
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: NataColors.surface,
                          ),
                        )
                      : const Icon(LucideIcons.ban, size: 18),
                  label: Text(
                    _voiding ? 'Memproses Void...' : 'Konfirmasi Void Transaksi',
                  ),
                ),
              ],
            ),
          ),
        ] else ...[
          Container(
            key: const Key('kasir_detail_readonly_note'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: NataColors.warningBg,
              borderRadius: BorderRadius.circular(NataRadius.button),
            ),
            child: Row(
              children: [
                const Icon(
                  LucideIcons.eye,
                  size: 16,
                  color: NataColors.warning,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Mode Kasir (Read-Only): Pembatalan (Void) hanya dapat dilakukan oleh akun Master.',
                    softWrap: true,
                    style: NataTextStyles.caption.copyWith(
                      color: NataColors.warning,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(NataRadius.pill),
      ),
      child: Text(
        label,
        style: NataTextStyles.caption.copyWith(
          color: foregroundColor,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _DetailInfoRow extends StatelessWidget {
  const _DetailInfoRow({
    required this.label,
    required this.value,
    this.isBold = false,
    this.isTabular = false,
    this.valueColor,
  });

  final String label;
  final String value;
  final bool isBold;
  final bool isTabular;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final valueStyle = (isTabular
            ? NataTextStyles.bodyTabular
            : NataTextStyles.body)
        .copyWith(
      fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
      color: valueColor ?? NataColors.textPrimary,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: NataTextStyles.body.copyWith(
                color: isBold ? NataColors.textPrimary : NataColors.textSecondary,
                fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.end,
              softWrap: true,
              style: valueStyle,
            ),
          ),
        ],
      ),
    );
  }
}
