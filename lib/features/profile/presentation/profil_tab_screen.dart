import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/ui_preferences_provider.dart';
import '../../../core/services/app_error_logger.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/local/database_provider.dart';
import '../../auth/domain/rbac_guard.dart';
import '../../auth/providers/session_provider.dart';
import '../../cloud/providers/cloud_sync_provider.dart';
import 'screens/backup_and_plan_screen.dart';
import 'screens/bluetooth_pairing_screen.dart';
import 'screens/cashiers_and_logs_screen.dart';
import 'screens/error_log_screen.dart';
import 'screens/profit_loss_report_screen.dart';
import 'screens/receipt_template_screen.dart';
import 'screens/store_account_screen.dart';

/// Palet lokal khusus layar Profil agar selaras dengan tampilan tenang netral
/// (tanpa mengubah token tema global layar lain).
abstract final class _ProfilPalette {
  static const Color pageBg = Color(0xFFFAFAFA);
  static const Color cardBg = Color(0xFFFFFFFF);
  static const Color controlBg = Color(0xFFF4F4F5);
  static const Color hairline = Color(0x14171717);
  static const Color rowDivider = Color(0x12171717);
  static const Color textPrimary = Color(0xFF171717);
  static const Color textSecondary = Color(0xFF525252);
  static const Color textMuted = Color(0xFF666666);
  static const Color chevron = Color(0xFF737373);
  static const Color danger = Color(0xFFB91C1C);
  static const Color success = Color(0xFF15803D);
  static const Color warning = Color(0xFFB45309);
  static const Color subtleShadow = Color(0x0F171717);

  static const SystemUiOverlayStyle statusBarDarkIcons = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
  );
}

/// Tab 4: Profil (eksklusif role `MASTER`).
///
/// Dilindungi oleh [RbacGuard] di shell navigasi, provider, dan widget.
/// Menyediakan akses ke seluruh modul pemilik toko:
/// 1. Akun toko dan PIN
/// 2. Akun kasir dan catatan stok
/// 3. Template struk
/// 4. Laporan laba dan rugi
/// 5. Printer dan scanner
/// 6. Cadangan data dan paket
/// 7. Catatan error
/// 8. Pengaturan ukuran teks (Normal / Besar)
/// 9. Ganti shift / keluar
class ProfilTabScreen extends ConsumerWidget {
  const ProfilTabScreen({super.key});

  void _open(BuildContext context, Widget page) {
    Navigator.of(
      context,
    ).push<void>(MaterialPageRoute<void>(builder: (_) => page));
  }

  TextStyle _uiStyle({
    required double fontSize,
    required FontWeight fontWeight,
    required Color color,
    double? height,
    List<FontFeature>? fontFeatures,
  }) {
    return TextStyle(
      fontFamily: 'PlusJakartaSans',
      fontFamilyFallback: const ['Inter', 'Roboto'],
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
      fontFeatures: fontFeatures,
    );
  }

