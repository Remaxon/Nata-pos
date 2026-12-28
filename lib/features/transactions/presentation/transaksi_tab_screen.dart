import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/nata_filter_chip.dart';
import '../../../core/widgets/nata_skeleton.dart';
import '../../auth/domain/rbac_guard.dart';
import '../../auth/providers/session_provider.dart';
import '../../cloud/presentation/widgets/sync_status_badge.dart';
import '../../onboarding_tour/domain/tour_models.dart';
import '../../onboarding_tour/providers/onboarding_tour_provider.dart';
import '../../pos/services/receipt_formatter.dart';
import '../data/transaction_repository.dart';
import '../providers/transactions_provider.dart';
import 'widgets/kasbon_payment_sheet.dart';
import 'widgets/transaction_detail_sheet.dart';

/// Tab 3 — Transaksi (Layar 17–19: Riwayat Transaksi & Buku Kasbon).
///
/// - **Role Kasir**: sub-tab Riwayat murni Read-Only (lihat detail, cetak ulang,
///   kirim WA; tanpa tombol Void).
/// - **Role Master**: sub-tab Riwayat + Detail Transaksi dengan fitur Void ACID
///   (alasan min. 5 karakter, anti-double-void, pengembalian stok & kasbon VOID).
/// - **Buku Kasbon**: kartu Total Piutang Belum Lunas, daftar pelanggan (nama,
///   no. WA, alamat jika diisi, sisa utang, status), dan modal Catat Bayar Cicilan.
class TransaksiTabScreen extends ConsumerStatefulWidget {
  const TransaksiTabScreen({super.key});

  @override
  ConsumerState<TransaksiTabScreen> createState() => _TransaksiTabScreenState();
}

class _TransaksiTabScreenState extends ConsumerState<TransaksiTabScreen> {
  int _selectedSubTab = 0;

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final tourAnchors = ref.watch(tourTargetRegistryProvider);
    final canVoid = RbacGuard.canVoidTransaction(session.activeRole);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Riwayat & Kasbon'),
        actions: [
          const Center(child: SyncStatusBadge()),
          IconButton(
            tooltip: 'Muat ulang',
            onPressed: () {
              ref.invalidate(transactionHistoryProvider);
              ref.invalidate(stockReturnHistoryProvider);
              ref.invalidate(kasbonListProvider);
            },
            icon: const Icon(LucideIcons.refreshCw, size: 20),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Sub-tab Switcher (SegmentedButton Biru Solid kontras WCAG)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: KeyedSubtree(
                key: tourAnchors.keyFor(TourTargetId.transaksiSubtabSwitch),
                child: SegmentedButton<int>(
                  key: const Key('transaksi_subtab_segmented'),
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment<int>(
                      value: 0,
                      label: Text('Riwayat Transaksi'),
                    ),
                    ButtonSegment<int>(value: 1, label: Text('Buku Kasbon')),
                  ],
                  selected: {_selectedSubTab},
                  onSelectionChanged: (selection) {
                    setState(() => _selectedSubTab = selection.first);
                  },
                ),
              ),
            ),
            Expanded(
              child: _selectedSubTab == 0
                  ? _TransactionHistorySubTab(canVoid: canVoid)
                  : const _BukuKasbonSubTab(),
            ),
          ],
        ),
      ),
    );
  }
}

class _TransactionHistorySubTab extends ConsumerWidget {
  const _TransactionHistorySubTab({required this.canVoid});

  final bool canVoid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeFilter = ref.watch(transactionHistoryFilterProvider);
    final historyAsync = ref.watch(transactionHistoryProvider);
    final returnsAsync = ref.watch(stockReturnHistoryProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!canVoid)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
            child: Container(
              key: const Key('kasir_readonly_banner'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: NataColors.warningBg,
                border: Border.all(color: NataColors.warning),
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
                      'Mode Kasir (Read-Only): Hanya melihat detail nota & cetak ulang struk. Void hanya untuk Master.',
                      softWrap: true,
                      style: NataTextStyles.caption.copyWith(
                        color: NataColors.warning,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

        // Filter Chips: Hari Ini, 7 Hari, Bulan, Void, Retur
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: [
              for (final filter in TransactionHistoryFilter.values) ...[
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: NataFilterChip(
                    key: Key('trx_filter_${filter.name}'),
                    label: filter.label,
                    selected: activeFilter == filter,
                    onSelected: (_) {
                      ref
                          .read(transactionHistoryFilterProvider.notifier)
                          .select(filter);
                    },
                  ),
                ),
              ],
            ],
          ),
        ),

