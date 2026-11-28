import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../auth/domain/rbac_guard.dart';
import '../../auth/providers/session_provider.dart';

/// Tab 3 — Transaksi (Riwayat & Buku Kasbon).
/// Menampilkan status hak akses RBAC: Master dapat Void nota; Kasir Read-Only.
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
    final canVoid = RbacGuard.canVoidTransaction(session.activeRole);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Riwayat & Kasbon'),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Indikator Hak Akses RBAC
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: canVoid ? NataColors.primarySoft : NataColors.warningBg,
                  border: Border.all(
                    color: canVoid
                        ? NataColors.primaryBorder
                        : NataColors.warning,
                  ),
                  borderRadius: BorderRadius.circular(NataRadius.button),
                ),
                child: Row(
                  children: [
                    Icon(
                      canVoid ? LucideIcons.shieldCheck : LucideIcons.eye,
                      size: 18,
                      color:
                          canVoid ? NataColors.primaryDark : NataColors.warning,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        canVoid
                            ? 'Mode Master: Riwayat penuh, cetak ulang struk, & Void transaksi aktif.'
                            : 'Mode Kasir (Read-Only): Hanya melihat riwayat & cetak ulang struk. Pembatalan (Void) hanya untuk Master.',
                        style: NataTextStyles.caption.copyWith(
                          color: canVoid
                              ? NataColors.primaryDark
                              : NataColors.warning,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('Riwayat Transaksi')),
                      selected: _selectedSubTab == 0,
                      onSelected: (_) => setState(() => _selectedSubTab = 0),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('Buku Kasbon')),
                      selected: _selectedSubTab == 1,
                      onSelected: (_) => setState(() => _selectedSubTab = 1),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Expanded(
                child: Card(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _selectedSubTab == 0
                                ? LucideIcons.receiptText
                                : LucideIcons.bookOpen,
                            size: 40,
                            color: NataColors.textMuted,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _selectedSubTab == 0
                                ? 'Belum ada riwayat transaksi'
                                : 'Belum ada catatan kasbon',
                            style: NataTextStyles.title,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _selectedSubTab == 0
                                ? 'Transaksi checkout & fitur Void (Master) akan terhubung pada Tahap 3–4.'
                                : 'Catatan piutang pelanggan & pembayaran cicilan akan aktif pada Tahap 3–4.',
                            textAlign: TextAlign.center,
                            style: NataTextStyles.caption,
                          ),
                        ],
                      ),
                    ),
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
