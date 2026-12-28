import 'dart:io';

import 'package:drift/drift.dart';
import 'package:excel/excel.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/chunked_query.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../data/local/app_database.dart';
import '../../auth/domain/rbac_guard.dart';
import '../../pos/services/receipt_formatter.dart';

/// Bucket ringkasan laba per minggu (Mgg 1–Mgg 4) dalam satu bulan kalender.
class WeeklyProfitBucket {
  const WeeklyProfitBucket({
    required this.weekNumber,
    required this.label,
    required this.dayRangeLabel,
    required this.revenue,
    required this.discount,
    required this.hpp,
    required this.profit,
  });

  final int weekNumber;
  final String label;
  final String dayRangeLabel;
  final int revenue;
  final int discount;
  final int hpp;
  final int profit;
}

/// Rincian 1 baris transaksi untuk Sheet 2 Excel & lampiran PDF.
class ReportTransactionRow {
  const ReportTransactionRow({
    required this.invoiceNo,
    required this.trxDate,
    required this.cashierName,
    required this.paymentMethod,
    required this.status,
    required this.subtotal,
    required this.discount,
    required this.totalAmount,
    required this.hpp,
    required this.profit,
  });

  final String invoiceNo;
  final String trxDate;
  final String cashierName;
  final String paymentMethod;
  final String status;
  final int subtotal;
  final int discount;
  final int totalAmount;
  final int hpp;
  final int profit;
}

/// Rincian 1 produk aktif untuk Sheet 3 Excel (Stok & Kasbon).
class ReportStockRow {
  const ReportStockRow({
    required this.name,
    required this.category,
    required this.baseUnit,
    required this.stockQty,
    required this.minStock,
    required this.costPrice,
    required this.sellPrice,
  });

  final String name;
  final String category;
  final String baseUnit;
  final int stockQty;
  final int minStock;
  final int costPrice;
  final int sellPrice;

  int get inventoryCostValue => stockQty * costPrice;
}

/// Rincian 1 piutang kasbon belum lunas untuk Sheet 3 Excel.
class ReportKasbonRow {
  const ReportKasbonRow({
    required this.customerName,
    required this.customerPhone,
    required this.customerAddress,
    required this.invoiceNo,
    required this.totalDebt,
    required this.paidDebt,
    required this.remainingDebt,
  });

  final String customerName;
  final String? customerPhone;
  final String? customerAddress;
  final String invoiceNo;
  final int totalDebt;
  final int paidDebt;
  final int remainingDebt;
}

/// Laporan Laba/Rugi Bulanan berbasis Akrual (khusus Role Master).
///
/// Menghitung hanya transaksi `COMPLETED`:
/// - `Laba Bersih = Omzet Kotor - Total Diskon - Total HPP (cost_price_snapshot)`
/// - Baris terpisah **`Piutang Belum Tertagih`** (`SUM(total_debt - paid_debt)`
///   dari `kasbon_records` berstatus `BELUM_LUNAS`).
class MonthlyProfitLossReport {
  const MonthlyProfitLossReport({
    required this.storeName,
    required this.year,
    required this.month,
    required this.periodLabel,
    required this.grossRevenue,
    required this.totalDiscount,
    required this.totalHpp,
    required this.netProfit,
    required this.uncollectedReceivables,
    required this.completedCount,
    required this.voidedCount,
    required this.weeklyProfits,
    required this.transactions,
    required this.stocks,
    required this.unpaidKasbons,
  });

  final String storeName;
  final int year;
  final int month;
  final String periodLabel;
  final int grossRevenue;
  final int totalDiscount;
  final int totalHpp;
  final int netProfit;
  final int uncollectedReceivables;
  final int completedCount;
  final int voidedCount;
  final List<WeeklyProfitBucket> weeklyProfits;
  final List<ReportTransactionRow> transactions;
  final List<ReportStockRow> stocks;
  final List<ReportKasbonRow> unpaidKasbons;
}

/// Layanan kalkulasi Laporan Laba/Rugi Bulanan (Akrual) serta Ekspor PDF & Excel 3 Sheet.
class ProfitLossReportService {
  ProfitLossReportService(this._db);

  final AppDatabase _db;

