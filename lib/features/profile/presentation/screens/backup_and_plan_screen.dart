import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/nata_bottom_sheet.dart';
import '../../../../data/local/database_provider.dart';
import '../../../auth/domain/rbac_guard.dart';
import '../../../auth/providers/session_provider.dart';
import '../../../catalog/providers/product_search_provider.dart';
import '../../../cloud/providers/cloud_sync_provider.dart';
import '../../../cloud/services/initial_push_service.dart';
import '../../../pos/services/receipt_formatter.dart';
import '../../../transactions/providers/transactions_provider.dart';
import '../../providers/profile_providers.dart';
import '../../services/local_backup_service.dart';

/// Layar 24 — Backup Lokal JSON (Plan Free), Upgrade Plan Pro + Initial Push
/// (batch 100 baris + progress bar), dan Panel Outbox Sync Queue (Plan Pro).
class BackupAndPlanScreen extends ConsumerStatefulWidget {
  const BackupAndPlanScreen({super.key});

  @override
  ConsumerState<BackupAndPlanScreen> createState() =>
      _BackupAndPlanScreenState();
}

class _BackupAndPlanScreenState extends ConsumerState<BackupAndPlanScreen> {
  bool _exporting = false;
  bool _importing = false;
  String? _statusMsg;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) {
        ref.read(cloudSyncProvider.notifier).refreshStatus();
      }
    });
  }

  Future<void> _handleExportBackup() async {
    if (_exporting) return;
    final session = ref.read(sessionProvider);
    final store = session.store;
    if (store == null || !RbacGuard.canAccessProfile(session.activeRole)) {
      return;
    }

    setState(() {
      _exporting = true;
      _statusMsg = null;
    });

    try {
      final service = ref.read(localBackupServiceProvider);
      final jsonContent = await service.exportBackupJson(
        storeId: store.storeId,
        actorRole: session.activeRole,
      );
      final savedPath = await service.saveAndShareBackupJson(
        storeName: store.storeName,
        jsonContent: jsonContent,
      );
      if (!mounted) return;
      setState(() {
        _exporting = false;
        _statusMsg =
            'Backup JSON berhasil diekspor (${savedPath.split(Platform.pathSeparator).last}).';
        _statusIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _exporting = false;
        _statusMsg = 'Gagal ekspor backup JSON: $e';
        _statusIsError = true;
      });
    }
  }

  Future<void> _handlePickAndRestoreBackup() async {
    if (_importing) return;
    final session = ref.read(sessionProvider);
    if (!RbacGuard.canAccessProfile(session.activeRole) ||
        session.activeUserId == null) {
      return;
    }

    setState(() {
      _importing = true;
      _statusMsg = null;
    });

    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (picked.isEmpty) {
        if (mounted) setState(() => _importing = false);
        return;
      }

      final file = picked.single;
      final filePath = file.path;
      if (filePath == null || filePath.trim().isEmpty) {
        throw const BackupException('Tidak dapat membaca lokasi file JSON.');
      }
      final rawJson = await File(filePath).readAsString();

      final service = ref.read(localBackupServiceProvider);
      final summary = service.validateBackupJson(rawJson);

      if (!mounted) return;
      setState(() => _importing = false);
      await _showRestoreConfirmationSheet(
        rawJson: rawJson,
        summary: summary,
      );
    } on BackupException catch (e) {
      if (!mounted) return;
      setState(() {
        _importing = false;
        _statusMsg = e.message;
        _statusIsError = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _importing = false;
        _statusMsg = 'Gagal membaca file backup: $e';
        _statusIsError = true;
      });
    }
  }

  Future<void> _showRestoreConfirmationSheet({
    required String rawJson,
    required BackupValidationSummary summary,
  }) async {
    final restored = await showNataModalBottomSheet<BackupRestoreResult>(
      context: context,
      builder: (_) => _RestoreConfirmationSheetBody(
        rawJson: rawJson,
        summary: summary,
      ),
    );

    if (restored != null && mounted) {
      ref.read(sessionProvider.notifier).setAuthenticatedSession(
            store: restored.store,
            user: restored.masterUser,
          );
      ref.invalidate(storeUsersProvider);
      ref.invalidate(storeCatalogProvider);
      ref.invalidate(productSearchResultsProvider);
      ref.invalidate(transactionHistoryProvider);
      ref.invalidate(kasbonListProvider);
      ref.invalidate(activityLogsProvider);
      ref.invalidate(monthlyProfitLossProvider);
      await ref.read(cloudSyncProvider.notifier).refreshStatus();

      if (!mounted) return;
      setState(() {
        _statusMsg =
            'Data toko "${restored.store.storeName}" berhasil dipulihkan (${restored.summary.productCount} barang, ${restored.summary.transactionCount} transaksi).';
        _statusIsError = false;
      });
    }
  }

  /// Modal Upgrade Plan Free -> Plan Pro (Supabase Auth + Initial Push Batch 100).
  Future<void> _openUpgradeToProSheet() async {
    final session = ref.read(sessionProvider);
    final store = session.store;
    if (store == null || !RbacGuard.canAccessProfile(session.activeRole)) {
      return;
    }

    final upgraded = await showNataModalBottomSheet<bool>(
      context: context,
      isDismissible: false,
      builder: (_) => _UpgradeToProSheetBody(
        storeId: store.storeId,
        storeName: store.storeName,
        initialEmail: store.cloudAccountEmail ?? '',
      ),
    );

    if (upgraded == true && mounted) {
      setState(() {
        _statusMsg =
            'Selamat! Toko berhasil di-upgrade ke Plan Pro dan seluruh data lokal telah diunggah ke Supabase Cloud.';
        _statusIsError = false;
      });
    }
  }

  Future<void> _handleManualSync() async {
    final res = await ref
        .read(cloudSyncProvider.notifier)
        .syncNow(ignoreBackoff: true);
    if (!mounted) return;
    setState(() {
      if (res.failedCount > 0) {
        _statusMsg =
            'Sinkronisasi gagal (${res.failedCount} item). Backoff berikutnya: '
            '${res.nextRetryDelay?.inSeconds ?? 5} detik. (${res.lastError ?? ''})';
        _statusIsError = true;
      } else {
        _statusMsg = res.processedCount > 0
            ? '${res.processedCount} entri outbox berhasil dikirim ke Supabase Cloud.'
            : 'Semua data toko sudah sinkron dengan Supabase Cloud.';
        _statusIsError = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (!RbacGuard.canAccessProfile(session.activeRole)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Akses Ditolak')),
        body: const Center(child: Text('Halaman ini khusus Role Master.')),
      );
    }

    final store = session.store;
    final isPro = store?.planType == PlanType.pro;
    final dbVersion = ref.read(appDatabaseProvider).schemaVersion;
    final syncState = ref.watch(cloudSyncProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Backup Lokal & Paket'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Panel Status Outbox Sync Cloud (khusus Plan Pro)
            if (isPro) ...[
              Card(
                key: const Key('cloud_sync_status_card'),
                child: Padding(
                  padding: const EdgeInsets.all(16),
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
                              LucideIcons.cloud,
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
                                  'Sinkronisasi Supabase Cloud',
                                  style: NataTextStyles.title,
                                ),
                                Text(
                                  store?.cloudAccountEmail ?? 'Akun Cloud Pro',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NataTextStyles.caption,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Antrean Outbox FIFO: ${syncState.pendingCount} tertunda · '
                        '${syncState.failedCount} gagal (backoff 5s -> 15s -> 60s -> 5m)',
                        softWrap: true,
                        style: NataTextStyles.caption,
                      ),
                      if (syncState.lastSyncedAt != null &&
                          syncState.lastSyncedAt!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Terakhir sinkron: ${ReceiptFormatter.formatReceiptTimestamp(syncState.lastSyncedAt!)}',
                          style: NataTextStyles.caption.copyWith(
                            color: NataColors.success,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        key: const Key('manual_sync_now_button'),
                        onPressed:
                            syncState.kind == CloudSyncStatusKind.syncing
                                ? null
                                : _handleManualSync,
                        icon: syncState.kind == CloudSyncStatusKind.syncing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: NataColors.surface,
                                ),
                              )
                            : const Icon(LucideIcons.refreshCw, size: 18),
                        label: Text(
                          syncState.kind == CloudSyncStatusKind.syncing
                              ? 'Menyinkronkan...'
                              : 'Sinkronkan Sekarang',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
            ],

            // Backup Lokal JSON (Wajib untuk Plan Free)
            Card(
              key: const Key('local_backup_card'),
              child: Padding(
                padding: const EdgeInsets.all(16),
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
                            LucideIcons.hardDriveDownload,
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
                                'Backup Lokal JSON',
                                style: NataTextStyles.title,
                              ),
                              Text(
                                'Skema DB v$dbVersion · Aman saat ganti HP offline',
                                style: NataTextStyles.caption,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Cadangkan seluruh katalog barang, multi-satuan, riwayat transaksi, kasbon, dan log aktivitas ke file .json. Proses impor selalu memvalidasi schema_version dan meminta PIN Master.',
                      softWrap: true,
                      style: NataTextStyles.caption,
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      key: const Key('export_backup_json_button'),
                      onPressed: _exporting ? null : _handleExportBackup,
                      icon: _exporting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: NataColors.surface,
                              ),
                            )
                          : const Icon(LucideIcons.download, size: 18),
                      label: Text(
                        _exporting ? 'Mengekspor...' : 'Ekspor Backup JSON',
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      key: const Key('import_backup_json_button'),
                      onPressed:
                          _importing ? null : _handlePickAndRestoreBackup,
                      icon: const Icon(LucideIcons.upload, size: 18),
                      label: const Text('Impor & Pulihkan Backup JSON'),
                    ),
                  ],
                ),
              ),
            ),

            if (_statusMsg != null) ...[
              const SizedBox(height: 12),
              Container(
                key: const Key('backup_status_banner'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _statusIsError
                      ? NataColors.dangerBg
                      : NataColors.successBg,
                  borderRadius: BorderRadius.circular(NataRadius.button),
                  border: Border.all(
                    color:
                        _statusIsError ? NataColors.danger : NataColors.success,
                  ),
                ),
                child: Text(
                  _statusMsg!,
                  softWrap: true,
                  style: NataTextStyles.caption.copyWith(
                    color:
                        _statusIsError ? NataColors.danger : NataColors.success,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],

            const SizedBox(height: 18),
            Text('Paket Langganan Toko', style: NataTextStyles.title),
            const SizedBox(height: 10),

            // Plan Free Card
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(NataRadius.card),
                side: BorderSide(
                  color: !isPro ? NataColors.primary : NataColors.border,
                  width: !isPro ? 1.6 : 1,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child:
                              Text('Plan Free', style: NataTextStyles.headline),
                        ),
                        if (!isPro)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: NataColors.successBg,
                              borderRadius:
                                  BorderRadius.circular(NataRadius.pill),
                            ),
                            child: Text(
                              'Aktif',
                              style: NataTextStyles.caption.copyWith(
                                color: NataColors.success,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const _PlanFeatureLine(text: '1 Perangkat Offline Penuh'),
                    const _PlanFeatureLine(text: 'Tanpa Daftar Akun Cloud'),
                    const _PlanFeatureLine(
                      text: 'Kasir, Multi-Satuan, Stok, & Buku Kasbon',
                    ),
                    const _PlanFeatureLine(
                      text: 'Cetak Struk Bluetooth & Laporan PDF/Excel',
                    ),
                    const _PlanFeatureLine(
                      text: 'Ekspor & Impor Backup Lokal JSON',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Plan Pro Card
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(NataRadius.card),
                side: BorderSide(
                  color: isPro ? NataColors.primary : NataColors.primaryBorder,
                  width: 1.5,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child:
                              Text('Plan Pro', style: NataTextStyles.headline),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: NataColors.primary,
                            borderRadius: BorderRadius.circular(NataRadius.pill),
                          ),
                          child: Text(
                            isPro ? 'Aktif' : 'Rekomendasi',
                            style: NataTextStyles.caption.copyWith(
                              color: NataColors.surface,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const _PlanFeatureLine(
                      text: 'Multi-Perangkat Bersamaan (Outbox Sync FIFO)',
                      highlight: true,
                    ),
                    const _PlanFeatureLine(
                      text: 'Stok Anti-Konflik (RPC apply_stock_delta)',
                      highlight: true,
                    ),
                    const _PlanFeatureLine(
                      text: 'Auto Backup & Sinkronisasi Cloud Supabase',
                      highlight: true,
                    ),
                    const _PlanFeatureLine(
                      text: 'Initial Push Migrasi Data Lokal (Batch 100 Baris)',
                      highlight: true,
                    ),
                    if (!isPro) ...[
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        key: const Key('upgrade_to_pro_button'),
                        onPressed: _openUpgradeToProSheet,
                        icon: const Icon(LucideIcons.cloudUpload, size: 18),
                        label: const Text('Upgrade ke Plan Pro'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RestoreConfirmationSheetBody extends ConsumerStatefulWidget {
  const _RestoreConfirmationSheetBody({
    required this.rawJson,
    required this.summary,
  });

  final String rawJson;
  final BackupValidationSummary summary;

  @override
  ConsumerState<_RestoreConfirmationSheetBody> createState() =>
      _RestoreConfirmationSheetBodyState();
}

class _RestoreConfirmationSheetBodyState
    extends ConsumerState<_RestoreConfirmationSheetBody> {
  final _pinController = TextEditingController();
  bool _restoring = false;
  String? _sheetError;

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final summary = widget.summary;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Konfirmasi Impor Backup', style: NataTextStyles.headline),
        const SizedBox(height: 6),
        Text(
          'Validasi schema_version v${summary.schemaVersion} LULUS. Memulihkan backup akan mengganti data lokal saat ini.',
          softWrap: true,
          style: NataTextStyles.caption,
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: NataColors.primarySoft,
            borderRadius: BorderRadius.circular(NataRadius.button),
            border: Border.all(color: NataColors.primaryBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                summary.storeName,
                style: NataTextStyles.title.copyWith(
                  color: NataColors.primaryDark,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Skema DB: v${summary.schemaVersion} · Diekspor: '
                '${summary.exportedAt.isNotEmpty ? ReceiptFormatter.formatReceiptTimestamp(summary.exportedAt) : '-'}',
                style: NataTextStyles.caption.copyWith(
                  color: NataColors.primaryDark,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${summary.productCount} barang · ${summary.transactionCount} transaksi · ${summary.kasbonCount} kasbon',
                style: NataTextStyles.caption.copyWith(
                  color: NataColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('backup_confirm_pin_field'),
          controller: _pinController,
          obscureText: true,
          keyboardType: TextInputType.number,
          maxLength: NataConstants.pinLength,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(
            labelText: 'Konfirmasi PIN Master (4 Digit) *',
            counterText: '',
          ),
        ),
        if (_sheetError != null) ...[
          const SizedBox(height: 8),
          Text(
            _sheetError!,
            softWrap: true,
            style: NataTextStyles.caption.copyWith(
              color: NataColors.danger,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
        const SizedBox(height: 14),
        FilledButton.icon(
          key: const Key('backup_confirm_restore_button'),
          style: FilledButton.styleFrom(
            backgroundColor: NataColors.danger,
            foregroundColor: NataColors.surface,
          ),
          onPressed: _restoring
              ? null
              : () async {
                  final session = ref.read(sessionProvider);
                  setState(() {
                    _restoring = true;
                    _sheetError = null;
                  });
                  try {
                    final result = await ref
                        .read(localBackupServiceProvider)
                        .restoreBackupJson(
                          rawJson: widget.rawJson,
                          actorUserId: session.activeUserId!,
                          actorRole: session.activeRole,
                          masterPin: _pinController.text.trim(),
                        );
                    if (context.mounted) Navigator.of(context).pop(result);
                  } on BackupException catch (e) {
                    if (mounted) {
                      setState(() {
                        _restoring = false;
                        _sheetError = e.message;
                      });
                    }
                  } catch (e) {
                    if (mounted) {
                      setState(() {
                        _restoring = false;
                        _sheetError = 'Gagal memulihkan data: $e';
                      });
                    }
                  }
                },
          icon: _restoring
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: NataColors.surface,
                  ),
                )
              : const Icon(LucideIcons.upload, size: 18),
          label: Text(
            _restoring ? 'Memulihkan...' : 'Pulihkan Data Sekarang',
          ),
        ),
      ],
    );
  }
}

class _UpgradeToProSheetBody extends ConsumerStatefulWidget {
  const _UpgradeToProSheetBody({
    required this.storeId,
    required this.storeName,
    required this.initialEmail,
  });

  final String storeId;
  final String storeName;
  final String initialEmail;

  @override
  ConsumerState<_UpgradeToProSheetBody> createState() =>
      _UpgradeToProSheetBodyState();
}

class _UpgradeToProSheetBodyState
    extends ConsumerState<_UpgradeToProSheetBody> {
  late final TextEditingController _emailController;
  final _passwordController = TextEditingController();
  bool _isNewAccount = true;
  bool _busy = false;
  String? _sheetError;
  String? _sheetInfo;
  InitialPushProgress? _pushProgress;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.initialEmail);
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submitUpgrade() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    if (!email.contains('@')) {
      setState(() => _sheetError = 'Masukkan email yang valid.');
      return;
    }
    if (password.length < 6) {
      setState(() => _sheetError = 'Kata sandi minimal 6 karakter.');
      return;
    }

    setState(() {
      _busy = true;
      _sheetError = null;
      _sheetInfo = null;
    });

    try {
      final session = ref.read(sessionProvider);
      final auth = ref.read(cloudAuthServiceProvider);
      final authRes = _isNewAccount
          ? await auth.signUpWithEmail(
              email: email,
              password: password,
              storeName: widget.storeName,
            )
          : await auth.signInWithEmail(
              email: email,
              password: password,
            );

      if (!authRes.isSuccess) {
        if (mounted) {
          setState(() {
            _busy = false;
            _sheetError = authRes.message;
          });
        }
        return;
      }

      final upgradedStore = await ref
          .read(initialPushServiceProvider)
          .upgradeAndPushStoreToCloud(
            storeId: widget.storeId,
            actorRole: session.activeRole,
            cloudEmail: authRes.email ?? email,
            ownerAuthId: authRes.userId,
            onProgress: (p) {
              if (mounted) {
                setState(() => _pushProgress = p);
              }
            },
          );

      ref.read(sessionProvider.notifier).updateActiveStore(upgradedStore);
      await ref.read(cloudSyncProvider.notifier).refreshStatus();
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _sheetError = e.toString();
        });
      }
    }
  }

  Future<void> _handleGoogleSignIn() async {
    setState(() {
      _busy = true;
      _sheetError = null;
      _sheetInfo = null;
    });
    final res = await ref.read(cloudAuthServiceProvider).signInWithGoogle();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (res.isSuccess) {
        _sheetInfo = res.message;
      } else {
        _sheetError = res.message;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Upgrade ke Plan Pro (Cloud)',
                style: NataTextStyles.headline,
              ),
            ),
            IconButton(
              tooltip: 'Tutup',
              onPressed: _busy ? null : () => Navigator.of(context).pop(false),
              icon: const Icon(LucideIcons.x, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Hubungkan akun Supabase Cloud lalu sistem otomatis mengunggah seluruh data lokal dalam batch 100 baris.',
          softWrap: true,
          style: NataTextStyles.caption,
        ),
        const SizedBox(height: 12),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment<bool>(
              value: true,
              label: Text('Daftar Akun Baru'),
            ),
            ButtonSegment<bool>(
              value: false,
              label: Text('Masuk Akun Lama'),
            ),
          ],
          selected: {_isNewAccount},
          onSelectionChanged: _busy
              ? null
              : (sel) => setState(() {
                    _isNewAccount = sel.first;
                    _sheetError = null;
                  }),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('upgrade_pro_email_field'),
          controller: _emailController,
          enabled: !_busy,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'Email Akun Supabase Cloud *',
            hintText: 'pemilik@tokoayuk.com',
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('upgrade_pro_password_field'),
          controller: _passwordController,
          enabled: !_busy,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'Kata Sandi Cloud (min. 6 karakter) *',
          ),
        ),
        if (_pushProgress != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: NataColors.primarySoft,
              borderRadius: BorderRadius.circular(NataRadius.button),
              border: Border.all(color: NataColors.primaryBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _pushProgress!.stageLabel,
                        style: NataTextStyles.caption.copyWith(
                          color: NataColors.primaryDark,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      '${(_pushProgress!.fraction * 100).round()}%',
                      style: NataTextStyles.caption.copyWith(
                        color: NataColors.primaryDark,
                        fontWeight: FontWeight.w700,
                        fontFeatures: NataTextStyles.tabularFigures,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  key: const Key('initial_push_progress_bar'),
                  value: _pushProgress!.fraction,
                  minHeight: 8,
                  backgroundColor: NataColors.surface,
                  color: NataColors.primary,
                ),
                const SizedBox(height: 6),
                Text(
                  'Batch ${_pushProgress!.currentBatch}/${_pushProgress!.totalBatches} · '
                  '${_pushProgress!.pushedRows}/${_pushProgress!.totalRows} baris (maks. 100/batch)',
                  style: NataTextStyles.caption.copyWith(
                    color: NataColors.textSecondary,
                    fontFeatures: NataTextStyles.tabularFigures,
                  ),
                ),
              ],
            ),
          ),
        ],
        if (_sheetError != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: NataColors.dangerBg,
              borderRadius: BorderRadius.circular(NataRadius.input),
            ),
            child: Text(
              _sheetError!,
              softWrap: true,
              style: NataTextStyles.caption.copyWith(
                color: NataColors.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
        if (_sheetInfo != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: NataColors.successBg,
              borderRadius: BorderRadius.circular(NataRadius.input),
            ),
            child: Text(
              _sheetInfo!,
              softWrap: true,
              style: NataTextStyles.caption.copyWith(
                color: NataColors.success,
              ),
            ),
          ),
        ],
        const SizedBox(height: 14),
        FilledButton.icon(
          key: const Key('upgrade_pro_submit_button'),
          onPressed: _busy ? null : _submitUpgrade,
          icon: const Icon(LucideIcons.cloudUpload, size: 18),
          label: Text(
            _busy ? 'Mengunggah ke Cloud...' : 'Aktifkan Pro & Migrasi Data',
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          key: const Key('plan_google_signin_button'),
          onPressed: _busy ? null : _handleGoogleSignIn,
          icon: const Icon(LucideIcons.globe, size: 18),
          label: const Text('Masuk dengan Google'),
        ),
      ],
    );
  }
}

class _PlanFeatureLine extends StatelessWidget {
  const _PlanFeatureLine({
    required this.text,
    this.highlight = false,
  });

  final String text;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Icon(
            LucideIcons.check,
            size: 16,
            color: highlight ? NataColors.primary : NataColors.success,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              softWrap: true,
              style: NataTextStyles.body,
            ),
          ),
        ],
      ),
    );
  }
}
