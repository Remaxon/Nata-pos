import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../data/local/database_provider.dart';
import '../../../auth/domain/rbac_guard.dart';
import '../../../auth/providers/session_provider.dart';
import '../../providers/profile_providers.dart';
import '../../services/profit_loss_report_service.dart';

/// Layar 23 — Laporan Laba/Rugi Bulanan (Basis Akrual, Eksklusif Role Master):
/// - Omzet Kotor, Total Diskon, Total HPP (`cost_price_snapshot`), Laba Bersih
/// - Baris terpisah **`Piutang Belum Tertagih`**
/// - Grafik batang **Laba per Minggu** (Mgg 1–Mgg 4, Biru Solid, zero gradient)
/// - Ekspor PDF (`pdf`) & Excel 3 Sheet (`excel`) via `share_plus`
class ProfitLossReportScreen extends ConsumerStatefulWidget {
  const ProfitLossReportScreen({super.key});

  @override
  ConsumerState<ProfitLossReportScreen> createState() =>
      _ProfitLossReportScreenState();
}

class _ProfitLossReportScreenState
    extends ConsumerState<ProfitLossReportScreen> {
  bool _exportingPdf = false;
  bool _exportingExcel = false;

  Future<void> _exportPdf(MonthlyProfitLossReport report) async {
    if (_exportingPdf) return;
    setState(() => _exportingPdf = true);
    try {
      await ref.read(profitLossReportServiceProvider).exportAndSharePdf(report);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Gagal mengekspor PDF: $e')));
      }
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  Future<void> _exportExcel(MonthlyProfitLossReport report) async {
    if (_exportingExcel) return;
    setState(() => _exportingExcel = true);
    try {
      await ref
          .read(profitLossReportServiceProvider)
          .exportAndShareExcel(report);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Gagal mengekspor Excel: $e')));
      }
    } finally {
      if (mounted) setState(() => _exportingExcel = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (!RbacGuard.canAccessProfitLossReport(session.activeRole)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Akses Ditolak')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Laporan Laba/Rugi Bulanan hanya dapat diakses oleh role Master.',
              textAlign: TextAlign.center,
              style: NataTextStyles.body.copyWith(color: NataColors.danger),
            ),
          ),
        ),
      );
    }

    final period = ref.watch(reportMonthProvider);
    final reportAsync = ref.watch(monthlyProfitLossProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Laporan Laba/Rugi'),
        actions: [
          IconButton(
            tooltip: 'Segarkan laporan',
            onPressed: () => ref.invalidate(monthlyProfitLossProvider),
            icon: const Icon(LucideIcons.refreshCw, size: 20),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Pemilih Bulan (< November 2026 >)
            Container(
              color: NataColors.primary,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
              child: Container(
                decoration: BoxDecoration(
                  color: NataColors.surface,
                  borderRadius: BorderRadius.circular(NataRadius.button),
                ),
                child: Row(
                  children: [
                    IconButton(
                      key: const Key('report_prev_month_btn'),
                      tooltip: 'Bulan sebelumnya',
                      onPressed: () => ref
                          .read(reportMonthProvider.notifier)
                          .previousMonth(),
                      icon: const Icon(
                        LucideIcons.chevronLeft,
                        color: NataColors.textPrimary,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        ProfitLossReportService.formatPeriodLabel(
                          period.year,
                          period.month,
                        ),
                        key: const Key('report_period_label'),
                        textAlign: TextAlign.center,
                        style: NataTextStyles.title,
                      ),
                    ),
                    IconButton(
                      key: const Key('report_next_month_btn'),
                      tooltip: 'Bulan berikutnya',
                      onPressed: () =>
                          ref.read(reportMonthProvider.notifier).nextMonth(),
                      icon: const Icon(
                        LucideIcons.chevronRight,
                        color: NataColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            Expanded(
              child: reportAsync.when(
                loading: () => const Center(
                  child: CircularProgressIndicator(color: NataColors.primary),
                ),
                error: (err, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Gagal memuat laporan: $err',
                      textAlign: TextAlign.center,
                      style: NataTextStyles.body.copyWith(
                        color: NataColors.danger,
                      ),
                    ),
                  ),
                ),
                data: (report) {
                  if (report == null) {
                    return const Center(
                      child: Text('Data laporan tidak tersedia.'),
                    );
                  }

                  return ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      // Hero Card Laba Bersih (Biru Solid #1D63ED, ZERO gradient)
                      Container(
                        key: const Key('report_net_profit_card'),
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: NataColors.primary,
                          borderRadius: BorderRadius.circular(NataRadius.card),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Laba Bersih (Basis Akrual)',
                                    style: NataTextStyles.caption.copyWith(
                                      color: NataColors.primaryBorder,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: NataColors.primaryDark,
                                    borderRadius: BorderRadius.circular(
                                      NataRadius.pill,
                                    ),
                                  ),
                                  child: Text(
                                    '${report.completedCount} Nota',
                                    style: NataTextStyles.caption.copyWith(
                                      color: NataColors.surface,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              formatRupiah(report.netProfit),
                              key: const Key('report_net_profit_value'),
                              style: NataTextStyles.displayTotal.copyWith(
                                color: NataColors.surface,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Ringkasan Keuangan
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Ringkasan Keuangan',
                                style: NataTextStyles.title,
                              ),
                              const SizedBox(height: 12),
                              _SummaryRow(
                                label: 'Omzet Kotor',
                                value: formatRupiah(report.grossRevenue),
                              ),
                              _SummaryRow(
                                label: 'Total Diskon / Potongan',
                                value: '-${formatRupiah(report.totalDiscount)}',
                                valueColor: report.totalDiscount > 0
                                    ? NataColors.danger
                                    : NataColors.textPrimary,
                              ),
                              _SummaryRow(
                                label: 'Total HPP (Modal Snapshot)',
                                value: '-${formatRupiah(report.totalHpp)}',
                              ),
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 8),
                                child: Divider(),
                              ),
                              _SummaryRow(
                                label: 'Laba Bersih',
                                value: formatRupiah(report.netProfit),
                                isBold: true,
                                valueColor: report.netProfit >= 0
                                    ? NataColors.primary
                                    : NataColors.danger,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Baris Terpisah: Piutang Belum Tertagih (Wajib SRS & TC-06)
                      Container(
                        key: const Key('uncollected_receivables_card'),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: NataColors.warningBg,
                          borderRadius: BorderRadius.circular(NataRadius.card),
                          border: Border.all(color: NataColors.warning),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              LucideIcons.wallet,
                              color: NataColors.warning,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Piutang Belum Tertagih',
                                    style: NataTextStyles.title.copyWith(
                                      color: NataColors.warning,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${report.unpaidKasbons.length} pelanggan kasbon belum lunas (terpisah dari Laba Akrual).',
                                    softWrap: true,
                                    style: NataTextStyles.caption.copyWith(
                                      color: NataColors.warning,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              formatRupiah(report.uncollectedReceivables),
                              key: const Key('uncollected_receivables_value'),
                              style: NataTextStyles.price.copyWith(
                                color: NataColors.warning,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Grafik Laba per Minggu (Mgg 1 - Mgg 4)
                      Card(
                        key: const Key('weekly_profit_chart_card'),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Laba per Minggu',
                                style: NataTextStyles.title,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Perbandingan laba bersih mingguan dari transaksi COMPLETED.',
                                style: NataTextStyles.caption,
                              ),
                              const SizedBox(height: 16),
                              _WeeklyProfitBarChart(
                                buckets: report.weeklyProfits,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Tombol Ekspor PDF & Excel 3 Sheet
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              key: const Key('export_pdf_button'),
                              onPressed: _exportingPdf
                                  ? null
                                  : () => _exportPdf(report),
                              icon: _exportingPdf
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(LucideIcons.fileText, size: 18),
                              label: Text(
                                _exportingPdf ? 'Membuat...' : 'Ekspor PDF',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton.icon(
                              key: const Key('export_excel_button'),
                              onPressed: _exportingExcel
                                  ? null
                                  : () => _exportExcel(report),
                              icon: _exportingExcel
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: NataColors.surface,
                                      ),
                                    )
                                  : const Icon(
                                      LucideIcons.fileSpreadsheet,
                                      size: 18,
                                    ),
                              label: Text(
                                _exportingExcel ? 'Membuat...' : 'Ekspor Excel',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'File Excel berisi 3 sheet: Ringkasan Laba Rugi, Rincian Transaksi, dan Stok & Kasbon.',
                        textAlign: TextAlign.center,
                        softWrap: true,
                        style: NataTextStyles.caption.copyWith(
                          color: NataColors.textMuted,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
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
      padding: const EdgeInsets.only(bottom: 8),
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
          const SizedBox(width: 8),
          Text(
            value,
            style: NataTextStyles.price.copyWith(
              color: valueColor ?? NataColors.textPrimary,
              fontWeight: isBold ? FontWeight.w800 : FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _WeeklyProfitBarChart extends StatelessWidget {
  const _WeeklyProfitBarChart({required this.buckets});

  final List<WeeklyProfitBucket> buckets;

  static String _compactRupiah(int amount) {
    final abs = amount.abs();
    final sign = amount < 0 ? '-' : '';
    if (abs >= 1000000) {
      final jt = (abs / 1000000).toStringAsFixed(1).replaceAll('.', ',');
      return '$sign${jt}jt';
    }
    if (abs >= 1000) {
      final rb = (abs / 1000).round();
      return '$sign${rb}rb';
    }
    return '${sign}Rp$abs';
  }

  @override
  Widget build(BuildContext context) {
    final maxPositive = buckets.fold<int>(
      0,
      (prev, b) => math.max(prev, b.profit > 0 ? b.profit : 0),
    );
    var bestIndex = -1;
    for (var i = 0; i < buckets.length; i++) {
      if (buckets[i].profit > 0 &&
          (bestIndex == -1 || buckets[i].profit > buckets[bestIndex].profit)) {
        bestIndex = i;
      }
    }

    const maxBarHeight = 110.0;

    return SizedBox(
      height: 170,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < buckets.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    _compactRupiah(buckets[i].profit),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NataTextStyles.caption.copyWith(
                      color: i == bestIndex
                          ? NataColors.primary
                          : NataColors.textSecondary,
                      fontWeight: FontWeight.w700,
                      fontFeatures: NataTextStyles.tabularFigures,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    height: maxPositive <= 0
                        ? 14
                        : math.max(
                            14,
                            ((buckets[i].profit > 0 ? buckets[i].profit : 0) /
                                    maxPositive) *
                                maxBarHeight,
                          ),
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: i == bestIndex
                          ? NataColors.primary
                          : (buckets[i].profit < 0
                                ? NataColors.dangerBg
                                : NataColors.primarySoft),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: i == bestIndex
                            ? NataColors.primary
                            : (buckets[i].profit < 0
                                  ? NataColors.danger
                                  : NataColors.primaryBorder),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    buckets[i].label,
                    style: NataTextStyles.caption.copyWith(
                      color: i == bestIndex
                          ? NataColors.textPrimary
                          : NataColors.textSecondary,
                      fontWeight: i == bestIndex
                          ? FontWeight.w700
                          : FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
