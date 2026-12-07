import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/local/database_provider.dart';
import '../providers/session_provider.dart';

/// Layar 02 — Pilih Paket Awal (Plan Free 1 Perangkat Offline vs Plan Pro Cloud).
class PackageSelectionScreen extends ConsumerStatefulWidget {
  const PackageSelectionScreen({super.key});

  @override
  ConsumerState<PackageSelectionScreen> createState() =>
      _PackageSelectionScreenState();
}

class _PackageSelectionScreenState
    extends ConsumerState<PackageSelectionScreen> {
  bool _loadingDemo = false;

  Future<void> _handleLoadDemo() async {
    if (_loadingDemo) return;
    setState(() => _loadingDemo = true);
    try {
      await ref.read(sessionProvider.notifier).loadDemoTokoAyuk();
    } finally {
      if (mounted) setState(() => _loadingDemo = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final deviceId = ref.watch(sessionProvider.select((s) => s.deviceId));
    final offlineOnly = ref.watch(offlineOnlyProvider);
    final showDemoMode = ref.watch(enableDemoModeProvider);

    return Scaffold(
      backgroundColor: NataColors.background,
      body: Column(
        children: [
          // Header Biru Solid #1D63ED (ZERO gradient, teks putih kontras AA)
          Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              color: NataColors.primary,
              borderRadius: BorderRadius.vertical(
                bottom: Radius.circular(24),
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: NataColors.primaryDark,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            'N',
                            style: NataTextStyles.headline.copyWith(
                              fontSize: 22,
                              color: NataColors.surface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Pilih Paket Awal',
                                style: NataTextStyles.headline.copyWith(
                                  fontSize: 20,
                                  color: NataColors.surface,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Sesuaikan dengan kebutuhan toko Anda',
                                style: NataTextStyles.caption.copyWith(
                                  color: NataColors.primarySoft,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: NataColors.surface,
                        borderRadius: BorderRadius.circular(NataRadius.pill),
                      ),
                      child: Text(
                        offlineOnly
                            ? '100% Offline di HP Anda · Cadangkan kapan saja lewat Backup JSON'
                            : 'Data lokal aman & bisa upgrade ke Pro kapan saja',
                        textAlign: TextAlign.center,
                        style: NataTextStyles.caption.copyWith(
                          color: NataColors.primaryDark,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Kartu 1: Plan Free (Full Offline)
                      _PackageCard(
                        title: 'Plan Free (Full Offline)',
                        subtitle: 'Gratis selamanya · Tanpa daftar akun',
                        icon: LucideIcons.smartphone,
                        iconBg: NataColors.primarySoft,
                        iconColor: NataColors.primary,
                        isHighlighted: true,
                        bullets: const [
                          '1 Perangkat lokal (SQLite tanpa internet)',
                          'Master & Kasir login bergantian dengan PIN',
                          'Kasir, Stok, Daftar Kulakan, & Buku Kasbon',
                        ],
                        ctaLabel: 'Mulai Mode Free (Offline)',
                        ctaBackground: NataColors.primary,
                        onPressed: () =>
                            ref.read(sessionProvider.notifier).goToLocalSetup(),
                      ),
                      const SizedBox(height: 16),
                      // Kartu 2: Plan Pro (Cloud) — dikunci pada rilis v1.0 Offline-First
                      _PackageCard(
                        cardKey: const Key('package_card_pro'),
                        title: 'Plan Pro (Cloud)',
                        subtitle: offlineOnly
                            ? 'Sinkronisasi Multi-HP & Cloud · Segera hadir di versi berikutnya'
                            : 'Wajib daftar akun toko · Auto backup Cloud',
                        badgeLabel: offlineOnly ? 'SEGERA HADIR' : 'MULTI-HP',
                        icon: offlineOnly ? LucideIcons.lock : LucideIcons.cloud,
                        iconBg: offlineOnly
                            ? NataColors.background
                            : NataColors.primaryDark,
                        iconColor: offlineOnly
                            ? NataColors.textMuted
                            : NataColors.surface,
                        isHighlighted: false,
                        isMuted: offlineOnly,
                        bullets: const [
                          'Master & banyak Kasir login bersamaan',
                          'Sinkronisasi & Auto Backup Cloud otomatis',
                          'Pantau log kasir & laporan dari jarak jauh',
                        ],
                        ctaKey: const Key('package_pro_cta_button'),
                        ctaLabel: offlineOnly
                            ? 'Segera Hadir'
                            : 'Daftar / Masuk Akun Plan Pro',
                        ctaBackground: NataColors.primaryDark,
                        footerNote: offlineOnly
                            ? 'Rilis v1.0 berfokus penuh pada mode Offline 100% gratis'
                            : 'Mendukung Google, Email, & Nomor Telepon',
                        onPressed: offlineOnly
                            ? null
                            : () => ref
                                .read(sessionProvider.notifier)
                                .goToCloudSetup(),
                      ),
                      if (showDemoMode) ...[
                        const SizedBox(height: 16),
                        // Tombol Demo Cepat (hanya tampil di mode Debug / ENABLE_DEMO_MODE)
                        OutlinedButton.icon(
                          key: const Key('load_demo_toko_ayuk_button'),
                          onPressed: _loadingDemo ? null : _handleLoadDemo,
                          icon: _loadingDemo
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: NataColors.primary,
                                  ),
                                )
                              : const Icon(LucideIcons.store, size: 18),
                          label: Text(
                            _loadingDemo
                                ? 'Memuat data Toko Ayuk...'
                                : 'Coba Cepat dengan Data Demo (Toko Ayuk)',
                          ),
                        ),
                      ],
                      if (deviceId != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          'ID Perangkat: $deviceId',
                          textAlign: TextAlign.center,
                          style: NataTextStyles.caption.copyWith(
                            color: NataColors.textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PackageCard extends StatelessWidget {
  const _PackageCard({
    this.cardKey,
    this.ctaKey,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.isHighlighted,
    this.isMuted = false,
    required this.bullets,
    required this.ctaLabel,
    required this.ctaBackground,
    required this.onPressed,
    this.badgeLabel,
    this.footerNote,
  });

  final Key? cardKey;
  final Key? ctaKey;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final bool isHighlighted;
  final bool isMuted;
  final List<String> bullets;
  final String ctaLabel;
  final Color ctaBackground;
  final VoidCallback? onPressed;
  final String? badgeLabel;
  final String? footerNote;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: cardKey,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isMuted ? NataColors.background : NataColors.surface,
        borderRadius: BorderRadius.circular(NataRadius.card),
        border: Border.all(
          color: isHighlighted ? NataColors.primary : NataColors.border,
          width: isHighlighted ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: Icon(icon, color: iconColor, size: 22),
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
                            title,
                            style: NataTextStyles.title.copyWith(
                              color: isMuted
                                  ? NataColors.textSecondary
                                  : NataColors.textPrimary,
                            ),
                          ),
                        ),
                        if (badgeLabel != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: isMuted
                                  ? NataColors.surface
                                  : NataColors.primarySoft,
                              border: Border.all(
                                color: isMuted
                                    ? NataColors.border
                                    : NataColors.primaryBorder,
                              ),
                              borderRadius:
                                  BorderRadius.circular(NataRadius.pill),
                            ),
                            child: Text(
                              badgeLabel!,
                              style: NataTextStyles.caption.copyWith(
                                color: isMuted
                                    ? NataColors.textSecondary
                                    : NataColors.primaryDark,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: NataTextStyles.caption.copyWith(
                        color: NataColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Divider(),
          ),
          for (final item in bullets) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      LucideIcons.circleCheck,
                      size: 16,
                      color: isMuted ? NataColors.textMuted : NataColors.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      item,
                      style: NataTextStyles.body.copyWith(
                        color: isMuted
                            ? NataColors.textSecondary
                            : NataColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          FilledButton(
            key: ctaKey,
            style: FilledButton.styleFrom(
              backgroundColor: ctaBackground,
              foregroundColor: NataColors.surface,
            ),
            onPressed: onPressed,
            child: Text(ctaLabel),
          ),
          if (footerNote != null) ...[
            const SizedBox(height: 10),
            Text(
              footerNote!,
              textAlign: TextAlign.center,
              style: NataTextStyles.caption.copyWith(
                color: NataColors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
