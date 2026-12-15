import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/providers/ui_preferences_provider.dart';
import '../../../core/services/app_error_logger.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/local/database_provider.dart';
import '../../auth/domain/rbac_guard.dart';
import '../../auth/providers/session_provider.dart';
import '../../cloud/presentation/widgets/sync_status_badge.dart';
import 'screens/backup_and_plan_screen.dart';
import 'screens/bluetooth_pairing_screen.dart';
import 'screens/cashiers_and_logs_screen.dart';
import 'screens/error_log_screen.dart';
import 'screens/profit_loss_report_screen.dart';
import 'screens/receipt_template_screen.dart';
import 'screens/store_account_screen.dart';

/// Tab 4 — Profil Master (Layar 20, EKSKLUSIF ROLE `MASTER`).
///
/// Dilindungi oleh [RbacGuard] di shell navigasi, provider, dan widget.
/// Menyediakan akses ke seluruh modul manajemen pemilik toko:
/// 1. Akun Toko & PIN Master (Logo & QRIS Statis lokal)
/// 2. Akun Kasir & Log Aktivitas (`stock_price_logs`)
/// 3. Template Struk Thermal (58mm/80mm + Live Preview)
/// 4. Laporan Laba/Rugi Bulanan (Akrual, Piutang Belum Tertagih, PDF & Excel 3 sheet)
/// 5. Koneksi Bluetooth Scanner & Printer + Test Print
/// 6. Backup Lokal JSON (Plan Free) & Paket Langganan
class ProfilTabScreen extends ConsumerWidget {
  const ProfilTabScreen({super.key});

