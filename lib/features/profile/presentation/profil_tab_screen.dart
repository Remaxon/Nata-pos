import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/local/database_provider.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/rbac_guard.dart';
import '../../auth/providers/session_provider.dart';

/// Tab 4 — Profil Master (KHUSUS ROLE `MASTER`).
///
/// Dilindungi oleh [RbacGuard] di provider & widget. Menyediakan ringkasan toko,
/// status paket Free/Pro & `device_id`, manajemen akun Kasir (tambah & nonaktif),
/// serta pratinjau menu manajemen Tahap 4.
class ProfilTabScreen extends ConsumerWidget {
  const ProfilTabScreen({super.key});

  Future<void> _openAddCashierSheet(BuildContext context, WidgetRef ref) async {
    final session = ref.read(sessionProvider);
    if (!session.canAccessProfile || session.storeId == null) return;

    final nameController = TextEditingController();
    final pinController = TextEditingController();
    String? errorMsg;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              MediaQuery.viewInsetsOf(ctx).bottom + 24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Tambah Akun Kasir', style: NataTextStyles.headline),
                const SizedBox(height: 6),
                Text(
                  'Kasir hanya mendapat akses 3 Tab (Kasir, Barang, Transaksi Read-Only).',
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
                      style: NataTextStyles.caption.copyWith(
                        color: NataColors.danger,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                TextField(
                  controller: nameController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Nama Kasir *',
                    hintText: 'Contoh: Budi Santoso',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: pinController,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: NataConstants.pinLength,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'PIN Kasir (4 Digit) *',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () async {
                    final pin = pinController.text.trim();
                    if (nameController.text.trim().length < 2) {
                      setSheetState(
                        () => errorMsg = 'Nama kasir minimal 2 karakter.',
                      );
                      return;
                    }
                    if (!AuthRepository.isValidPinFormat(pin)) {
                      setSheetState(
                        () => errorMsg = 'PIN Kasir wajib tepat 4 digit angka.',
                      );
                      return;
                    }
                    try {
                      await ref.read(authRepositoryProvider).createCashierAccount(
                            actorRole: session.activeRole,
                            storeId: session.storeId!,
                            fullName: nameController.text,
                            pin: pin,
                          );
                      ref.invalidate(storeUsersProvider);
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    } catch (e) {
                      setSheetState(() => errorMsg = e.toString());
                    }
                  },
                  child: const Text('Simpan Akun Kasir'),
                ),
              ],
            ),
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
    final usersAsync = ref.watch(storeUsersProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profil Master'),
        actions: [
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: NataColors.surface,
            ),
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
            // Kartu Profil Toko & Status Paket
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: NataColors.primary,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          alignment: Alignment.center,
                          child: const Icon(
                            LucideIcons.store,
                            color: NataColors.surface,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                store?.storeName ?? 'Toko NATA',
                                style: NataTextStyles.title,
                              ),
                              Text(
                                'Master: ${session.activeUserName ?? '-'}',
                                style: NataTextStyles.caption,
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: NataColors.primarySoft,
                            border: Border.all(color: NataColors.primaryBorder),
                            borderRadius:
                                BorderRadius.circular(NataRadius.pill),
                          ),
                          child: Text(
                            'PLAN ${store?.planType ?? PlanType.free}',
                            style: NataTextStyles.caption.copyWith(
                              color: NataColors.primaryDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Divider(),
                    ),
                    Text(
                      'Kode Perangkat: ${store?.deviceCode ?? 'D1'} · ID: ${session.deviceId ?? '-'}',
                      style: NataTextStyles.caption,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Manajemen Akun Kasir (bisa langsung tambah Kasir untuk tes RBAC di HP)
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Akun Kasir Toko',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NataTextStyles.title,
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: () => _openAddCashierSheet(context, ref),
                  icon: const Icon(LucideIcons.userPlus, size: 16),
                  label: const Text('Tambah Kasir'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            usersAsync.when(
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(color: NataColors.primary),
                ),
              ),
              error: (err, _) => Text('Error: $err'),
              data: (allUsers) {
                final cashiers =
                    allUsers.where((u) => u.role == UserRole.kasir).toList();
                if (cashiers.isEmpty) {
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Belum ada akun Kasir. Tekan "Tambah Kasir" untuk membuat akun Kasir baru.',
                        style: NataTextStyles.caption,
                      ),
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final cashier in cashiers) ...[
                      Card(
                        child: SwitchListTile(
                          title: Text(
                            cashier.fullName,
                            style: NataTextStyles.body.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            cashier.isActive
                                ? 'Aktif · 3 Tab (Profil disembunyikan)'
                                : 'Nonaktif · Login diblokir',
                            style: NataTextStyles.caption,
                          ),
                          value: cashier.isActive,
                          activeThumbColor: NataColors.primary,
                          onChanged: (value) async {
                            await ref
                                .read(authRepositoryProvider)
                                .setCashierStatus(
                                  actorRole: session.activeRole,
                                  cashierUserId: cashier.userId,
                                  isActive: value,
                                );
                            ref.invalidate(storeUsersProvider);
                          },
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                );
              },
            ),
            const SizedBox(height: 16),

            // Daftar Modul Manajemen Khusus Master (Tahap 4–5)
            Text('Menu Manajemen Master', style: NataTextStyles.title),
            const SizedBox(height: 10),
            const _MasterMenuTile(
              icon: LucideIcons.barChart3,
              title: 'Laporan Laba / Rugi Bulanan',
              subtitle: 'Basis akrual + Piutang Belum Tertagih (Tahap 4)',
            ),
            const SizedBox(height: 8),
            const _MasterMenuTile(
              icon: LucideIcons.printer,
              title: 'Printer Bluetooth & Template Struk',
              subtitle: 'ESC/POS 58mm / 80mm & QRIS Statis (Tahap 4)',
            ),
            const SizedBox(height: 8),
            const _MasterMenuTile(
              icon: LucideIcons.cloud,
              title: 'Paket Langganan & Backup Data',
              subtitle: 'Backup JSON Lokal (Free) / Supabase Sync (Pro)',
            ),
          ],
        ),
      ),
    );
  }
}

class _MasterMenuTile extends StatelessWidget {
  const _MasterMenuTile({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: NataColors.primarySoft,
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: Icon(icon, color: NataColors.primary, size: 20),
        ),
        title: Text(
          title,
          style: NataTextStyles.body.copyWith(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(subtitle, style: NataTextStyles.caption),
      ),
    );
  }
}
