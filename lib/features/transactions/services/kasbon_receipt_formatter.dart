import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../pos/services/receipt_formatter.dart';
import '../data/transaction_repository.dart';

/// Pemformat & pengirim bukti pembayaran cicilan Kasbon ke WhatsApp (`share_plus`).
abstract final class KasbonReceiptFormatter {
  static String formatPaymentProof({
    required String storeName,
    required KasbonWithDetails kasbon,
    KasbonPaymentDetail? latestPayment,
    String footer = 'Terima kasih atas pembayaran Anda!',
  }) {
    final rec = kasbon.record;
    final payment = latestPayment ??
        (kasbon.payments.isNotEmpty ? kasbon.payments.first : null);
    final isLunas = rec.status == KasbonStatus.lunas || kasbon.remainingDebt == 0;

    final lines = <String>[
      '*BUKTI PEMBAYARAN KASBON — ${storeName.trim().toUpperCase()}*',
      'No. Struk : ${kasbon.transaction.invoiceNo}',
      'Pelanggan : ${rec.customerName}',
      if (rec.customerPhone != null && rec.customerPhone!.trim().isNotEmpty)
        'No. WA    : ${rec.customerPhone}',
      if (rec.customerAddress != null && rec.customerAddress!.trim().isNotEmpty)
        'Alamat    : ${rec.customerAddress}',
      '--------------------------------',
      if (payment != null) ...[
        'Bayar Cicilan : ${formatRupiah(payment.payment.amount)} (${payment.payment.paymentMethod})',
        'Tanggal Bayar : ${ReceiptFormatter.formatReceiptTimestamp(payment.payment.paidAt)}',
        'Diterima Oleh : ${payment.receivedByUserName}',
        if (payment.payment.note != null && payment.payment.note!.isNotEmpty)
          'Catatan       : ${payment.payment.note}',
        '--------------------------------',
      ],
      'Total Piutang : ${formatRupiah(rec.totalDebt)}',
      'Sudah Dibayar : ${formatRupiah(rec.paidDebt)}',
      if (isLunas)
        '*STATUS       : LUNAS (Sisa Rp0)*'
      else
        '*SISA PIUTANG : ${formatRupiah(kasbon.remainingDebt)}*',
      footer,
    ];

    return lines.join('\n');
  }

  static Future<String> sharePaymentProof({
    required String storeName,
    required KasbonWithDetails kasbon,
    KasbonPaymentDetail? latestPayment,
    String footer = 'Terima kasih atas pembayaran Anda!',
  }) async {
    final text = formatPaymentProof(
      storeName: storeName,
      kasbon: kasbon,
      latestPayment: latestPayment,
      footer: footer,
    );
    await SharePlus.instance.share(
      ShareParams(
        text: text,
        subject: 'Bukti Kasbon — ${kasbon.record.customerName}',
      ),
    );
    return text;
  }
}