  void _open(BuildContext context, Widget page) {
    Navigator.of(context)
        .push<void>(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);

    // Proteksi RBAC lapis terakhir di layar Profil
    if (!RbacGuard.canAccessProfile(session.activeRole)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Akses Ditolak')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Halaman Profil & Laporan Laba/Rugi hanya dapat diakses oleh role Master.',
              textAlign: TextAlign.center,
              style: NataTextStyles.body.copyWith(color: NataColors.danger),
            ),
          ),
        ),
      );
    }

    final store = session.store;
    final offlineOnly = ref.watch(offlineOnlyProvider);
    final textScalePref = ref.watch(uiTextScaleProvider);
    final isPro = !offlineOnly && store?.planType == PlanType.pro;
    final hasLogoFile =
        store?.logoPath != null &&
        store!.logoPath!.isNotEmpty &&
        File(store.logoPath!).existsSync();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profil Master'),
        actions: [
          const Center(child: SyncStatusBadge()),
          const SizedBox(width: 4),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: NataColors.surface),
            onPressed: () => ref.read(sessionProvider.notifier).switchShift(),
            icon: const Icon(LucideIcons.logOut, size: 18),
            label: const Text('Ganti Shift'),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Kartu Ringkasan Toko
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: NataColors.primary,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      clipBehavior: Clip.antiAlias,
                      alignment: Alignment.center,
                      child: hasLogoFile
                          ? Image.file(
                              File(store.logoPath!),
                              width: 52,
                              height: 52,
                              fit: BoxFit.cover,
                            )
                          : const Icon(
                              LucideIcons.store,
                              color: NataColors.surface,
                              size: 24,
                            ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            store?.storeName ?? 'Toko NATA',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NataTextStyles.title,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Master: ${session.activeUserName ?? '-'} · ${store?.deviceCode ?? 'D1'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NataTextStyles.caption,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      key: const Key('profile_quick_edit_store_button'),
                      onPressed: () =>
                          _open(context, const StoreAccountScreen()),
                      child: const Text('Edit'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Banner Paket Langganan & Backup (Biru Solid #1D63ED, ZERO gradient)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: NataColors.primary,
                borderRadius: BorderRadius.circular(NataRadius.card),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isPro
                              ? 'Plan Pro'
                              : (offlineOnly
                                    ? 'Mode Offline (Gratis)'
                                    : 'Plan Free'),
                          style: NataTextStyles.title.copyWith(
                            color: NataColors.surface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isPro
                              ? 'Multi-Perangkat · Cloud Sync Aktif'
                              : '1 Perangkat · Full Offline · Backup JSON',
                          softWrap: true,
                          style: NataTextStyles.caption.copyWith(
                            color: NataColors.primaryBorder,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: NataColors.surface,
                      foregroundColor: NataColors.primaryDark,
                    ),
                    onPressed: () =>
                        _open(context, const BackupAndPlanScreen()),
                    child: Text(isPro ? 'Kelola' : 'Backup'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Daftar Menu Profil Master (Layar 20)
            Card(
              child: Column(
                children: [
                  _MasterMenuRow(
                    itemKey: const Key('menu_store_account'),
                    icon: LucideIcons.store,
                    title: 'Akun Toko & PIN Master',
                    subtitle:
                        'Profil toko, logo, QRIS Statis lokal, & ubah PIN',
                    onTap: () => _open(context, const StoreAccountScreen()),
                  ),
                  const Divider(indent: 68),
                  _MasterMenuRow(
                    itemKey: const Key('menu_cashiers_logs'),
                    icon: LucideIcons.users,
                    title: 'Akun Kasir & Log Aktivitas',
                    subtitle:
                        'Tambah/edit/nonaktifkan kasir & audit stok/harga',
                    onTap: () => _open(context, const CashiersAndLogsScreen()),
                  ),
                  const Divider(indent: 68),
                  _MasterMenuRow(
                    itemKey: const Key('menu_receipt_template'),
                    icon: LucideIcons.receiptText,
                    title: 'Template Struk / Nota',
                    subtitle:
                        'Kertas ${store?.paperSize ?? 58}mm, header/footer, & live preview',
                    onTap: () => _open(context, const ReceiptTemplateScreen()),
                  ),
                  const Divider(indent: 68),
                  _MasterMenuRow(
                    itemKey: const Key('menu_profit_loss'),
                    icon: LucideIcons.chartColumn,
                    title: 'Laporan Laba/Rugi Bulanan',
                    subtitle:
                        'Basis akrual, piutang kasbon, PDF & Excel 3 sheet',
                    onTap: () => _open(context, const ProfitLossReportScreen()),
                  ),
                  const Divider(indent: 68),
                  _MasterMenuRow(
                    itemKey: const Key('menu_bluetooth_pairing'),
                    icon: LucideIcons.bluetooth,
                    title: 'Koneksi Scanner & Printer',
                    subtitle: 'Pairing Bluetooth thermal & Test Print',
                    onTap: () => _open(context, const BluetoothPairingScreen()),
                  ),
                  const Divider(indent: 68),
                  _MasterMenuRow(
                    itemKey: const Key('menu_backup_plan'),
                    icon: LucideIcons.hardDriveDownload,
                    title: offlineOnly
                        ? 'Backup Lokal JSON'
                        : 'Backup Lokal JSON & Paket',
                    subtitle: offlineOnly
                        ? 'Ekspor/Impor cadangan lokal (.json) & reset toko'
                        : 'Ekspor/Impor backup JSON (PIN Master) & Free/Pro',
                    trailingBadge: offlineOnly
                        ? 'OFFLINE'
                        : (isPro ? 'PRO' : 'FREE'),
                    onTap: () => _open(context, const BackupAndPlanScreen()),
                  ),
                  const Divider(indent: 68),
                  ValueListenableBuilder<List<AppErrorLogEntry>>(
                    valueListenable: AppErrorLogger.instance.entriesListenable,
                    builder: (context, errorEntries, _) {
                      final count = errorEntries.length;
                      return _MasterMenuRow(
                        itemKey: const Key('menu_error_logs'),
                        icon: LucideIcons.bug,
                        title: 'Log Error & Diagnostik',
                        subtitle: count > 0
                            ? '$count error tercatat · Salin atau kirim .txt untuk pelacakan bug'
                            : 'Rekam otomatis error UI, layout, & sistem secara offline',
                        trailingBadge: count > 0 ? '$count' : null,
                        badgeIsDanger: count > 0,
                        onTap: () => _open(context, const ErrorLogScreen()),
                      );
                    },
                  ),
                  const Divider(indent: 68),
                  _MasterMenuRow(
                    itemKey: const Key('menu_switch_shift'),
                    icon: LucideIcons.logOut,
                    title: 'Ganti Shift / Keluar',
                    subtitle: 'Tutup sesi aktif dan kembali ke layar PIN',
                    isDanger: true,
                    onTap: () =>
                        ref.read(sessionProvider.notifier).switchShift(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Pengaturan Ukuran Teks Lokal Perangkat (Normal / Besar)
            Card(
              key: const Key('profile_text_scale_card'),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: NataColors.primarySoft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          alignment: Alignment.center,
                          child: const Icon(
                            LucideIcons.type,
                            color: NataColors.primary,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Ukuran Teks Aplikasi',
                                style: NataTextStyles.body.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Berlaku lokal di perangkat ini · Pratinjau struk tetap presisi',
                                style: NataTextStyles.caption,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<UiTextScalePreference>(
                      key: const Key('profile_text_scale_segmented'),
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment<UiTextScalePreference>(
                          value: UiTextScalePreference.normal,
                          label: Text(UiTextScalePreference.normal.label),
                        ),
                        ButtonSegment<UiTextScalePreference>(
                          value: UiTextScalePreference.large,
                          label: Text(UiTextScalePreference.large.label),
                        ),
                      ],
                      selected: {textScalePref},
                      onSelectionChanged: (selection) {
                        ref
                            .read(uiTextScaleProvider.notifier)
                            .setPreference(selection.first);
                      },
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: NataColors.background,
                        borderRadius: BorderRadius.circular(NataRadius.input),
                        border: Border.all(color: NataColors.border),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Contoh: Minyak Goreng 2L',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NataTextStyles.title,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text('Rp 34.000', style: NataTextStyles.price),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'ID Perangkat: ${session.deviceId ?? '-'} · NATA POS',
              textAlign: TextAlign.center,
              style: NataTextStyles.caption.copyWith(
                color: NataColors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MasterMenuRow extends StatelessWidget {
  const _MasterMenuRow({
    required this.itemKey,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailingBadge,
    this.badgeIsDanger = false,
    this.isDanger = false,
  });

  final Key itemKey;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? trailingBadge;
  final bool badgeIsDanger;
  final bool isDanger;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      key: itemKey,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: isDanger ? NataColors.dangerBg : NataColors.primarySoft,
          borderRadius: BorderRadius.circular(10),
        ),
        alignment: Alignment.center,
        child: Icon(
          icon,
          color: isDanger ? NataColors.danger : NataColors.primary,
          size: 20,
        ),
      ),
      title: Text(
        title,
        style: NataTextStyles.body.copyWith(
          fontWeight: FontWeight.w700,
          color: isDanger ? NataColors.danger : NataColors.textPrimary,
        ),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: NataTextStyles.caption,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (trailingBadge != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: badgeIsDanger
                    ? NataColors.dangerBg
                    : NataColors.primarySoft,
                borderRadius: BorderRadius.circular(NataRadius.pill),
              ),
              child: Text(
                trailingBadge!,
                style: NataTextStyles.caption.copyWith(
                  color: badgeIsDanger
                      ? NataColors.danger
                      : NataColors.primaryDark,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
          const Icon(
            LucideIcons.chevronRight,
            size: 18,
            color: NataColors.textMuted,
          ),
        ],
      ),
      onTap: onTap,
    );
  }
}
