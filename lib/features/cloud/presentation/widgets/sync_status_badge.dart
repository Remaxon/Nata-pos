import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../data/local/database_provider.dart';
import '../../providers/cloud_sync_provider.dart';

/// Indikator status sinkronisasi Cloud di header aplikasi (Biru Solid WCAG AA+):
/// - Plan Free: `Offline` (lokal perangkat)
/// - Plan Pro Synced: `Cloud` (hijau solid)
/// - Plan Pro Syncing: spinner + `Sync...`
/// - Plan Pro Pending: `Antre N` (kuning tua, ketuk untuk sinkronkan)
/// - Plan Pro Error: `Gagal N` (merah tua, ketuk untuk coba lagi)
class SyncStatusBadge extends ConsumerWidget {
  const SyncStatusBadge({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final syncState = ref.watch(cloudSyncProvider);
    final offlineOnly = ref.watch(offlineOnlyProvider);

    final ({
      String label,
      Color bg,
      Color fg,
      IconData? icon,
      bool spinning,
    }) style = switch (syncState.kind) {
      CloudSyncStatusKind.localFree => (
          label: 'Offline',
          bg: NataColors.primaryDark,
          fg: NataColors.surface,
          icon: LucideIcons.hardDrive,
          spinning: false,
        ),
      CloudSyncStatusKind.synced => (
          label: 'Cloud',
          bg: NataColors.success,
          fg: NataColors.surface,
          icon: LucideIcons.cloud,
          spinning: false,
        ),
      CloudSyncStatusKind.syncing => (
          label: 'Sync...',
          bg: NataColors.primaryDark,
          fg: NataColors.surface,
          icon: null,
          spinning: true,
        ),
      CloudSyncStatusKind.pending => (
          label: 'Antre ${syncState.pendingCount}',
          bg: NataColors.warning,
          fg: NataColors.surface,
          icon: LucideIcons.cloudUpload,
          spinning: false,
        ),
      CloudSyncStatusKind.offlineError => (
          label: 'Gagal ${syncState.failedCount}',
          bg: NataColors.danger,
          fg: NataColors.surface,
          icon: LucideIcons.cloudOff,
          spinning: false,
        ),
    };

    return Tooltip(
      message: switch (syncState.kind) {
        CloudSyncStatusKind.localFree => 'Plan Free · 100% Lokal Offline',
        CloudSyncStatusKind.synced => 'Plan Pro · Data tersinkronisasi Cloud',
        CloudSyncStatusKind.syncing => 'Menyinkronkan antrean outbox...',
        CloudSyncStatusKind.pending =>
          '${syncState.pendingCount} data menunggu sync. Ketuk untuk kirim sekarang.',
        CloudSyncStatusKind.offlineError =>
          'Sinkronisasi gagal (${syncState.lastError ?? 'offline'}). Ketuk untuk coba lagi.',
      },
      child: InkWell(
        key: const Key('header_sync_status_badge'),
        borderRadius: BorderRadius.circular(NataRadius.pill),
        onTap: syncState.kind == CloudSyncStatusKind.syncing
            ? null
            : () async {
                if (syncState.kind == CloudSyncStatusKind.localFree) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        offlineOnly
                            ? 'Mode Offline (100% Lokal). Seluruh data tersimpan aman di perangkat ini tanpa perlu internet.'
                            : 'Mode Plan Free (100% Lokal Offline). Upgrade ke Plan Pro di Tab Profil untuk Cloud Sync.',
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
                        ? '${res.processedCount} perubahan berhasil disinkronkan ke Cloud.'
                        : 'Seluruh data toko sudah sinkron dengan Cloud.');
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(msg)),
                );
              },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: style.bg,
            borderRadius: BorderRadius.circular(NataRadius.pill),
            border: Border.all(
              color: NataColors.primaryBorder.withValues(alpha: 0.45),
              width: 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (style.spinning)
                const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: NataColors.surface,
                  ),
                )
              else if (style.icon != null)
                Icon(style.icon, size: 13, color: style.fg),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  style.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NataTextStyles.caption.copyWith(
                    color: style.fg,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
