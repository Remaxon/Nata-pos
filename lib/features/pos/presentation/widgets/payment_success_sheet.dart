import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/nata_bottom_sheet.dart';
import '../../../../data/local/database_provider.dart';
import '../../data/checkout_repository.dart';
import '../../services/receipt_formatter.dart';

/// Layar 13 — Modal Pembayaran Berhasil (Edge-to-Edge SafeArea Android 15/16).
///
/// Cetak Bluetooth terpisah penuh dari transaksi DB (**TC-09**): apabila printer
/// mati / gagal terhubung, transaksi tetap `COMPLETED` dan tampil opsi **Coba
/// Lagi** atau **Kirim Nota WA**.
Future<void> showPaymentSuccessSheet({
  required BuildContext context,
  required CheckoutReceipt receipt,
}) {
  return showNataModalBottomSheet<void>(
    context: context,
    isDismissible: false,
    enableDrag: false,
    showDragHandle: false,
    builder: (_) => _PaymentSuccessBody(receipt: receipt),
  );
}

class _PaymentSuccessBody extends ConsumerStatefulWidget {
  const _PaymentSuccessBody({required this.receipt});

  final CheckoutReceipt receipt;

  @override
  ConsumerState<_PaymentSuccessBody> createState() =>
      _PaymentSuccessBodyState();
}

class _PaymentSuccessBodyState extends ConsumerState<_PaymentSuccessBody> {
  bool _printing = false;
  bool _sharing = false;
  String? _printError;
  String? _printSuccessMessage;

  Future<void> _handlePrint() async {
    if (_printing) return;
    setState(() {
      _printing = true;
      _printError = null;
      _printSuccessMessage = null;
    });

    final result = await ref
        .read(receiptOutputServiceProvider)
        .printThermalReceipt(widget.receipt);

    if (!mounted) return;
    setState(() {
      _printing = false;
      if (result.isSuccess) {
        _printSuccessMessage = 'Struk berhasil dikirim ke printer Bluetooth.';
      } else {
        _printError = result.errorMessage;
      }
    });
  }

  Future<void> _handleShareWa() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      await ref
          .read(receiptOutputServiceProvider)
          .shareReceiptToWhatsApp(widget.receipt);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: NataColors.danger,
            content: Text('Gagal membagikan nota WhatsApp: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final trx = widget.receipt.transaction;
    final kasbon = widget.receipt.kasbon;
    final totalItemDiscounts = widget.receipt.items.fold<int>(
      0,
      (sum, i) => sum + i.itemDiscount,
    );
    final totalDiscounts = trx.discountAmount + totalItemDiscounts;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        Center(
          child: Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: NataColors.successBg,
              shape: BoxShape.circle,
              border: Border.all(color: NataColors.success, width: 1.5),
            ),
            alignment: Alignment.center,
            child: const Icon(
              LucideIcons.check,
              size: 28,
              color: NataColors.success,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Pembayaran Berhasil',
          textAlign: TextAlign.center,
          style: NataTextStyles.headline.copyWith(fontSize: 20),
        ),
        const SizedBox(height: 4),
        Text(
          'No. Struk: ${trx.invoiceNo} · ${ReceiptFormatter.formatReceiptTimestamp(trx.trxDate)}',
          textAlign: TextAlign.center,
          style: NataTextStyles.caption,
        ),
        const SizedBox(height: 14),

        // Ringkasan Struk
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
              for (final item in widget.receipt.items) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${item.productNameSnapshot} (${item.qty} ${item.unitNameSnapshot})',
                          style: NataTextStyles.body,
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
                ),
              ],
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Divider(),
              ),
              _ReceiptRow(label: 'Metode', value: trx.paymentMethod),
              if (totalDiscounts > 0)
                _ReceiptRow(
                  label: 'Total Diskon',
                  value: '-${formatRupiah(totalDiscounts)}',
                  valueColor: NataColors.danger,
                ),
              _ReceiptRow(
                label: 'Total',
                value: formatRupiah(trx.totalAmount),
                isBold: true,
              ),
              if (trx.paymentMethod == PaymentMethod.tunai) ...[
                _ReceiptRow(
                  label: 'Bayar',
                  value: formatRupiah(trx.paidAmount),
                ),
                _ReceiptRow(
                  label: 'Kembali',
                  value: formatRupiah(trx.changeAmount),
                  isBold: true,
                  valueColor: NataColors.success,
                ),
              ],
              if (kasbon != null)
                _ReceiptRow(
                  label: 'Piutang (${kasbon.customerName})',
                  value: formatRupiah(kasbon.totalDebt),
                  isBold: true,
                  valueColor: NataColors.warning,
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Banner Status / Gagal Cetak Printer (TC-09)
        if (_printError != null) ...[
          Container(
            key: const Key('printer_error_banner'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: NataColors.dangerBg,
              borderRadius: BorderRadius.circular(NataRadius.button),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      LucideIcons.printer,
                      size: 18,
                      color: NataColors.danger,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Gagal terhubung ke printer',
                        style: NataTextStyles.body.copyWith(
                          fontWeight: FontWeight.w700,
                          color: NataColors.danger,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '$_printError Transaksi tetap tersimpan COMPLETED.',
                  style: NataTextStyles.caption.copyWith(
                    color: NataColors.danger,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ] else if (_printSuccessMessage != null) ...[
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: NataColors.successBg,
              borderRadius: BorderRadius.circular(NataRadius.button),
            ),
            child: Text(
              _printSuccessMessage!,
              style: NataTextStyles.caption.copyWith(color: NataColors.success),
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Tombol Cetak Struk / Coba Lagi + Nota WA
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('print_receipt_button'),
                onPressed: _printing ? null : _handlePrint,
                icon: _printing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: NataColors.primary,
                        ),
                      )
                    : const Icon(LucideIcons.printer, size: 18),
                label: Text(_printError != null ? 'Coba Lagi' : 'Cetak Struk'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('share_wa_receipt_button'),
                onPressed: _sharing ? null : _handleShareWa,
                icon: const Icon(LucideIcons.share2, size: 18),
                label: const Text('Nota WA'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        FilledButton(
          key: const Key('new_transaction_button'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Transaksi Baru'),
        ),
        const SizedBox(height: 8),
        Text(
          'Stok barang otomatis berkurang & tercatat di log audit.',
          textAlign: TextAlign.center,
          style: NataTextStyles.caption.copyWith(color: NataColors.textMuted),
        ),
      ],
    );
  }
}

class _ReceiptRow extends StatelessWidget {
  const _ReceiptRow({
    required this.label,
    required this.value,
    this.isBold = false,
    this.valueColor,
  });

  final String label;
  final String value;
  final bool isBold;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: NataTextStyles.body.copyWith(
                color: isBold
                    ? NataColors.textPrimary
                    : NataColors.textSecondary,
                fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          Text(
            value,
            style: NataTextStyles.bodyTabular.copyWith(
              fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
              color: valueColor ?? NataColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
