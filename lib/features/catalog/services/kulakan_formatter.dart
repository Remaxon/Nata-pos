import 'package:share_plus/share_plus.dart';

import '../../../core/utils/currency_formatter.dart';
import '../../../data/local/app_database.dart';

/// Item baris pesanan kulakan untuk diformat ke pesan WhatsApp Supplier.
class KulakanOrderEntry {
  const KulakanOrderEntry({
    required this.product,
    required this.orderQty,
  });

  final Product product;
  final int orderQty;

  int get estimatedCapital => orderQty * product.costPrice;
}

/// Pemformat & pengirim Daftar Pesanan Kulakan Supplier via WhatsApp Share Intent
/// sesuai Spesifikasi Teknis Bab 5.3.
abstract final class KulakanFormatter {
  static const List<String> _monthsFullId = [
    'Januari',
    'Februari',
    'Maret',
    'April',
    'Mei',
    'Juni',
    'Juli',
    'Agustus',
    'September',
    'Oktober',
    'November',
    'Desember',
  ];

  /// Menghasilkan teks Daftar Kulakan Supplier sesuai template resmi:
  /// ```text
  /// *DAFTAR PESANAN KULAKAN — TOKO AYUK*
  /// Tanggal: 25 November 2026
  /// 1. Minyak Goreng 2L — 10 Botol (Est. Rp280.000)
  /// Total Estimasi Modal: Rp280.000
  /// Mohon konfirmasi ketersediaan stok. Terima kasih.
  /// ```
  static String formatSupplierOrder({
    required String storeName,
    required List<KulakanOrderEntry> entries,
    DateTime? date,
  }) {
    final now = date ?? DateTime.now();
    final formattedDate =
        '${now.day} ${_monthsFullId[now.month - 1]} ${now.year}';
    final totalCapital = entries.fold<int>(
      0,
      (sum, entry) => sum + entry.estimatedCapital,
    );

    final lines = <String>[
      '*DAFTAR PESANAN KULAKAN — ${storeName.trim().toUpperCase()}*',
      'Tanggal: $formattedDate',
    ];

    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      lines.add(
        '${i + 1}. ${entry.product.name} — ${entry.orderQty} ${entry.product.baseUnit} (Est. ${formatRupiah(entry.estimatedCapital)})',
      );
    }

    lines.addAll([
      'Total Estimasi Modal: ${formatRupiah(totalCapital)}',
      'Mohon konfirmasi ketersediaan stok. Terima kasih.',
    ]);

    return lines.join('\n');
  }

  /// Membagikan teks Daftar Kulakan ke WhatsApp / Android Share Sheet.
  static Future<String> shareSupplierOrder({
    required String storeName,
    required List<KulakanOrderEntry> entries,
    DateTime? date,
  }) async {
    final text = formatSupplierOrder(
      storeName: storeName,
      entries: entries,
      date: date,
    );
    await SharePlus.instance.share(
      ShareParams(
        text: text,
        subject: 'Daftar Pesanan Kulakan — $storeName',
      ),
    );
    return text;
  }
}