        // Daftar Transaksi
        Expanded(
          child: historyAsync.when(
            loading: () => const TransactionListSkeleton(),
            error: (err, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Gagal memuat riwayat transaksi: $err',
                  textAlign: TextAlign.center,
                  style: NataTextStyles.body.copyWith(color: NataColors.danger),
                ),
              ),
            ),
            data: (items) {
              // Gabungkan Retur Barang ke dalam riwayat (urut waktu terbaru).
              final returns = returnsAsync.value ?? const <StockReturnEntry>[];
              final entries = <_HistoryEntry>[
                for (final t in items)
                  _HistoryEntry(date: t.transaction.trxDate, transaction: t),
                for (final r in returns)
                  _HistoryEntry(date: r.log.createdAt, stockReturn: r),
              ]..sort((a, b) => b.date.compareTo(a.date));

              if (entries.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          LucideIcons.receiptText,
                          size: 40,
                          color: NataColors.textMuted,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          switch (activeFilter) {
                            TransactionHistoryFilter.voided =>
                              'Belum ada transaksi VOID',
                            TransactionHistoryFilter.retur =>
                              'Belum ada retur barang',
                            _ =>
                              'Belum ada transaksi pada periode "${activeFilter.label}"',
                          },
                          textAlign: TextAlign.center,
                          style: NataTextStyles.title,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          activeFilter == TransactionHistoryFilter.retur
                              ? 'Retur dari Tab Barang otomatis muncul di sini.'
                              : 'Transaksi & retur barang otomatis muncul di sini secara real-time.',
                          textAlign: TextAlign.center,
                          style: NataTextStyles.caption,
                        ),
                      ],
                    ),
                  ),
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                itemCount: entries.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final entry = entries[index];
                  final retur = entry.stockReturn;
                  if (retur != null) {
                    return _StockReturnCard(entry: retur);
                  }
                  final summary = entry.transaction!;
                  return _TransactionCard(
                    summary: summary,
                    onTap: () => showTransactionDetailSheet(
                      context: context,
                      trxId: summary.transaction.trxId,
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Satu baris pada daftar riwayat: transaksi penjualan ATAU retur barang.
class _HistoryEntry {
  const _HistoryEntry({required this.date, this.transaction, this.stockReturn});

  final String date;
  final TransactionSummary? transaction;
  final StockReturnEntry? stockReturn;
}

/// Kartu Retur Barang pada Riwayat Transaksi (catatan stok keluar, bukan nota).
class _StockReturnCard extends StatelessWidget {
  const _StockReturnCard({required this.entry});

  final StockReturnEntry entry;

  @override
  Widget build(BuildContext context) {
    final log = entry.log;
    return Card(
      key: Key('retur_card_${log.logId}'),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  LucideIcons.rotateCcw,
                  size: 16,
                  color: NataColors.warning,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    entry.productName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NataTextStyles.title,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: NataColors.warningBg,
                    borderRadius: BorderRadius.circular(NataRadius.pill),
                  ),
                  child: Text(
                    'RETUR',
                    style: NataTextStyles.caption.copyWith(
                      color: NataColors.warning,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${ReceiptFormatter.formatReceiptTimestamp(log.createdAt)} · Oleh: ${entry.actorName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NataTextStyles.caption,
            ),
            const SizedBox(height: 10),
            const Divider(),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    log.note.isEmpty ? 'Retur barang' : log.note,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    softWrap: true,
                    style: NataTextStyles.caption.copyWith(
                      color: NataColors.textMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '-${entry.returnedBaseQty} ${entry.baseUnit}',
                  style: NataTextStyles.price.copyWith(
                    color: NataColors.warning,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TransactionCard extends StatelessWidget {
  const _TransactionCard({required this.summary, required this.onTap});

  final TransactionSummary summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final trx = summary.transaction;
    final isVoided = trx.status == TransactionStatus.voided;

    final ({String label, Color bg, Color fg}) badge = isVoided
        ? (label: 'VOID', bg: NataColors.dangerBg, fg: NataColors.danger)
        : switch (trx.paymentMethod) {
            PaymentMethod.tunai => (
              label: 'TUNAI',
              bg: NataColors.successBg,
              fg: NataColors.success,
            ),
            PaymentMethod.kasbon => (
              label: 'KASBON',
              bg: NataColors.warningBg,
              fg: NataColors.warning,
            ),
            _ => (
              label: trx.paymentMethod,
              bg: NataColors.primarySoft,
              fg: NataColors.primaryDark,
            ),
          };

    return Card(
      key: Key('trx_card_${trx.invoiceNo}'),
      child: InkWell(
        borderRadius: BorderRadius.circular(NataRadius.card),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      trx.invoiceNo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NataTextStyles.title,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: badge.bg,
                      borderRadius: BorderRadius.circular(NataRadius.pill),
                    ),
                    child: Text(
                      badge.label,
                      style: NataTextStyles.caption.copyWith(
                        color: badge.fg,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${ReceiptFormatter.formatReceiptTimestamp(trx.trxDate)} · Kasir: ${summary.cashierName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NataTextStyles.caption,
              ),
              if (summary.kasbon != null) ...[
                const SizedBox(height: 3),
                Text(
                  'Pelanggan: ${summary.kasbon!.customerName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NataTextStyles.caption.copyWith(
                    color: NataColors.warning,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              const Divider(),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isVoided
                          ? 'Alasan: ${trx.voidReason ?? '-'}'
                          : '${summary.itemCount} item · Ketuk untuk detail',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NataTextStyles.caption.copyWith(
                        color: isVoided
                            ? NataColors.danger
                            : NataColors.textMuted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    formatRupiah(trx.totalAmount),
                    style: NataTextStyles.price.copyWith(
                      color: isVoided
                          ? NataColors.textMuted
                          : NataColors.textPrimary,
                      decoration: isVoided
                          ? TextDecoration.lineThrough
                          : TextDecoration.none,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BukuKasbonSubTab extends ConsumerWidget {
  const _BukuKasbonSubTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kasbonAsync = ref.watch(kasbonListProvider);

    return kasbonAsync.when(
      loading: () => const TransactionListSkeleton(),
      error: (err, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Gagal memuat Buku Kasbon: $err',
            textAlign: TextAlign.center,
            style: NataTextStyles.body.copyWith(color: NataColors.danger),
          ),
        ),
      ),
      data: (records) {
        final unpaidRecords = records
            .where((k) => k.record.status == KasbonStatus.belumLunas)
            .toList();
        final paidRecords = records
            .where((k) => k.record.status == KasbonStatus.lunas)
            .toList();
        final totalReceivables = unpaidRecords.fold<int>(
          0,
          (sum, k) => sum + k.remainingDebt,
        );

        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
          itemCount: 1 + (records.isEmpty ? 1 : records.length),
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Container(
                  key: const Key('kasbon_total_receivables_card'),
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: NataColors.primary,
                    borderRadius: BorderRadius.circular(NataRadius.card),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Total Piutang Belum Lunas',
                        style: NataTextStyles.caption.copyWith(
                          color: NataColors.primaryBorder,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        formatRupiah(totalReceivables),
                        key: const Key('kasbon_total_receivables_amount'),
                        style: NataTextStyles.displayTotal.copyWith(
                          color: NataColors.surface,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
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
                              '${unpaidRecords.length} Pelanggan Belum Lunas',
                              style: NataTextStyles.caption.copyWith(
                                color: NataColors.surface,
                              ),
                            ),
                          ),
                          if (paidRecords.isNotEmpty)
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
                                '${paidRecords.length} Lunas',
                                style: NataTextStyles.caption.copyWith(
                                  color: NataColors.primaryBorder,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }

            if (records.isEmpty) {
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        LucideIcons.bookOpen,
                        size: 40,
                        color: NataColors.textMuted,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Belum ada catatan kasbon',
                        style: NataTextStyles.title,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Transaksi dengan metode bayar Kasbon otomatis tercatat di Buku Kasbon ini.',
                        textAlign: TextAlign.center,
                        style: NataTextStyles.caption,
                      ),
                    ],
                  ),
                ),
              );
            }

            final item = records[index - 1];
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _KasbonCustomerCard(
                item: item,
                onOpenPayment: () =>
                    showKasbonPaymentSheet(context: context, kasbon: item),
              ),
            );
          },
        );
      },
    );
  }
}

class _KasbonCustomerCard extends StatelessWidget {
  const _KasbonCustomerCard({required this.item, required this.onOpenPayment});

  final KasbonWithDetails item;
  final VoidCallback onOpenPayment;

  @override
  Widget build(BuildContext context) {
    final rec = item.record;
    final isLunas = rec.status == KasbonStatus.lunas || item.remainingDebt == 0;
    final initial = rec.customerName.trim().isNotEmpty
        ? rec.customerName.trim().substring(0, 1).toUpperCase()
        : '?';

    return Card(
      key: Key('kasbon_card_${rec.kasbonId}'),
      child: InkWell(
        borderRadius: BorderRadius.circular(NataRadius.card),
        onTap: onOpenPayment,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: isLunas
                          ? NataColors.successBg
                          : NataColors.primarySoft,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      initial,
                      style: NataTextStyles.title.copyWith(
                        color: isLunas
                            ? NataColors.success
                            : NataColors.primaryDark,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                rec.customerName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NataTextStyles.title,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: isLunas
                                    ? NataColors.successBg
                                    : NataColors.warningBg,
                                borderRadius: BorderRadius.circular(
                                  NataRadius.pill,
                                ),
                              ),
                              child: Text(
                                isLunas ? 'Lunas' : 'Belum Lunas',
                                style: NataTextStyles.caption.copyWith(
                                  color: isLunas
                                      ? NataColors.success
                                      : NataColors.warning,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (rec.customerPhone != null &&
                            rec.customerPhone!.trim().isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              const Icon(
                                LucideIcons.phone,
                                size: 13,
                                color: NataColors.textSecondary,
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  rec.customerPhone!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NataTextStyles.caption,
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (rec.customerAddress != null &&
                            rec.customerAddress!.trim().isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(top: 2),
                                child: Icon(
                                  LucideIcons.mapPin,
                                  size: 13,
                                  color: NataColors.textSecondary,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  rec.customerAddress!,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  softWrap: true,
                                  style: NataTextStyles.caption,
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 4),
                        Text(
                          '${item.transaction.invoiceNo} · ${ReceiptFormatter.formatReceiptTimestamp(item.transaction.trxDate)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NataTextStyles.caption.copyWith(
                            color: NataColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Divider(),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isLunas ? 'Total Lunas' : 'Sisa Piutang',
                          style: NataTextStyles.caption.copyWith(
                            color: NataColors.textMuted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isLunas
                              ? formatRupiah(rec.totalDebt)
                              : formatRupiah(item.remainingDebt),
                          style: NataTextStyles.price.copyWith(
                            fontSize: 16,
                            color: isLunas
                                ? NataColors.success
                                : NataColors.warning,
                          ),
                        ),
                        Text(
                          'Dibayar ${formatRupiah(rec.paidDebt)} / ${formatRupiah(rec.totalDebt)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NataTextStyles.caption.copyWith(
                            color: NataColors.textSecondary,
                            fontFeatures: NataTextStyles.tabularFigures,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (!isLunas)
                    FilledButton(
                      key: Key('kasbon_pay_btn_${rec.kasbonId}'),
                      onPressed: onOpenPayment,
                      child: const Text('Bayar'),
                    )
                  else
                    OutlinedButton(
                      key: Key('kasbon_history_btn_${rec.kasbonId}'),
                      onPressed: onOpenPayment,
                      child: const Text('Riwayat'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