  static const List<String> monthNamesId = [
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

  static String formatPeriodLabel(int year, int month) =>
      '${monthNamesId[month - 1]} $year';

  /// Menyusun laporan Laba/Rugi bulanan berbasis akrual untuk [year]-[month] lokal.
  Future<MonthlyProfitLossReport> generateMonthlyReport({
    required String storeId,
    required String actorRole,
    required int year,
    required int month,
  }) async {
    RbacGuard.assertMasterAccess(
      actorRole,
      action: 'mengakses Laporan Laba/Rugi Bulanan',
    );

    final store = await (_db.select(
      _db.stores,
    )..where((t) => t.storeId.equals(storeId))).getSingle();

    final users = await (_db.select(
      _db.users,
    )..where((t) => t.storeId.equals(storeId))).get();
    final userNames = {for (final u in users) u.userId: u.fullName};

    final startLocal = DateTime(year, month, 1);
    final endLocal = DateTime(year, month + 1, 1);
    // Gunakan indeks komposit `idx_trx_store_date (store_id, trx_date, status)`
    // dengan margin ±1 hari untuk toleransi format zona waktu ISO-8601, lalu
    // saring batas bulan lokal persis di Dart agar tidak memuat histori lintas tahun.
    final queryStartIso = startLocal
        .subtract(const Duration(days: 1))
        .toUtc()
        .toIso8601String();
    final queryEndIso = endLocal
        .add(const Duration(days: 1))
        .toUtc()
        .toIso8601String();

    final candidateTrxs =
        await (_db.select(_db.transactions)
              ..where(
                (t) =>
                    t.storeId.equals(storeId) &
                    t.trxDate.isBiggerOrEqualValue(queryStartIso) &
                    t.trxDate.isSmallerThanValue(queryEndIso),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.trxDate)]))
            .get();

    final monthTrxs = candidateTrxs.where((trx) {
      final parsed = DateTime.tryParse(trx.trxDate)?.toLocal();
      if (parsed == null) return false;
      return !parsed.isBefore(startLocal) && parsed.isBefore(endLocal);
    }).toList();

    final trxIds = monthTrxs.map((t) => t.trxId).toList();
    final itemsByTrx = <String, List<TransactionItem>>{};
    if (trxIds.isNotEmpty) {
      final allItems = await fetchInChunks<String, TransactionItem>(
        trxIds,
        (chunk) => (_db.select(
          _db.transactionItems,
        )..where((t) => t.trxId.isIn(chunk))).get(),
      );
      for (final item in allItems) {
        itemsByTrx.putIfAbsent(item.trxId, () => []).add(item);
      }
    }

    var grossRevenue = 0;
    var totalDiscount = 0;
    var totalHpp = 0;
    var completedCount = 0;
    var voidedCount = 0;

    final weekRev = List<int>.filled(4, 0);
    final weekDisc = List<int>.filled(4, 0);
    final weekHpp = List<int>.filled(4, 0);

    final trxRows = <ReportTransactionRow>[];

    for (final trx in monthTrxs) {
      final items = itemsByTrx[trx.trxId] ?? const [];
      var trxGross = 0;
      var trxItemDiscount = 0;
      var trxHpp = 0;
      for (final item in items) {
        trxGross += item.qty * item.sellPriceSnapshot;
        trxItemDiscount += item.itemDiscount;
        trxHpp += item.qty * item.costPriceSnapshot;
      }
      final trxDiscount = trx.discountAmount + trxItemDiscount;
      final trxProfit = trxGross - trxDiscount - trxHpp;

      trxRows.add(
        ReportTransactionRow(
          invoiceNo: trx.invoiceNo,
          trxDate: trx.trxDate,
          cashierName: userNames[trx.cashierId] ?? 'Kasir',
          paymentMethod: trx.paymentMethod,
          status: trx.status,
          subtotal: trxGross,
          discount: trxDiscount,
          totalAmount: trx.totalAmount,
          hpp: trxHpp,
          profit: trx.status == TransactionStatus.completed ? trxProfit : 0,
        ),
      );

      if (trx.status == TransactionStatus.completed) {
        completedCount++;
        grossRevenue += trxGross;
        totalDiscount += trxDiscount;
        totalHpp += trxHpp;

        final parsedLocal = DateTime.tryParse(trx.trxDate)?.toLocal();
        final day = parsedLocal?.day ?? 1;
        final bucketIdx = ((day - 1) ~/ 7).clamp(0, 3);
        weekRev[bucketIdx] += trxGross;
        weekDisc[bucketIdx] += trxDiscount;
        weekHpp[bucketIdx] += trxHpp;
      } else {
        voidedCount++;
      }
    }

