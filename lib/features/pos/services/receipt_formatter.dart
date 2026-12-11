import 'dart:convert';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/currency_formatter.dart';
import '../data/checkout_repository.dart';

/// Pemformat nota teks WhatsApp (sesuai Spesifikasi Teknis Bab 5.3) dan
/// perintah ESC/POS printer thermal 58mm (32 karakter) / 80mm (48 karakter).
abstract final class ReceiptFormatter {
  static const List<String> _monthsId = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];

  /// Memformat timestamp ISO-8601 menjadi format lokal ringkas: `25 Nov 2026 10:05`.
  static String formatReceiptTimestamp(String isoDate) {
    final parsed = DateTime.tryParse(isoDate)?.toLocal() ?? DateTime.now();
    final day = parsed.day.toString().padLeft(2, '0');
    final month = _monthsId[parsed.month - 1];
    final hh = parsed.hour.toString().padLeft(2, '0');
    final mm = parsed.minute.toString().padLeft(2, '0');
    return '$day $month ${parsed.year} $hh:$mm';
  }

  static String formatPaymentSummary(CheckoutReceipt receipt) {
    final trx = receipt.transaction;
    return switch (trx.paymentMethod) {
      PaymentMethod.tunai =>
        'Tunai (Bayar ${formatRupiah(trx.paidAmount)} | Kembali ${formatRupiah(trx.changeAmount)})',
      PaymentMethod.transfer => 'Transfer Bank (Lunas)',
      PaymentMethod.qris => 'QRIS Statis (Lunas)',
      PaymentMethod.kasbon =>
        receipt.kasbon != null
            ? 'Kasbon — ${receipt.kasbon!.customerName} (Sisa ${formatRupiah(receipt.kasbon!.totalDebt - receipt.kasbon!.paidDebt)})'
            : 'Kasbon',
      _ => trx.paymentMethod,
    };
  }

  /// Template Nota Pelanggan WhatsApp sesuai Spesifikasi Teknis Bab 5.3:
  /// ```text
  /// *TOKO AYUK — Sembako & Gas*
  /// No. Struk : NATA-D1-261125-0001 | 25 Nov 2026 10:05
  /// Kasir     : Siti Rahayu
  /// --------------------------------
  /// Beras Pandan 5kg (1 Karung)   Rp68.000
  /// --------------------------------
  /// Subtotal  : Rp93.000
  /// Diskon    : Rp0
  /// *TOTAL    : Rp93.000*
  /// Metode    : Tunai (Bayar Rp100.000 | Kembali Rp7.000)
  /// Terima kasih telah berbelanja!
  /// ```
  static String formatWhatsAppReceipt(CheckoutReceipt receipt) {
    final store = receipt.store;
    final trx = receipt.transaction;
    final headerTitle = store.receiptHeader.trim().isNotEmpty
        ? store.receiptHeader.trim()
        : store.storeName.toUpperCase();
    final footerText = store.receiptFooter.trim().isNotEmpty
        ? store.receiptFooter.trim()
        : 'Terima kasih telah berbelanja!';

    final totalItemDiscounts = receipt.items.fold<int>(
      0,
      (sum, item) => sum + item.itemDiscount,
    );
    final totalDiscount = trx.discountAmount + totalItemDiscounts;

    final lines = <String>[
      '*$headerTitle*',
      'No. Struk : ${trx.invoiceNo} | ${formatReceiptTimestamp(trx.trxDate)}',
      'Kasir     : ${receipt.cashierName}',
      '--------------------------------',
    ];

    for (final item in receipt.items) {
      final left =
          '${item.productNameSnapshot} (${item.qty} ${item.unitNameSnapshot})';
      final right = formatRupiah(item.lineSubtotal);
      lines.add('$left  $right');
      if (item.itemDiscount > 0) {
        lines.add('  Diskon item: -${formatRupiah(item.itemDiscount)}');
      }
    }

    lines.addAll([
      '--------------------------------',
      'Subtotal  : ${formatRupiah(trx.subtotal)}',
      'Diskon    : ${formatRupiah(totalDiscount)}',
      '*TOTAL    : ${formatRupiah(trx.totalAmount)}*',
      'Metode    : ${formatPaymentSummary(receipt)}',
      footerText,
    ]);

    return lines.join('\n');
  }

  /// Menghasilkan payload ESC/POS untuk printer thermal Bluetooth 58mm (32 char)
  /// atau 80mm (48 char) dengan pemotongan nama produk maksimal 2 baris.
  static List<int> buildEscPosBytes(CheckoutReceipt receipt, {int? paperSize}) {
    final size = paperSize ?? receipt.store.paperSize;
    final width = size == NataConstants.paperSize80mm ? 48 : 32;
    final divider = '-' * width;
    final bytes = <int>[];

    // ESC @ (Initialize printer)
    bytes.addAll([0x1B, 0x40]);

    void setAlign(int mode) => bytes.addAll([0x1B, 0x61, mode]); // 0=L,1=C,2=R
    void setBold(bool on) => bytes.addAll([0x1B, 0x45, on ? 1 : 0]);
    void writeLine(String text) {
      bytes.addAll(latin1.encode(sanitizeAscii(text)));
      bytes.add(0x0A);
    }

    final header = receipt.store.receiptHeader.trim().isNotEmpty
        ? receipt.store.receiptHeader.trim()
        : receipt.store.storeName.toUpperCase();

    setAlign(1);
    setBold(true);
    for (final line in wrapText(header, width, maxLines: 2)) {
      writeLine(line);
    }
    setBold(false);
    if (receipt.store.address.trim().isNotEmpty) {
      for (final line in wrapText(
        receipt.store.address.trim(),
        width,
        maxLines: 2,
      )) {
        writeLine(line);
      }
    }
    writeLine(divider);

    setAlign(0);
    writeLine('No   : ${receipt.transaction.invoiceNo}');
    writeLine('Tgl  : ${formatReceiptTimestamp(receipt.transaction.trxDate)}');
    writeLine('Kasir: ${receipt.cashierName}');
    writeLine(divider);

    for (final item in receipt.items) {
      for (final nameLine in wrapText(
        item.productNameSnapshot,
        width,
        maxLines: 2,
      )) {
        writeLine(nameLine);
      }
      final qtyPrice =
          '${item.qty} ${item.unitNameSnapshot} x ${formatRupiah(item.sellPriceSnapshot)}';
      final subtotalStr = formatRupiah(item.lineSubtotal);
      writeLine(leftRight(qtyPrice, subtotalStr, width));
      if (item.itemDiscount > 0) {
        writeLine(
          leftRight(
            '  Diskon item',
            '-${formatRupiah(item.itemDiscount)}',
            width,
          ),
        );
      }
    }

    final trx = receipt.transaction;
    writeLine(divider);
    writeLine(leftRight('Subtotal', formatRupiah(trx.subtotal), width));
    if (trx.discountAmount > 0) {
      writeLine(
        leftRight('Diskon Nota', '-${formatRupiah(trx.discountAmount)}', width),
      );
    }
    setBold(true);
    writeLine(leftRight('TOTAL', formatRupiah(trx.totalAmount), width));
    setBold(false);
    writeLine(leftRight('Metode', trx.paymentMethod, width));
    if (trx.paymentMethod == PaymentMethod.tunai) {
      writeLine(leftRight('Bayar', formatRupiah(trx.paidAmount), width));
      writeLine(leftRight('Kembali', formatRupiah(trx.changeAmount), width));
    } else if (trx.paymentMethod == PaymentMethod.kasbon &&
        receipt.kasbon != null) {
      writeLine(leftRight('Pelanggan', receipt.kasbon!.customerName, width));
    }

    writeLine(divider);
    setAlign(1);
    final footer = receipt.store.receiptFooter.trim().isNotEmpty
        ? receipt.store.receiptFooter.trim()
        : 'Terima kasih telah berbelanja!';
    for (final line in wrapText(footer, width, maxLines: 2)) {
      writeLine(line);
    }

    // Feed 3 lines & partial cut (GS V 66 0)
    bytes.addAll([0x0A, 0x0A, 0x0A, 0x1D, 0x56, 0x42, 0x00]);
    return bytes;
  }

  static String leftRight(String left, String right, int width) {
    final cleanLeft = sanitizeAscii(left);
    final cleanRight = sanitizeAscii(right);
    final space = width - cleanLeft.length - cleanRight.length;
    if (space >= 1) {
      return '$cleanLeft${' ' * space}$cleanRight';
    }
    final maxLeft = width - cleanRight.length - 1;
    if (maxLeft <= 0) return cleanRight;
    return '${cleanLeft.substring(0, maxLeft)} $cleanRight';
  }

  static List<String> wrapText(String text, int width, {int maxLines = 2}) {
    final clean = sanitizeAscii(text).trim();
    if (clean.length <= width) return [clean];
    final result = <String>[];
    var remaining = clean;
    while (remaining.isNotEmpty && result.length < maxLines) {
      if (remaining.length <= width || result.length == maxLines - 1) {
        result.add(
          remaining.length <= width ? remaining : remaining.substring(0, width),
        );
        break;
      }
      var breakAt = remaining.lastIndexOf(' ', width);
      if (breakAt <= 0) breakAt = width;
      result.add(remaining.substring(0, breakAt).trimRight());
      remaining = remaining.substring(breakAt).trimLeft();
    }
    return result;
  }

  static String sanitizeAscii(String input) {
    return input
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll('·', '.')
        .replaceAll(RegExp(r'[^\x20-\x7E]'), '');
  }
}
