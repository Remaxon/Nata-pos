import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/nata_bottom_sheet.dart';
import '../../../../core/widgets/nata_filter_chip.dart';
import '../../../../data/local/database_provider.dart';
import '../../../auth/providers/session_provider.dart';
import '../../../cloud/providers/cloud_sync_provider.dart';
import '../../../pos/services/receipt_formatter.dart';
import '../../../profile/providers/profile_providers.dart';
import '../../data/transaction_repository.dart';
import '../../providers/transactions_provider.dart';
import '../../services/kasbon_receipt_formatter.dart';

/// Modal Catat Bayar Cicilan & Riwayat Kasbon (Edge-to-Edge SafeArea Android 15/16).
///
/// - Validasi nominal cicilan `> 0` dan `<= sisa piutang`
/// - Simpan ke `kasbon_payments` + update `paid_debt` & status otomatis `LUNAS`
///   dalam 1 transaksi ACID
/// - Menampilkan riwayat cicilan & tombol kirim bukti cicilan ke WhatsApp (`share_plus`)
Future<bool?> showKasbonPaymentSheet({
  required BuildContext context,
  required KasbonWithDetails kasbon,
}) {
  return showNataModalBottomSheet<bool>(
    context: context,
    builder: (_) => _KasbonPaymentSheetBody(initialKasbon: kasbon),
  );
}

class _KasbonPaymentSheetBody extends ConsumerStatefulWidget {
  const _KasbonPaymentSheetBody({required this.initialKasbon});

  final KasbonWithDetails initialKasbon;

  @override
  ConsumerState<_KasbonPaymentSheetBody> createState() =>
      _KasbonPaymentSheetBodyState();
}