    final lastDayOfMonth = DateTime(year, month + 1, 0).day;
    final dayRanges = [
      'Tgl 1-7',
      'Tgl 8-14',
      'Tgl 15-21',
      'Tgl 22-$lastDayOfMonth',
    ];
    final weeklyProfits = List<WeeklyProfitBucket>.generate(4, (i) {
      return WeeklyProfitBucket(
        weekNumber: i + 1,
        label: 'Mgg ${i + 1}',
        dayRangeLabel: dayRanges[i],
        revenue: weekRev[i],
        discount: weekDisc[i],
        hpp: weekHpp[i],
        profit: weekRev[i] - weekDisc[i] - weekHpp[i],
      );
    });

    // Baris terpisah: Piutang Belum Tertagih (kasbon BELUM_LUNAS)
    final unpaidKasbonEntities =
        await (_db.select(_db.kasbonRecords)
              ..where(
                (t) =>
                    t.storeId.equals(storeId) &
                    t.status.equals(KasbonStatus.belumLunas),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
            .get();

    final invoiceByTrxId = {for (final t in monthTrxs) t.trxId: t.invoiceNo};
    final missingKasbonTrxIds = unpaidKasbonEntities
        .map((k) => k.trxId)
        .where((id) => !invoiceByTrxId.containsKey(id))
        .toSet();
    if (missingKasbonTrxIds.isNotEmpty) {
      final extraTrxs = await fetchInChunks<String, PosTransaction>(
        missingKasbonTrxIds,
        (chunk) => (_db.select(
          _db.transactions,
        )..where((t) => t.trxId.isIn(chunk))).get(),
      );
      for (final t in extraTrxs) {
        invoiceByTrxId[t.trxId] = t.invoiceNo;
      }
    }

    var uncollectedReceivables = 0;
    final unpaidKasbons = <ReportKasbonRow>[];
    for (final k in unpaidKasbonEntities) {
      final rem = (k.totalDebt - k.paidDebt).clamp(0, k.totalDebt);
      uncollectedReceivables += rem;
      unpaidKasbons.add(
        ReportKasbonRow(
          customerName: k.customerName,
          customerPhone: k.customerPhone,
          customerAddress: k.customerAddress,
          invoiceNo: invoiceByTrxId[k.trxId] ?? '-',
          totalDebt: k.totalDebt,
          paidDebt: k.paidDebt,
          remainingDebt: rem,
        ),
      );
    }

    // Daftar stok aktif untuk Sheet 3 Excel
    final activeProducts =
        await (_db.select(_db.products)
              ..where(
                (t) => t.storeId.equals(storeId) & t.isArchived.equals(false),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.name)]))
            .get();
    final stocks = activeProducts
        .map(
          (p) => ReportStockRow(
            name: p.name,
            category: p.category,
            baseUnit: p.baseUnit,
            stockQty: p.stockQty,
            minStock: p.minStock,
            costPrice: p.costPrice,
            sellPrice: p.sellPrice,
          ),
        )
        .toList();

