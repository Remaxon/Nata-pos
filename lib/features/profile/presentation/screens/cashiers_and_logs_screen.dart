import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/nata_bottom_sheet.dart';
import '../../../../core/widgets/nata_filter_chip.dart';
import '../../../../data/local/app_database.dart';
import '../../../../data/local/database_provider.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../auth/domain/rbac_guard.dart';
import '../../../auth/providers/session_provider.dart';
import '../../../pos/services/receipt_formatter.dart';
import '../../data/profile_repository.dart';
import '../../providers/profile_providers.dart';

/// Layar 21 — Kelola Akun Kasir (Tambah/Edit/Nonaktifkan tanpa hapus riwayat)
/// & Log Aktivitas (`stock_price_logs`), Eksklusif Role Master.
class CashiersAndLogsScreen extends ConsumerWidget {
  const CashiersAndLogsScreen({super.key});

  Future<void> _openCashierFormSheet({
    required BuildContext context,
    required WidgetRef ref,
    User? existingCashier,
  }) async {
    final session = ref.read(sessionProvider);
    if (!session.canAccessProfile || session.storeId == null) return;

    final isEdit = existingCashier != null;
    final nameController =
        TextEditingController(text: existingCashier?.fullName ?? '');
    final pinController = TextEditingController();
    var isActive = existingCashier?.isActive ?? true;
    String? errorMsg;
    var saving = false;

    await showNataModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isEdit ? 'Edit Akun Kasir' : 'Tambah Akun Kasir',
                style: NataTextStyles.headline,
              ),
              const SizedBox(height: 6),
              Text(
                isEdit
                    ? 'Menonaktifkan kasir memblokir login baru tanpa menghapus riwayat transaksi & log aktivitasnya.'
                    : 'Kasir hanya mendapat akses 3 Tab (Kasir, Barang, Transaksi Read-Only).',
                softWrap: true,
                style: NataTextStyles.caption,
              ),
              const SizedBox(height: 14),
              if (errorMsg != null) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: NataColors.dangerBg,
                    borderRadius: BorderRadius.circular(NataRadius.input),
                  ),
                  child: Text(
                    errorMsg!,
                    softWrap: true,
                    style: NataTextStyles.caption.copyWith(
                      color: NataColors.danger,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              TextField(
                key: const Key('cashier_form_name_field'),
                controller: nameController,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nama Kasir *',
                  hintText: 'Contoh: Siti Rahayu',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('cashier_form_pin_field'),
                controller: pinController,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: NataConstants.pinLength,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: isEdit
                      ? 'Reset PIN Baru (Opsional, 4 Digit)'
                      : 'PIN Kasir (4 Digit) *',
                  hintText: isEdit ? 'Kosongkan jika PIN tetap' : 'Contoh: 0000',
                  counterText: '',
                ),
              ),
              if (isEdit) ...[
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Status Akun Aktif',
                    style: NataTextStyles.body.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    isActive
                        ? 'Kasir dapat login menggunakan PIN.'
                        : 'Kasir nonaktif (riwayat transaksi tetap tersimpan).',
                    style: NataTextStyles.caption,
                  ),
                  value: isActive,
                  activeThumbColor: NataColors.primary,
                  onChanged: (v) => setSheetState(() => isActive = v),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('cashier_form_save_button'),
                onPressed: saving
                    ? null
                    : () async {
                        final name = nameController.text.trim();
                        final pin = pinController.text.trim();
                        if (name.length < 2) {
                          setSheetState(
                            () => errorMsg = 'Nama kasir minimal 2 karakter.',
                          );
                          return;
                        }
                        if (!isEdit && !AuthRepository.isValidPinFormat(pin)) {
                          setSheetState(
                            () => errorMsg =
                                'PIN Kasir wajib tepat 4 digit angka.',
                          );
                          return;
                        }
                        if (isEdit &&
                            pin.isNotEmpty &&
                            !AuthRepository.isValidPinFormat(pin)) {
                          setSheetState(
                            () => errorMsg =
                                'PIN baru wajib tepat 4 digit angka.',
                          );
                          return;
                        }

                        setSheetState(() {
                          saving = true;
                          errorMsg = null;
                        });

                        try {
                          if (isEdit) {
                            await ref
                                .read(profileRepositoryProvider)
                                .updateCashierAccount(
                                  actorRole: session.activeRole,
                                  cashierUserId: existingCashier.userId,
                                  fullName: name,
                                  newPin: pin.isEmpty ? null : pin,
                                  isActive: isActive,
                                );
                          } else {
                            await ref
                                .read(authRepositoryProvider)
                                .createCashierAccount(
                                  actorRole: session.activeRole,
                                  storeId: session.storeId!,
                                  fullName: name,
                                  pin: pin,
                                );
                          }
                          ref.invalidate(storeUsersProvider);
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        } catch (e) {
                          setSheetState(() {
                            saving = false;
                            errorMsg = e.toString();
                          });
                        }
                      },
                child: Text(
                  saving
                      ? 'Menyimpan...'
                      : (isEdit ? 'Simpan Perubahan' : 'Simpan Akun Kasir'),
                ),
              ),
            ],
          );
        },
      ),
    );

    nameController.dispose();
    pinController.dispose();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    if (!RbacGuard.canAccessProfile(session.activeRole)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Akses Ditolak')),
        body: const Center(child: Text('Halaman ini khusus Role Master.')),
      );
    }

    final usersAsync = ref.watch(storeUsersProvider);
    final activeFilter = ref.watch(activityLogFilterProvider);
    final logsAsync = ref.watch(activityLogsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Akun Kasir & Log'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              key: const Key('add_cashier_button'),
              style: FilledButton.styleFrom(
                backgroundColor: NataColors.surface,
                foregroundColor: NataColors.primaryDark,
                minimumSize: const Size(48, 38),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              onPressed: () =>
                  _openCashierFormSheet(context: context, ref: ref),
              icon: const Icon(LucideIcons.plus, size: 16),
              label: const Text('Kasir'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Akun Kasir', style: NataTextStyles.title),
            const SizedBox(height: 10),
            usersAsync.when(
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(color: NataColors.primary),
                ),
              ),
              error: (err, _) => Text('Gagal memuat kasir: $err'),
              data: (allUsers) {
                final cashiers =
                    allUsers.where((u) => u.role == UserRole.kasir).toList();
                if (cashiers.isEmpty) {
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Belum ada akun Kasir. Tekan "+ Kasir" di pojok kanan atas untuk menambahkan kasir.',
                        style: NataTextStyles.caption,
                      ),
                    ),
                  );
                }

                return Column(
                  children: [
                    for (final cashier in cashiers) ...[
                      Card(
                        key: Key('cashier_card_${cashier.userId}'),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: cashier.isActive
                                      ? NataColors.primarySoft
                                      : NataColors.background,
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  cashier.fullName.isNotEmpty
                                      ? cashier.fullName
                                          .substring(0, 1)
                                          .toUpperCase()
                                      : 'K',
                                  style: NataTextStyles.title.copyWith(
                                    color: cashier.isActive
                                        ? NataColors.primaryDark
                                        : NataColors.textMuted,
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
                                            cashier.fullName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: NataTextStyles.title,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: cashier.isActive
                                                ? NataColors.successBg
                                                : NataColors.background,
                                            borderRadius: BorderRadius.circular(
                                              NataRadius.pill,
                                            ),
                                          ),
                                          child: Text(
                                            cashier.isActive
                                                ? 'Aktif'
                                                : 'Nonaktif',
                                            style:
                                                NataTextStyles.caption.copyWith(
                                              color: cashier.isActive
                                                  ? NataColors.success
                                                  : NataColors.textSecondary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      cashier.lastLoginAt != null
                                          ? 'Login terakhir: ${ReceiptFormatter.formatReceiptTimestamp(cashier.lastLoginAt!)}'
                                          : 'Belum pernah login',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: NataTextStyles.caption,
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                key: Key('edit_cashier_${cashier.userId}'),
                                tooltip: 'Edit kasir',
                                onPressed: () => _openCashierFormSheet(
                                  context: context,
                                  ref: ref,
                                  existingCashier: cashier,
                                ),
                                icon: const Icon(
                                  LucideIcons.pencil,
                                  size: 18,
                                  color: NataColors.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                );
              },
            ),

            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Log Aktivitas Stok & Harga',
                    style: NataTextStyles.title,
                  ),
                ),
                IconButton(
                  tooltip: 'Segarkan log',
                  onPressed: () => ref.invalidate(activityLogsProvider),
                  icon: const Icon(LucideIcons.refreshCw, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 6),

            // Filter Chips jenis log (memakai ChipThemeData kontras WCAG)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final option in const <(String?, String)>[
                    (null, 'Semua'),
                    (StockActionType.priceUpdate, 'Ubah Harga'),
                    (StockActionType.restock, 'Stok Masuk'),
                    (StockActionType.retur, 'Retur'),
                    (StockActionType.sale, 'Penjualan'),
                    (StockActionType.voidRestore, 'Void'),
                  ]) ...[
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: NataFilterChip(
                        key: Key('log_filter_${option.$1 ?? 'ALL'}'),
                        label: option.$2,
                        selected: activeFilter == option.$1,
                        onSelected: (_) {
                          ref
                              .read(activityLogFilterProvider.notifier)
                              .select(option.$1);
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),

            logsAsync.when(
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(color: NataColors.primary),
                ),
              ),
              error: (err, _) => Text(
                'Gagal memuat log aktivitas: $err',
                style: NataTextStyles.body.copyWith(color: NataColors.danger),
              ),
              data: (entries) {
                if (entries.isEmpty) {
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        'Belum ada log aktivitas untuk filter ini.',
                        textAlign: TextAlign.center,
                        style: NataTextStyles.caption,
                      ),
                    ),
                  );
                }

                return Column(
                  children: [
                    for (final entry in entries) ...[
                      _ActivityLogCard(entry: entry),
                      const SizedBox(height: 8),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ActivityLogCard extends StatelessWidget {
  const _ActivityLogCard({required this.entry});

  final ActivityLogEntry entry;

  @override
  Widget build(BuildContext context) {
    final log = entry.log;
    final ({String title, Color bg, Color fg, IconData icon}) meta =
        switch (log.actionType) {
      StockActionType.priceUpdate => (
          title: 'Ubah harga ${entry.productName}',
          bg: NataColors.warningBg,
          fg: NataColors.warning,
          icon: LucideIcons.tag,
        ),
      StockActionType.restock => (
          title:
              'Stok masuk ${entry.productName} (+${log.stockDelta} ${entry.baseUnit})',
          bg: NataColors.successBg,
          fg: NataColors.success,
          icon: LucideIcons.packagePlus,
        ),
      StockActionType.retur => (
          title:
              'Retur ${entry.productName} (${log.stockDelta} ${entry.baseUnit})',
          bg: NataColors.dangerBg,
          fg: NataColors.danger,
          icon: LucideIcons.rotateCcw,
        ),
      StockActionType.voidRestore => (
          title:
              'Void · Pulihkan ${entry.productName} (+${log.stockDelta} ${entry.baseUnit})',
          bg: NataColors.dangerBg,
          fg: NataColors.danger,
          icon: LucideIcons.ban,
        ),
      _ => (
          title:
              'Penjualan ${entry.productName} (${log.stockDelta} ${entry.baseUnit})',
          bg: NataColors.primarySoft,
          fg: NataColors.primaryDark,
          icon: LucideIcons.shoppingBag,
        ),
    };

    final changeSummary = log.actionType == StockActionType.priceUpdate
        ? '${formatRupiah(log.oldValue)} -> ${formatRupiah(log.newValue)}'
        : 'Stok: ${log.oldValue} -> ${log.newValue} ${entry.baseUnit}';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: meta.bg,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Icon(meta.icon, size: 18, color: meta.fg),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    meta.title,
                    softWrap: true,
                    style: NataTextStyles.body.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Oleh ${entry.actorName} (${log.actorRole}) · $changeSummary',
                    softWrap: true,
                    style: NataTextStyles.caption,
                  ),
                  if (log.note.trim().isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      log.note,
                      softWrap: true,
                      style: NataTextStyles.caption.copyWith(
                        color: NataColors.textMuted,
                      ),
                    ),
                  ],
                  const SizedBox(height: 3),
                  Text(
                    ReceiptFormatter.formatReceiptTimestamp(log.createdAt),
                    style: NataTextStyles.caption.copyWith(
                      color: NataColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