  Future<void> _handleStatusTap(
    BuildContext context,
    WidgetRef ref,
    CloudSyncState syncState,
    bool offlineOnly,
  ) async {
    if (syncState.kind == CloudSyncStatusKind.syncing) return;

    if (offlineOnly || syncState.kind == CloudSyncStatusKind.localFree) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Data toko tersimpan lokal di perangkat ini tanpa perlu internet.',
          ),
        ),
      );
      return;
    }

    final res = await ref
        .read(cloudSyncProvider.notifier)
        .syncNow(ignoreBackoff: true);
    if (!context.mounted) return;
    final msg = res.failedCount > 0
        ? 'Sinkronisasi tertunda: ${res.lastError ?? 'periksa internet.'}'
        : (res.processedCount > 0
              ? '${res.processedCount} perubahan berhasil disinkronkan.'
              : 'Seluruh data toko sudah sinkron.');
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);

    // Proteksi RBAC lapis terakhir di layar Profil
    if (!RbacGuard.canAccessProfile(session.activeRole)) {
      return Scaffold(
        backgroundColor: _ProfilPalette.pageBg,
        appBar: AppBar(title: const Text('Akses Ditolak')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Halaman Profil dan laporan laba rugi hanya dapat diakses oleh pemilik toko.',
              textAlign: TextAlign.center,
              style: _uiStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: _ProfilPalette.danger,
                height: 1.45,
              ),
            ),
          ),
        ),
      );
    }

    final store = session.store;
    final offlineOnly = ref.watch(offlineOnlyProvider);
    final textScalePref = ref.watch(uiTextScaleProvider);
    final syncState = ref.watch(cloudSyncProvider);
    final hasLogoFile =
        store?.logoPath != null &&
        store!.logoPath!.isNotEmpty &&
        File(store.logoPath!).existsSync();

    final ({String label, Color color}) statusMeta = offlineOnly
        ? (label: 'Mode lokal', color: _ProfilPalette.textMuted)
        : switch (syncState.kind) {
            CloudSyncStatusKind.localFree => (
              label: 'Mode lokal',
              color: _ProfilPalette.textMuted,
            ),
            CloudSyncStatusKind.synced => (
              label: 'Cloud aktif',
              color: _ProfilPalette.success,
            ),
            CloudSyncStatusKind.syncing => (
              label: 'Sinkron...',
              color: _ProfilPalette.textMuted,
            ),
            CloudSyncStatusKind.pending => (
              label: 'Antre ${syncState.pendingCount}',
              color: _ProfilPalette.warning,
            ),
            CloudSyncStatusKind.offlineError => (
              label: 'Gagal ${syncState.failedCount}',
              color: _ProfilPalette.danger,
            ),
          };

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: _ProfilPalette.statusBarDarkIcons,
      child: Scaffold(
        backgroundColor: _ProfilPalette.pageBg,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              // Header putih tenang dengan garis pemisah tipis
              Container(
                width: double.infinity,
                decoration: const BoxDecoration(
                  color: _ProfilPalette.cardBg,
                  border: Border(
                    bottom: BorderSide(
                      color: _ProfilPalette.hairline,
                      width: 1,
                    ),
                  ),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 54),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Profil',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _uiStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              color: _ProfilPalette.textPrimary,
                              height: 1.25,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Tooltip(
                          message: offlineOnly
                              ? 'Mode lokal di perangkat ini'
                              : 'Status sinkronisasi data',
                          child: InkWell(
                            key: const Key('header_sync_status_badge'),
                            borderRadius: BorderRadius.circular(8),
                            onTap: syncState.kind == CloudSyncStatusKind.syncing
                                ? null
                                : () => _handleStatusTap(
                                    context,
                                    ref,
                                    syncState,
                                    offlineOnly,
                                  ),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                minHeight: 40,
                                minWidth: 44,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 8,
                                ),
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  widthFactor: 1,
                                  child: Text(
                                    statusMeta.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: NataTextStyles.receiptMono.copyWith(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w400,
                                      color: statusMeta.color,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Konten utama yang dapat di-scroll dengan batas lebar nyaman
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 640),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Kartu identitas toko
                            _ProfilSurface(
                              padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
                              child: Row(
                                children: [
                                  _FlatStoreMark(
                                    logoPath: hasLogoFile
                                        ? store.logoPath
                                        : null,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          store?.storeName ?? 'Toko NATA',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: _uiStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w600,
                                            color: _ProfilPalette.textPrimary,
                                            height: 1.25,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Pemilik: ${session.activeUserName ?? '-'} · Perangkat ${store?.deviceCode ?? 'D1'}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: _uiStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w400,
                                            color: _ProfilPalette.textMuted,
                                            height: 1.35,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  TextButton(
                                    key: const Key(
                                      'profile_quick_edit_store_button',
                                    ),
                                    style: TextButton.styleFrom(
                                      foregroundColor: NataColors.primary,
                                      minimumSize: const Size(48, 44),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                      ),
                                      textStyle: _uiStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w500,
                                        color: NataColors.primary,
                                      ),
                                    ),
                                    onPressed: () => _open(
                                      context,
                                      const StoreAccountScreen(),
                                    ),
                                    child: const Text('Edit'),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),

                            // Grup menu utama dalam satu kartu bersih
                            _ProfilSurface(
                              clipContent: true,
                              child: Column(
                                children: [
                                  _ProfilMenuRow(
                                    itemKey: const Key('menu_store_account'),
                                    icon: LucideIcons.store,
                                    title: 'Akun toko dan PIN',
                                    subtitle:
                                        'Profil toko, logo, QRIS statis, ubah PIN',
                                    onTap: () => _open(
                                      context,
                                      const StoreAccountScreen(),
                                    ),
                                  ),
                                  const _HairlineDivider(),
                                  _ProfilMenuRow(
                                    itemKey: const Key('menu_cashiers_logs'),
                                    icon: LucideIcons.users,
                                    title: 'Akun kasir dan catatan stok',
                                    subtitle:
                                        'Kelola kasir dan riwayat perubahan harga',
                                    onTap: () => _open(
                                      context,
                                      const CashiersAndLogsScreen(),
                                    ),
                                  ),
                                  const _HairlineDivider(),
                                  _ProfilMenuRow(
                                    itemKey: const Key('menu_receipt_template'),
                                    icon: LucideIcons.receiptText,
                                    title: 'Template struk',
                                    subtitle:
                                        'Kertas ${store?.paperSize ?? 58} mm, judul, dan catatan bawah',
                                    onTap: () => _open(
                                      context,
                                      const ReceiptTemplateScreen(),
                                    ),
                                  ),
                                  const _HairlineDivider(),
                                  _ProfilMenuRow(
                                    itemKey: const Key('menu_profit_loss'),
                                    icon: LucideIcons.chartColumn,
                                    title: 'Laporan laba dan rugi',
                                    subtitle:
                                        'Omzet, modal, laba bersih, ekspor',
                                    onTap: () => _open(
                                      context,
                                      const ProfitLossReportScreen(),
                                    ),
                                  ),
                                  const _HairlineDivider(),
                                  _ProfilMenuRow(
                                    itemKey: const Key(
                                      'menu_bluetooth_pairing',
                                    ),
                                    icon: LucideIcons.bluetooth,
                                    title: 'Printer dan scanner',
                                    subtitle:
                                        'Sambungkan printer thermal Bluetooth',
                                    onTap: () => _open(
                                      context,
                                      const BluetoothPairingScreen(),
                                    ),
                                  ),
                                  const _HairlineDivider(),
                                  _ProfilMenuRow(
                                    itemKey: const Key('menu_backup_plan'),
                                    icon: LucideIcons.hardDrive,
                                    title: 'Cadangan data dan paket',
                                    subtitle:
                                        'Simpan cadangan file dan pulihkan data',
                                    onTap: () => _open(
                                      context,
                                      const BackupAndPlanScreen(),
                                    ),
                                  ),
                                  const _HairlineDivider(),
                                  ValueListenableBuilder<
                                    List<AppErrorLogEntry>
                                  >(
                                    valueListenable:
                                        AppErrorLogger.instance.entriesListenable,
                                    builder: (context, errorEntries, _) {
                                      final count = errorEntries.length;
                                      return _ProfilMenuRow(
                                        itemKey: const Key('menu_error_logs'),
                                        icon: LucideIcons.bug,
                                        title: 'Catatan error',
                                        subtitle: count > 0
                                            ? '$count catatan tersimpan lokal'
                                            : 'Diagnostik aplikasi lokal',
                                        trailingText: count > 0
                                            ? '$count'
                                            : null,
                                        trailingColor: count > 0
                                            ? _ProfilPalette.danger
                                            : null,
                                        onTap: () => _open(
                                          context,
                                          const ErrorLogScreen(),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),

                            // Kartu pengaturan ukuran teks lokal
                            _ProfilSurface(
                              key: const Key('profile_text_scale_card'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Ukuran teks',
                                          style: _uiStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w500,
                                            color: _ProfilPalette.textPrimary,
                                            height: 1.3,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Sesuaikan kenyamanan layar',
                                          style: _uiStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w400,
                                            color: _ProfilPalette.textMuted,
                                            height: 1.35,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  _TextScaleSegmentedControl(
                                    key: const Key(
                                      'profile_text_scale_segmented',
                                    ),
                                    selected: textScalePref,
                                    onChanged: (pref) {
                                      ref
                                          .read(uiTextScaleProvider.notifier)
                                          .setPreference(pref);
                                    },
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),

                            // Kartu keluar / ganti shift terpisah
                            _ProfilSurface(
                              clipContent: true,
                              child: _ProfilMenuRow(
                                itemKey: const Key('menu_switch_shift'),
                                icon: LucideIcons.logOut,
                                title: 'Ganti shift / keluar',
                                subtitle: 'Kembali ke layar masuk PIN',
                                isDanger: true,
                                onTap: () => ref
                                    .read(sessionProvider.notifier)
                                    .switchShift(),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Kontainer permukaan putih datar dengan garis hairline 1px dan sudut 14dp.
class _ProfilSurface extends StatelessWidget {
  const _ProfilSurface({
    super.key,
    required this.child,
    this.padding,
    this.clipContent = false,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final bool clipContent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      clipBehavior: clipContent ? Clip.antiAlias : Clip.none,
      decoration: BoxDecoration(
        color: _ProfilPalette.cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _ProfilPalette.hairline, width: 1),
      ),
      child: child,
    );
  }
}

/// Garis pemisah tipis di dalam grup menu.
class _HairlineDivider extends StatelessWidget {
  const _HairlineDivider();

  @override
  Widget build(BuildContext context) {
    return const Divider(
      height: 1,
      thickness: 1,
      color: _ProfilPalette.rowDivider,
    );
  }
}

/// Logo toko datar minimalis: menampilkan file logo asli toko jika ada,
/// atau monogram huruf `N` putih di atas biru solid `#1D63ED`.
class _FlatStoreMark extends StatelessWidget {
  const _FlatStoreMark({this.logoPath});

  final String? logoPath;

  @override
  Widget build(BuildContext context) {
    final path = logoPath;
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: NataColors.primary,
        borderRadius: BorderRadius.circular(10),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: path != null
          ? Image.file(
              File(path),
              width: 42,
              height: 42,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const _FlatLetterN(),
            )
          : const _FlatLetterN(),
    );
  }
}

class _FlatLetterN extends StatelessWidget {
  const _FlatLetterN();

  @override
  Widget build(BuildContext context) {
    return const Text(
      'N',
      style: TextStyle(
        fontFamily: 'PlusJakartaSans',
        fontFamilyFallback: ['Inter', 'Roboto'],
        fontSize: 22,
        fontWeight: FontWeight.w600,
        color: _ProfilPalette.cardBg,
        height: 1,
      ),
    );
  }
}

/// Baris menu Profil bergaya tenang (tanpa kotak ikon berwarna).
class _ProfilMenuRow extends StatelessWidget {
  const _ProfilMenuRow({
    required this.itemKey,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailingText,
    this.trailingColor,
    this.isDanger = false,
  });

  final Key itemKey;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? trailingText;
  final Color? trailingColor;
  final bool isDanger;

  @override
  Widget build(BuildContext context) {
    final iconColor = isDanger
        ? _ProfilPalette.danger
        : _ProfilPalette.textSecondary;
    final titleColor = isDanger
        ? _ProfilPalette.danger
        : _ProfilPalette.textPrimary;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: itemKey,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: Center(
                    child: Icon(icon, size: 18, color: iconColor),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'PlusJakartaSans',
                          fontFamilyFallback: const ['Inter', 'Roboto'],
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: titleColor,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'PlusJakartaSans',
                          fontFamilyFallback: ['Inter', 'Roboto'],
                          fontSize: 12,
                          fontWeight: FontWeight.w400,
                          color: _ProfilPalette.textMuted,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                if (trailingText != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    trailingText!,
                    style: NataTextStyles.receiptMono.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: trailingColor ?? _ProfilPalette.textMuted,
                    ),
                  ),
                ],
                const SizedBox(width: 8),
                const Icon(
                  LucideIcons.chevronRight,
                  size: 16,
                  color: _ProfilPalette.chevron,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Kontrol segmen ringkas untuk pilihan ukuran teks `Normal` / `Besar`.
class _TextScaleSegmentedControl extends StatelessWidget {
  const _TextScaleSegmentedControl({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final UiTextScalePreference selected;
  final ValueChanged<UiTextScalePreference> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: _ProfilPalette.controlBg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final pref in UiTextScalePreference.values)
            _SegmentItem(
              label: pref.label,
              isSelected: selected == pref,
              onTap: () => onChanged(pref),
            ),
        ],
      ),
    );
  }
}

class _SegmentItem extends StatelessWidget {
  const _SegmentItem({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: isSelected,
      label: 'Ukuran teks $label',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: isSelected ? _ProfilPalette.cardBg : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: isSelected
              ? const [
                  BoxShadow(
                    color: _ProfilPalette.subtleShadow,
                    blurRadius: 2,
                    offset: Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minWidth: 64, minHeight: 36),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              alignment: Alignment.center,
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontFamily: 'PlusJakartaSans',
                  fontFamilyFallback: const ['Inter', 'Roboto'],
                  fontSize: 12.5,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  color: isSelected
                      ? _ProfilPalette.textPrimary
                      : _ProfilPalette.textSecondary,
                  height: 1.2,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