    return MonthlyProfitLossReport(
      storeName: store.storeName,
      year: year,
      month: month,
      periodLabel: formatPeriodLabel(year, month),
      grossRevenue: grossRevenue,
      totalDiscount: totalDiscount,
      totalHpp: totalHpp,
      netProfit: grossRevenue - totalDiscount - totalHpp,
      uncollectedReceivables: uncollectedReceivables,
      completedCount: completedCount,
      voidedCount: voidedCount,
      weeklyProfits: weeklyProfits,
      transactions: trxRows,
      stocks: stocks,
      unpaidKasbons: unpaidKasbons,
    );
  }

  /// Membuat dokumen PDF A4 Laporan Laba/Rugi Bulanan (100% offline).
  Future<Uint8List> buildPdfBytes(MonthlyProfitLossReport report) async {
    final doc = pw.Document(
      title: 'Laporan Laba Rugi ${report.periodLabel}',
      author: report.storeName,
    );

    const primaryColor = PdfColor.fromInt(0xFF1D63ED);
    const darkText = PdfColor.fromInt(0xFF0F172A);
    const mutedText = PdfColor.fromInt(0xFF475569);
    const borderColor = PdfColor.fromInt(0xFFE2E8F0);
    const softBlue = PdfColor.fromInt(0xFFEFF6FF);
    const warningBg = PdfColor.fromInt(0xFFFEF3C7);
    const warningText = PdfColor.fromInt(0xFF92400E);

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        maxPages: 500,
        build: (context) => [
          // Header Biru Solid
          pw.Container(
            padding: const pw.EdgeInsets.all(16),
            decoration: pw.BoxDecoration(
              color: primaryColor,
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      report.storeName.toUpperCase(),
                      style: pw.TextStyle(
                        color: PdfColors.white,
                        fontSize: 16,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      'Laporan Laba/Rugi Bulanan (Basis Akrual)',
                      style: const pw.TextStyle(
                        color: PdfColors.white,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
                pw.Text(
                  report.periodLabel,
                  style: pw.TextStyle(
                    color: PdfColors.white,
                    fontSize: 13,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 16),

          // Ringkasan Keuangan
          pw.Text(
            'Ringkasan Keuangan',
            style: pw.TextStyle(
              fontSize: 13,
              fontWeight: pw.FontWeight.bold,
              color: darkText,
            ),
          ),
          pw.SizedBox(height: 8),
          pw.Table(
            border: pw.TableBorder.all(color: borderColor, width: 0.7),
            columnWidths: const {
              0: pw.FlexColumnWidth(3),
              1: pw.FlexColumnWidth(2),
            },
            children: [
              _pdfSummaryRow(
                'Omzet Kotor (${report.completedCount} transaksi selesai)',
                formatRupiah(report.grossRevenue),
              ),
              _pdfSummaryRow(
                'Total Potongan / Diskon',
                '-${formatRupiah(report.totalDiscount)}',
              ),
              _pdfSummaryRow(
                'Total HPP (Harga Modal Snapshot)',
                '-${formatRupiah(report.totalHpp)}',
              ),
              _pdfSummaryRow(
                'LABA BERSIH',
                formatRupiah(report.netProfit),
                isHighlight: true,
                bgColor: softBlue,
                valueColor: primaryColor,
              ),
              _pdfSummaryRow(
                'Piutang Belum Tertagih (Kasbon Belum Lunas)',
                formatRupiah(report.uncollectedReceivables),
                isHighlight: true,
                bgColor: warningBg,
                valueColor: warningText,
              ),
            ],
          ),
          pw.SizedBox(height: 16),

          // Laba per Minggu
          pw.Text(
            'Laba per Minggu',
            style: pw.TextStyle(
              fontSize: 13,
              fontWeight: pw.FontWeight.bold,
              color: darkText,
            ),
          ),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
              fontSize: 10,
            ),
            headerDecoration: const pw.BoxDecoration(color: primaryColor),
            cellStyle: const pw.TextStyle(fontSize: 10, color: darkText),
            border: pw.TableBorder.all(color: borderColor, width: 0.5),
            headers: const [
              'Minggu',
              'Rentang',
              'Omzet',
              'Diskon',
              'HPP',
              'Laba Bersih',
            ],
            data: report.weeklyProfits
                .map(
                  (w) => [
                    w.label,
                    w.dayRangeLabel,
                    formatRupiah(w.revenue),
                    formatRupiah(w.discount),
                    formatRupiah(w.hpp),
                    formatRupiah(w.profit),
                  ],
                )
                .toList(),
          ),
          pw.SizedBox(height: 16),

          // Rincian Transaksi
          pw.Text(
            'Rincian Transaksi (${report.transactions.length})',
            style: pw.TextStyle(
              fontSize: 13,
              fontWeight: pw.FontWeight.bold,
              color: darkText,
            ),
          ),
          pw.SizedBox(height: 8),
          if (report.transactions.isEmpty)
            pw.Text(
              'Belum ada transaksi pada periode ${report.periodLabel}.',
              style: const pw.TextStyle(fontSize: 10, color: mutedText),
            )
          else
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
                fontSize: 9,
              ),
              headerDecoration: const pw.BoxDecoration(color: primaryColor),
              cellStyle: const pw.TextStyle(fontSize: 8.5, color: darkText),
              border: pw.TableBorder.all(color: borderColor, width: 0.5),
              headers: const [
                'No. Struk',
                'Tanggal',
                'Metode',
                'Status',
                'Total',
                'HPP',
                'Laba',
              ],
              data: report.transactions
                  .map(
                    (t) => [
                      t.invoiceNo,
                      ReceiptFormatter.formatReceiptTimestamp(t.trxDate),
                      t.paymentMethod,
                      t.status,
                      formatRupiah(t.totalAmount),
                      formatRupiah(t.hpp),
                      formatRupiah(t.profit),
                    ],
                  )
                  .toList(),
            ),
        ],
      ),
    );

    return doc.save();
  }

  static pw.TableRow _pdfSummaryRow(
    String label,
    String value, {
    bool isHighlight = false,
    PdfColor? bgColor,
    PdfColor? valueColor,
  }) {
    return pw.TableRow(
      decoration: bgColor != null ? pw.BoxDecoration(color: bgColor) : null,
      children: [
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: pw.Text(
            label,
            style: pw.TextStyle(
              fontSize: 10,
              fontWeight: isHighlight
                  ? pw.FontWeight.bold
                  : pw.FontWeight.normal,
              color: valueColor ?? const PdfColor.fromInt(0xFF0F172A),
            ),
          ),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: pw.Text(
            value,
            textAlign: pw.TextAlign.right,
            style: pw.TextStyle(
              fontSize: 10,
              fontWeight: pw.FontWeight.bold,
              color: valueColor ?? const PdfColor.fromInt(0xFF0F172A),
            ),
          ),
        ),
      ],
    );
  }

  /// Membuat workbook Excel `.xlsx` dengan **3 Sheet**:
  /// 1. `Ringkasan Laba Rugi`
  /// 2. `Rincian Transaksi`
  /// 3. `Stok & Kasbon`
  Uint8List buildExcelBytes(MonthlyProfitLossReport report) {
    final excel = Excel.createExcel();
    const sheetSummaryName = 'Ringkasan Laba Rugi';
    const sheetTrxName = 'Rincian Transaksi';
    const sheetStockKasbonName = 'Stok & Kasbon';

    final defaultSheet = excel.getDefaultSheet() ?? 'Sheet1';
    excel.rename(defaultSheet, sheetSummaryName);

    // Sheet 1: Ringkasan Laba Rugi
    final s1 = excel[sheetSummaryName];
    s1.appendRow([TextCellValue('LAPORAN LABA/RUGI BULANAN — NATA POS')]);
    s1.appendRow([TextCellValue('Toko'), TextCellValue(report.storeName)]);
    s1.appendRow([TextCellValue('Periode'), TextCellValue(report.periodLabel)]);
    s1.appendRow([TextCellValue('')]);
    s1.appendRow([TextCellValue('Komponen'), TextCellValue('Nominal (Rp)')]);
    s1.appendRow([
      TextCellValue('Omzet Kotor (COMPLETED)'),
      IntCellValue(report.grossRevenue),
    ]);
    s1.appendRow([
      TextCellValue('Total Diskon'),
      IntCellValue(report.totalDiscount),
    ]);
    s1.appendRow([
      TextCellValue('Total HPP (Snapshot)'),
      IntCellValue(report.totalHpp),
    ]);
    s1.appendRow([
      TextCellValue('Laba Bersih'),
      IntCellValue(report.netProfit),
    ]);
    s1.appendRow([
      TextCellValue('Piutang Belum Tertagih (Kasbon)'),
      IntCellValue(report.uncollectedReceivables),
    ]);
    s1.appendRow([
      TextCellValue('Jumlah Transaksi Selesai'),
      IntCellValue(report.completedCount),
    ]);
    s1.appendRow([
      TextCellValue('Jumlah Transaksi VOID'),
      IntCellValue(report.voidedCount),
    ]);
    s1.appendRow([TextCellValue('')]);
    s1.appendRow([
      TextCellValue('Minggu'),
      TextCellValue('Rentang'),
      TextCellValue('Omzet'),
      TextCellValue('Diskon'),
      TextCellValue('HPP'),
      TextCellValue('Laba Bersih'),
    ]);
    for (final w in report.weeklyProfits) {
      s1.appendRow([
        TextCellValue(w.label),
        TextCellValue(w.dayRangeLabel),
        IntCellValue(w.revenue),
        IntCellValue(w.discount),
        IntCellValue(w.hpp),
        IntCellValue(w.profit),
      ]);
    }

    // Sheet 2: Rincian Transaksi
    final s2 = excel[sheetTrxName];
    s2.appendRow([
      TextCellValue('No. Struk'),
      TextCellValue('Tanggal'),
      TextCellValue('Kasir'),
      TextCellValue('Metode'),
      TextCellValue('Status'),
      TextCellValue('Omzet Kotor'),
      TextCellValue('Diskon'),
      TextCellValue('Total Tagihan'),
      TextCellValue('HPP Snapshot'),
      TextCellValue('Laba Bersih'),
    ]);
    for (final t in report.transactions) {
      s2.appendRow([
        TextCellValue(t.invoiceNo),
        TextCellValue(ReceiptFormatter.formatReceiptTimestamp(t.trxDate)),
        TextCellValue(t.cashierName),
        TextCellValue(t.paymentMethod),
        TextCellValue(t.status),
        IntCellValue(t.subtotal),
        IntCellValue(t.discount),
        IntCellValue(t.totalAmount),
        IntCellValue(t.hpp),
        IntCellValue(t.profit),
      ]);
    }

    // Sheet 3: Stok & Kasbon
    final s3 = excel[sheetStockKasbonName];
    s3.appendRow([TextCellValue('DAFTAR STOK AKTIF')]);
    s3.appendRow([
      TextCellValue('Nama Barang'),
      TextCellValue('Kategori'),
      TextCellValue('Satuan Dasar'),
      TextCellValue('Stok'),
      TextCellValue('Min. Stok'),
      TextCellValue('HPP'),
      TextCellValue('Harga Jual'),
      TextCellValue('Nilai Aset Modal'),
    ]);
    for (final p in report.stocks) {
      s3.appendRow([
        TextCellValue(p.name),
        TextCellValue(p.category),
        TextCellValue(p.baseUnit),
        IntCellValue(p.stockQty),
        IntCellValue(p.minStock),
        IntCellValue(p.costPrice),
        IntCellValue(p.sellPrice),
        IntCellValue(p.inventoryCostValue),
      ]);
    }

    s3.appendRow([TextCellValue('')]);
    s3.appendRow([TextCellValue('PIUTANG KASBON BELUM LUNAS')]);
    s3.appendRow([
      TextCellValue('Pelanggan'),
      TextCellValue('No. WA'),
      TextCellValue('Alamat'),
      TextCellValue('No. Struk'),
      TextCellValue('Total Utang'),
      TextCellValue('Sudah Dibayar'),
      TextCellValue('Sisa Piutang'),
    ]);
    for (final k in report.unpaidKasbons) {
      s3.appendRow([
        TextCellValue(k.customerName),
        TextCellValue(k.customerPhone ?? '-'),
        TextCellValue(k.customerAddress ?? '-'),
        TextCellValue(k.invoiceNo),
        IntCellValue(k.totalDebt),
        IntCellValue(k.paidDebt),
        IntCellValue(k.remainingDebt),
      ]);
    }

    final encoded = excel.save();
    return Uint8List.fromList(encoded ?? const <int>[]);
  }

  /// Menyimpan & membagikan laporan PDF lewat Android Share Sheet (`share_plus`).
  Future<String> exportAndSharePdf(MonthlyProfitLossReport report) async {
    final bytes = await buildPdfBytes(report);
    final safeMonth = report.month.toString().padLeft(2, '0');
    final fileName = 'NATA_LabaRugi_${report.year}-$safeMonth.pdf';
    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName',
    );
    await file.writeAsBytes(bytes, flush: true);

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/pdf')],
        subject:
            'Laporan Laba/Rugi ${report.periodLabel} — ${report.storeName}',
        text: 'Laporan Laba/Rugi ${report.periodLabel} (${report.storeName})',
      ),
    );
    return file.path;
  }

  /// Menyimpan & membagikan laporan Excel 3 sheet lewat Android Share Sheet (`share_plus`).
  Future<String> exportAndShareExcel(MonthlyProfitLossReport report) async {
    final bytes = buildExcelBytes(report);
    final safeMonth = report.month.toString().padLeft(2, '0');
    final fileName = 'NATA_LabaRugi_${report.year}-$safeMonth.xlsx';
    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName',
    );
    await file.writeAsBytes(bytes, flush: true);

    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile(
            file.path,
            mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          ),
        ],
        subject: 'Laporan Excel ${report.periodLabel} — ${report.storeName}',
        text:
            'Laporan Excel 3 Sheet ${report.periodLabel} (${report.storeName})',
      ),
    );
    return file.path;
  }
}
