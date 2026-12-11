import 'dart:convert';

import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../data/local/app_database.dart';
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
    final payment =
        latestPayment ??
        (kasbon.payments.isNotEmpty ? kasbon.payments.first : null);
    final isLunas =
        rec.status == KasbonStatus.lunas || kasbon.remainingDebt == 0;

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

  /// Payload ESC/POS printer thermal 58mm/80mm untuk struk bukti pembayaran
  /// cicilan/pelunasan kasbon (sesuai ukuran kertas di pengaturan toko).
  static List<int> buildEscPosBytes({
    required Store store,
    required KasbonWithDetails kasbon,
    KasbonPaymentDetail? latestPayment,
    int? paperSize,
  }) {
    final rec = kasbon.record;
    final payment =
        latestPayment ??
        (kasbon.payments.isNotEmpty ? kasbon.payments.first : null);
    final isLunas =
        rec.status == KasbonStatus.lunas || kasbon.remainingDebt == 0;
    final size = paperSize ?? store.paperSize;
    final width = size == NataConstants.paperSize80mm ? 48 : 32;
    final divider = '-' * width;
    final bytes = <int>[];

    bytes.addAll([0x1B, 0x40]); // ESC @ (initialize)
    void setAlign(int mode) => bytes.addAll([0x1B, 0x61, mode]);
    void setBold(bool on) => bytes.addAll([0x1B, 0x45, on ? 1 : 0]);
    void writeLine(String text) {
      bytes.addAll(latin1.encode(ReceiptFormatter.sanitizeAscii(text)));
      bytes.add(0x0A);
    }

    final header = store.receiptHeader.trim().isNotEmpty
        ? store.receiptHeader.trim()
        : store.storeName.toUpperCase();

    setAlign(1);
    setBold(true);
    for (final line in ReceiptFormatter.wrapText(header, width)) {
      writeLine(line);
    }
    setBold(false);
    if (store.address.trim().isNotEmpty) {
      for (final line in ReceiptFormatter.wrapText(
        store.address.trim(),
        width,
      )) {
        writeLine(line);
      }
    }
    writeLine(divider);
    setBold(true);
    writeLine('BUKTI BAYAR KASBON');
    setBold(false);
    writeLine(divider);

    setAlign(0);
    writeLine('No Nota  : ${kasbon.transaction.invoiceNo}');
    writeLine('Pelanggan: ${rec.customerName}');
    if (payment != null) {
      writeLine(
        'Tgl Bayar: ${ReceiptFormatter.formatReceiptTimestamp(payment.payment.paidAt)}',
      );
      writeLine('Diterima : ${payment.receivedByUserName}');
    }
    writeLine(divider);

    if (payment != null) {
      setBold(true);
      writeLine(
        ReceiptFormatter.leftRight(
          'BAYAR (${payment.payment.paymentMethod})',
          formatRupiah(payment.payment.amount),
          width,
        ),
      );
      setBold(false);
      final note = payment.payment.note;
      if (note != null && note.isNotEmpty) {
        for (final line in ReceiptFormatter.wrapText('Cat: $note', width)) {
          writeLine(line);
        }
      }
      writeLine(divider);
    }

    writeLine(
      ReceiptFormatter.leftRight(
        'Total Piutang',
        formatRupiah(rec.totalDebt),
        width,
      ),
    );
    writeLine(
      ReceiptFormatter.leftRight(
        'Sudah Dibayar',
        formatRupiah(rec.paidDebt),
        width,
      ),
    );
    setBold(true);
    writeLine(
      isLunas
          ? ReceiptFormatter.leftRight('STATUS', 'LUNAS', width)
          : ReceiptFormatter.leftRight(
              'SISA PIUTANG',
              formatRupiah(kasbon.remainingDebt),
              width,
            ),
    );
    setBold(false);
    writeLine(divider);

    setAlign(1);
    final footer = store.receiptFooter.trim().isNotEmpty
        ? store.receiptFooter.trim()
        : 'Terima kasih atas pembayaran Anda!';
    for (final line in ReceiptFormatter.wrapText(footer, width)) {
      writeLine(line);
    }

    // Feed 3 baris & partial cut (GS V 66 0)
    bytes.addAll([0x0A, 0x0A, 0x0A, 0x1D, 0x56, 0x42, 0x00]);
    return bytes;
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