class _KasbonPaymentSheetBodyState
    extends ConsumerState<_KasbonPaymentSheetBody> {
  late KasbonWithDetails _kasbon;
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();
  String _paymentMethod = PaymentMethod.tunai;

  bool _saving = false;
  bool _sharing = false;
  bool _printing = false;
  bool _hasUpdated = false;
  // Setelah pembayaran tersimpan (cicil maupun lunas), sheet beralih ke tampilan
  // detail pembayaran dengan opsi Cetak Struk (fisik) & Kirim WA.
  bool _showReceiptView = false;
  String? _errorMsg;
  String? _successMsg;
  String? _printError;
  String? _printSuccess;
  KasbonPaymentDetail? _latestRecordedPayment;

  @override
  void initState() {
    super.initState();
    _kasbon = widget.initialKasbon;
    if (_kasbon.remainingDebt > 0) {
      _amountController.text = '${_kasbon.remainingDebt}';
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  int get _enteredAmount => int.tryParse(_amountController.text.trim()) ?? 0;

  Future<void> _submitPayment() async {
    if (_saving) return;
    final session = ref.read(sessionProvider);
    final storeId = session.storeId;
    final userId = session.activeUserId;

    if (storeId == null || userId == null) {
      setState(() => _errorMsg = 'Sesi pengguna tidak aktif.');
      return;
    }

    final amount = _enteredAmount;
    final remaining = _kasbon.remainingDebt;

    if (amount <= 0) {
      setState(() => _errorMsg = 'Nominal cicilan harus lebih besar dari Rp0.');
      return;
    }
    if (amount > remaining) {
      setState(() {
        _errorMsg =
            'Nominal cicilan (${formatRupiah(amount)}) melebihi sisa piutang (${formatRupiah(remaining)}).';
      });
      return;
    }

    setState(() {
      _saving = true;
      _errorMsg = null;
      _successMsg = null;
    });

    try {
      final updated = await ref
          .read(transactionRepositoryProvider)
          .recordKasbonPayment(
            storeId: storeId,
            kasbonId: _kasbon.record.kasbonId,
            amount: amount,
            paymentMethod: _paymentMethod,
            receivedByUserId: userId,
            note: _noteController.text.trim(),
          );

      ref.invalidate(kasbonListProvider);
      ref.invalidate(transactionHistoryProvider);
      ref.invalidate(monthlyProfitLossProvider);
      await ref.read(cloudSyncProvider.notifier).refreshStatus();

      if (!mounted) return;
      final isNowLunas = updated.record.status == KasbonStatus.lunas;
      setState(() {
        _kasbon = updated;
        _latestRecordedPayment = updated.payments.isNotEmpty
            ? updated.payments.first
            : null;
        _hasUpdated = true;
        _showReceiptView = true;
        _printError = null;
        _printSuccess = null;
        _saving = false;
        _noteController.clear();
        _amountController.text = updated.remainingDebt > 0
            ? '${updated.remainingDebt}'
            : '';
        _successMsg = isNowLunas
            ? 'Pembayaran ${formatRupiah(amount)} berhasil dicatat. Status piutang kini LUNAS!'
            : 'Cicilan ${formatRupiah(amount)} berhasil dicatat. Sisa piutang ${formatRupiah(updated.remainingDebt)}.';
      });
    } on TransactionActionException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorMsg = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorMsg = 'Gagal mencatat pembayaran cicilan: $e';
      });
    }
  }

  Future<void> _printReceipt() async {
    if (_printing) return;
    final store = ref.read(sessionProvider).store;
    if (store == null) {
      setState(() => _printError = 'Data toko tidak tersedia untuk mencetak.');
      return;
    }
    setState(() {
      _printing = true;
      _printError = null;
      _printSuccess = null;
    });

    final bytes = KasbonReceiptFormatter.buildEscPosBytes(
      store: store,
      kasbon: _kasbon,
      latestPayment: _latestRecordedPayment,
    );
    final result = await ref
        .read(receiptOutputServiceProvider)
        .printThermalBytes(bytes);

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

  Future<void> _shareProofToWhatsApp() async {
    if (_sharing) return;
    final store = ref.read(sessionProvider).store;
    setState(() => _sharing = true);
    try {
      await KasbonReceiptFormatter.sharePaymentProof(
        storeName: store?.storeName ?? 'TOKO NATA',
        kasbon: _kasbon,
        latestPayment: _latestRecordedPayment,
        footer: (store?.receiptFooter.trim().isNotEmpty ?? false)
            ? store!.receiptFooter.trim()
            : 'Terima kasih atas pembayaran Anda!',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: NataColors.danger,
            content: Text('Gagal membagikan bukti kasbon: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rec = _kasbon.record;
    final remaining = _kasbon.remainingDebt;
    final isLunas = rec.status == KasbonStatus.lunas || remaining == 0;
    final isVoided = rec.status == KasbonStatus.voided;
    final canPay = !isLunas && !isVoided;
    final showForm = canPay && !_showReceiptView;

    final entered = _enteredAmount;
    final afterPay = remaining - entered;
    final isPreviewValid = entered > 0 && entered <= remaining;

    final quickChips = <({String label, int value})>[
      (label: 'Bayar Lunas', value: remaining),
      if (remaining > 50000) (label: 'Rp50.000', value: 50000),
      if (remaining > 100000) (label: 'Rp100.000', value: 100000),
    ];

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
                  Text(
                    _showReceiptView
                        ? 'Pembayaran Berhasil'
                        : (canPay
                              ? 'Catat Bayar Cicilan'
                              : 'Detail Buku Kasbon'),
                    style: NataTextStyles.headline,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    rec.customerName,
                    style: NataTextStyles.title.copyWith(
                      color: NataColors.primaryDark,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: isLunas ? NataColors.successBg : NataColors.warningBg,
                borderRadius: BorderRadius.circular(NataRadius.pill),
              ),
              child: Text(
                isLunas ? 'LUNAS' : 'BELUM LUNAS',
                style: NataTextStyles.caption.copyWith(
                  color: isLunas ? NataColors.success : NataColors.warning,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: 'Tutup',
              onPressed: () => Navigator.of(context).pop(_hasUpdated),
              icon: const Icon(LucideIcons.x, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Ringkasan Pelanggan & Sisa Piutang
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isLunas ? NataColors.successBg : NataColors.primarySoft,
            borderRadius: BorderRadius.circular(NataRadius.card),
            border: Border.all(
              color: isLunas ? NataColors.success : NataColors.primaryBorder,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isLunas
                    ? 'Status Piutang Pelanggan'
                    : 'Sisa Piutang Belum Lunas',
                style: NataTextStyles.caption.copyWith(
                  color: isLunas ? NataColors.success : NataColors.primaryDark,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                isLunas ? 'Rp0 · LUNAS' : formatRupiah(remaining),
                key: const Key('kasbon_sheet_remaining_text'),
                style: NataTextStyles.displayTotal.copyWith(
                  color: isLunas ? NataColors.success : NataColors.primaryDark,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  Text(
                    'Total Awal: ${formatRupiah(rec.totalDebt)}',
                    style: NataTextStyles.caption.copyWith(
                      color: NataColors.textPrimary,
                      fontFeatures: NataTextStyles.tabularFigures,
                    ),
                  ),
                  Text(
                    'Sudah Dibayar: ${formatRupiah(rec.paidDebt)}',
                    style: NataTextStyles.caption.copyWith(
                      color: NataColors.success,
                      fontFeatures: NataTextStyles.tabularFigures,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Divider(),
              const SizedBox(height: 8),
              _MetaIconLine(
                icon: LucideIcons.receiptText,
                text:
                    '${_kasbon.transaction.invoiceNo} · ${ReceiptFormatter.formatReceiptTimestamp(_kasbon.transaction.trxDate)}',
              ),
              if (rec.customerPhone != null &&
                  rec.customerPhone!.trim().isNotEmpty) ...[
                const SizedBox(height: 4),
                _MetaIconLine(
                  icon: LucideIcons.phone,
                  text: rec.customerPhone!,
                ),
              ],
              if (rec.customerAddress != null &&
                  rec.customerAddress!.trim().isNotEmpty) ...[
                const SizedBox(height: 4),
                _MetaIconLine(
                  icon: LucideIcons.mapPin,
                  text: rec.customerAddress!,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Banner Sukses setelah bayar cicilan
        if (_successMsg != null) ...[
          Container(
            key: const Key('kasbon_payment_success_banner'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: NataColors.successBg,
              borderRadius: BorderRadius.circular(NataRadius.button),
              border: Border.all(color: NataColors.success),
            ),
            child: Row(
              children: [
                const Icon(
                  LucideIcons.circleCheck,
                  size: 18,
                  color: NataColors.success,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _successMsg!,
                    softWrap: true,
                    style: NataTextStyles.caption.copyWith(
                      color: NataColors.success,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Detail pembayaran yang baru dicatat (nominal, metode, waktu, penerima)
        if (_showReceiptView && _latestRecordedPayment != null) ...[
          _LatestPaymentCard(detail: _latestRecordedPayment!),
          const SizedBox(height: 12),
        ],

        // Form Input Pembayaran Cicilan (hanya jika BELUM_LUNAS)
        if (showForm) ...[
          Text('Nominal Pembayaran', style: NataTextStyles.title),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final chip in quickChips)
                NataFilterChip(
                  label: chip.label,
                  selected: entered == chip.value,
                  onSelected: (_) {
                    setState(() {
                      _amountController.text = '${chip.value}';
                      _errorMsg = null;
                    });
                  },
                ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('kasbon_payment_amount_field'),
            controller: _amountController,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() => _errorMsg = null),
            decoration: const InputDecoration(
              labelText: 'Nominal Bayar / Cicilan (Rp) *',
              prefixText: 'Rp ',
            ),
          ),
          const SizedBox(height: 12),
          Text('Metode Terima Pembayaran', style: NataTextStyles.title),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            key: const Key('kasbon_payment_method_segmented'),
            showSelectedIcon: false,
            segments: const [
              ButtonSegment<String>(
                value: PaymentMethod.tunai,
                label: Text('Tunai'),
              ),
              ButtonSegment<String>(
                value: PaymentMethod.transfer,
                label: Text('Transfer'),
              ),
              ButtonSegment<String>(
                value: PaymentMethod.qris,
                label: Text('QRIS'),
              ),
            ],
            selected: {_paymentMethod},
            onSelectionChanged: (sel) {
              setState(() => _paymentMethod = sel.first);
            },
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('kasbon_payment_note_field'),
            controller: _noteController,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Catatan (Opsional)',
              hintText: 'Contoh: Cicilan pertama / titip anak',
            ),
          ),
          const SizedBox(height: 10),

          // Preview Sisa Piutang Setelah Bayar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: !isPreviewValid
                  ? NataColors.dangerBg
                  : (afterPay == 0
                        ? NataColors.successBg
                        : NataColors.background),
              borderRadius: BorderRadius.circular(NataRadius.input),
              border: Border.all(
                color: !isPreviewValid
                    ? NataColors.danger
                    : (afterPay == 0 ? NataColors.success : NataColors.border),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Sisa Piutang Setelah Bayar',
                    style: NataTextStyles.caption.copyWith(
                      color: !isPreviewValid
                          ? NataColors.danger
                          : (afterPay == 0
                                ? NataColors.success
                                : NataColors.textSecondary),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  entered <= 0
                      ? 'Isi nominal > Rp0'
                      : (entered > remaining
                            ? 'Melebihi sisa!'
                            : (afterPay == 0
                                  ? 'Rp0 · LUNAS'
                                  : formatRupiah(afterPay))),
                  style: NataTextStyles.price.copyWith(
                    color: !isPreviewValid
                        ? NataColors.danger
                        : (afterPay == 0
                              ? NataColors.success
                              : NataColors.textPrimary),
                  ),
                ),
              ],
            ),
          ),

          if (_errorMsg != null) ...[
            const SizedBox(height: 10),
            Container(
              key: const Key('kasbon_payment_error_banner'),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: NataColors.dangerBg,
                borderRadius: BorderRadius.circular(NataRadius.input),
              ),
              child: Text(
                _errorMsg!,
                softWrap: true,
                style: NataTextStyles.caption.copyWith(
                  color: NataColors.danger,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const Key('kasbon_payment_submit_button'),
            onPressed: _saving ? null : _submitPayment,
            icon: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: NataColors.surface,
                    ),
                  )
                : const Icon(LucideIcons.check, size: 18),
            label: Text(_saving ? 'Menyimpan...' : 'Simpan Pembayaran Cicilan'),
          ),
          const SizedBox(height: 10),
        ],

        // Status cetak printer thermal
        if (_printError != null) ...[
          Container(
            key: const Key('kasbon_print_error_banner'),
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
            key: const Key('kasbon_print_success_banner'),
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

        // Aksi struk: Cetak Struk (printer thermal) & Kirim WhatsApp (share_plus)
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('kasbon_print_button'),
                onPressed: _printing ? null : _printReceipt,
                icon: _printing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(LucideIcons.printer, size: 18),
                label: Text(
                  _printError != null ? 'Coba Lagi' : 'Cetak Struk',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('kasbon_share_wa_button'),
                onPressed: _sharing ? null : _shareProofToWhatsApp,
                icon: const Icon(LucideIcons.share2, size: 18),
                label: const Text(
                  'Kirim WA',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
        if (_showReceiptView) ...[
          const SizedBox(height: 10),
          FilledButton(
            key: const Key('kasbon_receipt_done_button'),
            onPressed: () => Navigator.of(context).pop(_hasUpdated),
            child: const Text('Selesai'),
          ),
          if (canPay) ...[
            const SizedBox(height: 4),
            TextButton(
              key: const Key('kasbon_receipt_pay_again_button'),
              onPressed: () => setState(() {
                _showReceiptView = false;
                _successMsg = null;
                _printError = null;
                _printSuccess = null;
              }),
              child: const Text('Catat Cicilan Lagi'),
            ),
          ],
        ],
        const SizedBox(height: 16),

        // Riwayat Pembayaran Cicilan
        Text(
          'Riwayat Cicilan (${_kasbon.payments.length})',
          style: NataTextStyles.title,
        ),
        const SizedBox(height: 8),
        if (_kasbon.payments.isEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: NataColors.background,
              borderRadius: BorderRadius.circular(NataRadius.button),
              border: Border.all(color: NataColors.border),
            ),
            child: Text(
              'Belum ada riwayat pembayaran cicilan untuk nota ini.',
              style: NataTextStyles.caption,
            ),
          )
        else
          for (final item in _kasbon.payments) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: NataColors.surface,
                borderRadius: BorderRadius.circular(NataRadius.button),
                border: Border.all(color: NataColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          formatRupiah(item.payment.amount),
                          style: NataTextStyles.price.copyWith(
                            color: NataColors.success,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: NataColors.primarySoft,
                          borderRadius: BorderRadius.circular(NataRadius.pill),
                        ),
                        child: Text(
                          item.payment.paymentMethod,
                          style: NataTextStyles.caption.copyWith(
                            color: NataColors.primaryDark,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${ReceiptFormatter.formatReceiptTimestamp(item.payment.paidAt)} · Diterima: ${item.receivedByUserName}',
                    softWrap: true,
                    style: NataTextStyles.caption,
                  ),
                  if (item.payment.note != null &&
                      item.payment.note!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Catatan: ${item.payment.note}',
                      softWrap: true,
                      style: NataTextStyles.caption.copyWith(
                        color: NataColors.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
      ],
    );
  }
}

class _LatestPaymentCard extends StatelessWidget {
  const _LatestPaymentCard({required this.detail});

  final KasbonPaymentDetail detail;

  @override
  Widget build(BuildContext context) {
    final p = detail.payment;
    return Container(
      key: const Key('kasbon_latest_payment_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: NataColors.surface,
        borderRadius: BorderRadius.circular(NataRadius.card),
        border: Border.all(color: NataColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Pembayaran Diterima',
            style: NataTextStyles.caption.copyWith(color: NataColors.textMuted),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  formatRupiah(p.amount),
                  key: const Key('kasbon_latest_payment_amount'),
                  style: NataTextStyles.displayTotal.copyWith(
                    color: NataColors.success,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: NataColors.primarySoft,
                  borderRadius: BorderRadius.circular(NataRadius.pill),
                ),
                child: Text(
                  p.paymentMethod,
                  style: NataTextStyles.caption.copyWith(
                    color: NataColors.primaryDark,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${ReceiptFormatter.formatReceiptTimestamp(p.paidAt)} · Diterima: ${detail.receivedByUserName}',
            softWrap: true,
            style: NataTextStyles.caption,
          ),
          if (p.note != null && p.note!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              'Catatan: ${p.note}',
              softWrap: true,
              style: NataTextStyles.caption.copyWith(
                color: NataColors.textMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MetaIconLine extends StatelessWidget {
  const _MetaIconLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 14, color: NataColors.textSecondary),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            softWrap: true,
            style: NataTextStyles.caption.copyWith(
              color: NataColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}
