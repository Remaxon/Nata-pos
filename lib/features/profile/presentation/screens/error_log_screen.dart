import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/services/app_error_logger.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/nata_filter_chip.dart';
import '../../../auth/domain/rbac_guard.dart';
import '../../../auth/providers/session_provider.dart';
import '../../../pos/services/receipt_formatter.dart';

/// Halaman Log Error & Diagnostik Aplikasi (Eksklusif Role Master, 100% Offline).
///
/// Menampilkan seluruh error runtime (`FlutterError`, `PlatformDispatcher`, dan
/// error aksi bisnis) lengkap dengan jejak aksi terakhir (*breadcrumbs*) dan
/// stack trace, serta tombol **Salin Log**, **Bagikan `.txt`**, dan **Bersihkan**.
class ErrorLogScreen extends ConsumerStatefulWidget {
  const ErrorLogScreen({super.key, this.logger});

  final AppErrorLogger? logger;

  @override
  ConsumerState<ErrorLogScreen> createState() => _ErrorLogScreenState();
}

class _ErrorLogScreenState extends ConsumerState<ErrorLogScreen> {
  AppErrorSource? _selectedSource;
  bool _sharing = false;

  AppErrorLogger get _logger => widget.logger ?? AppErrorLogger.instance;

  Future<void> _copyAll(List<AppErrorLogEntry> entries) async {
    final session = ref.read(sessionProvider);
    final text = _logger.formatReportText(
      storeName: session.store?.storeName,
      deviceId: session.deviceId,
      subset: entries,
    );
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${entries.length} log error disalin ke clipboard.'),
      ),
    );
  }

  Future<void> _shareAll(List<AppErrorLogEntry> entries) async {
    if (_sharing) return;
    final session = ref.read(sessionProvider);
    setState(() => _sharing = true);
    try {
      await _logger.exportAndShareLogFile(
        storeName: session.store?.storeName,
        deviceId: session.deviceId,
        subset: entries,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: NataColors.danger,
            content: Text('Gagal membagikan file log: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Future<void> _confirmClear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Semua Log Error?'),
        content: const Text(
          'Seluruh catatan log error diagnostik lokal di perangkat ini akan dikosongkan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            key: const Key('confirm_clear_error_logs_button'),
            style: FilledButton.styleFrom(
              backgroundColor: NataColors.danger,
              foregroundColor: NataColors.surface,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Hapus Log'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _logger.clearLogs();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Log error lokal berhasil dibersihkan.')),
    );
  }

  Future<void> _copySingle(AppErrorLogEntry entry) async {
    await Clipboard.setData(
      ClipboardData(text: AppErrorLogger.formatSingleEntry(entry)),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Detail error disalin ke clipboard.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (!RbacGuard.canAccessProfile(session.activeRole)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Akses Ditolak')),
        body: const Center(
          child: Text(
            'Halaman Log Error hanya dapat diakses oleh role Master.',
          ),
        ),
      );
    }

    return ValueListenableBuilder<List<AppErrorLogEntry>>(
      valueListenable: _logger.entriesListenable,
      builder: (context, allEntries, _) {
        final filtered = _selectedSource == null
            ? allEntries
            : allEntries.where((e) => e.source == _selectedSource).toList();

        return Scaffold(
          appBar: AppBar(
            title: const Text('Log Error & Diagnostik'),
            actions: [
              if (allEntries.isNotEmpty)
                IconButton(
                  key: const Key('clear_error_logs_button'),
                  tooltip: 'Hapus Semua Log',
                  onPressed: _confirmClear,
                  icon: const Icon(LucideIcons.trash2, size: 20),
                ),
            ],
          ),
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Ringkasan & Tombol Aksi Salin / Kirim
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: allEntries.isEmpty
                                      ? NataColors.successBg
                                      : NataColors.dangerBg,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                alignment: Alignment.center,
                                child: Icon(
                                  allEntries.isEmpty
                                      ? LucideIcons.shieldCheck
                                      : LucideIcons.bug,
                                  size: 20,
                                  color: allEntries.isEmpty
                                      ? NataColors.success
                                      : NataColors.danger,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      allEntries.isEmpty
                                          ? 'Tidak Ada Error Tercatat'
                                          : '${allEntries.length} Error Tercatat',
                                      key: const Key('error_log_count_title'),
                                      style: NataTextStyles.title,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Perekam otomatis offline aktif (UI, Layout, & Async).',
                                      softWrap: true,
                                      style: NataTextStyles.caption,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (allEntries.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    key: const Key(
                                      'copy_all_error_logs_button',
                                    ),
                                    onPressed: filtered.isEmpty
                                        ? null
                                        : () => _copyAll(filtered),
                                    icon: const Icon(
                                      LucideIcons.copy,
                                      size: 16,
                                    ),
                                    label: const Text('Salin Log'),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: FilledButton.icon(
                                    key: const Key('share_error_logs_button'),
                                    onPressed: (_sharing || filtered.isEmpty)
                                        ? null
                                        : () => _shareAll(filtered),
                                    icon: _sharing
                                        ? const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: NataColors.surface,
                                            ),
                                          )
                                        : const Icon(
                                            LucideIcons.share2,
                                            size: 16,
                                          ),
                                    label: Text(
                                      _sharing ? 'Menyiapkan...' : 'Kirim .txt',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),

                // Filter Sumber Error (WCAG AA NataFilterChip)
                SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      NataFilterChip(
                        key: const Key('error_filter_ALL'),
                        label: 'Semua (${allEntries.length})',
                        selected: _selectedSource == null,
                        onSelected: (_) =>
                            setState(() => _selectedSource = null),
                      ),
                      const SizedBox(width: 8),
                      for (final src in AppErrorSource.values) ...[
                        NataFilterChip(
                          key: Key('error_filter_${src.code}'),
                          label: src.label,
                          selected: _selectedSource == src,
                          onSelected: (_) =>
                              setState(() => _selectedSource = src),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),

                // Daftar Entri Error
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  LucideIcons.checkCheck,
                                  size: 40,
                                  color: NataColors.success,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  allEntries.isEmpty
                                      ? 'Aplikasi berjalan bersih tanpa error'
                                      : 'Tidak ada error pada kategori ini',
                                  textAlign: TextAlign.center,
                                  style: NataTextStyles.title,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Jika terjadi crash, overflow, atau error sistem saat dipakai, detail stack trace & jejak layar akan otomatis tersimpan di sini.',
                                  textAlign: TextAlign.center,
                                  softWrap: true,
                                  style: NataTextStyles.caption,
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final entry = filtered[index];
                            return _ErrorLogCard(
                              entry: entry,
                              onCopy: () => _copySingle(entry),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ErrorLogCard extends StatefulWidget {
  const _ErrorLogCard({required this.entry, required this.onCopy});

  final AppErrorLogEntry entry;
  final VoidCallback onCopy;

  @override
  State<_ErrorLogCard> createState() => _ErrorLogCardState();
}

class _ErrorLogCardState extends State<_ErrorLogCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final (badgeBg, badgeFg) = switch (entry.source) {
      AppErrorSource.flutterUi => (NataColors.dangerBg, NataColors.danger),
      AppErrorSource.platformAsync => (
        NataColors.warningBg,
        NataColors.warning,
      ),
      AppErrorSource.appAction => (
        NataColors.primarySoft,
        NataColors.primaryDark,
      ),
    };

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(NataRadius.card),
        onTap: () => setState(() => _expanded = !_expanded),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(NataRadius.pill),
                    ),
                    child: Text(
                      entry.source.label,
                      style: NataTextStyles.caption.copyWith(
                        color: badgeFg,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      ReceiptFormatter.formatReceiptTimestamp(
                        entry.timestampIso,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NataTextStyles.caption.copyWith(
                        color: NataColors.textMuted,
                      ),
                    ),
                  ),
                  Icon(
                    _expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                    size: 18,
                    color: NataColors.textMuted,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                entry.message,
                maxLines: _expanded ? null : 3,
                overflow: _expanded ? null : TextOverflow.ellipsis,
                style: NataTextStyles.body.copyWith(
                  fontWeight: FontWeight.w700,
                  color: NataColors.textPrimary,
                ),
              ),
              if (entry.context.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  'Konteks: ${entry.context}',
                  maxLines: _expanded ? null : 1,
                  overflow: _expanded ? null : TextOverflow.ellipsis,
                  style: NataTextStyles.caption,
                ),
              ],
              if (_expanded) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Divider(),
                ),
                if (entry.deviceSummary.isNotEmpty) ...[
                  Text(
                    'Perangkat: ${entry.deviceSummary}',
                    style: NataTextStyles.caption,
                  ),
                  const SizedBox(height: 8),
                ],
                if (entry.breadcrumbs.isNotEmpty) ...[
                  Text(
                    'Jejak Aksi Sebelum Error:',
                    style: NataTextStyles.caption.copyWith(
                      fontWeight: FontWeight.w700,
                      color: NataColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: NataColors.background,
                      borderRadius: BorderRadius.circular(NataRadius.input),
                      border: Border.all(color: NataColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final crumb in entry.breadcrumbs)
                          Text(
                            '• $crumb',
                            style: NataTextStyles.caption.copyWith(
                              color: NataColors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (entry.stackTrace.isNotEmpty) ...[
                  Text(
                    'Stack Trace:',
                    style: NataTextStyles.caption.copyWith(
                      fontWeight: FontWeight.w700,
                      color: NataColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: NataColors.background,
                      borderRadius: BorderRadius.circular(NataRadius.input),
                      border: Border.all(color: NataColors.border),
                    ),
                    child: SelectableText(
                      entry.stackTrace,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        color: NataColors.textPrimary,
                        height: 1.35,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton.icon(
                    key: Key('copy_single_error_${entry.id}'),
                    onPressed: widget.onCopy,
                    icon: const Icon(LucideIcons.copy, size: 16),
                    label: const Text('Salin Error Ini'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
