import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/app_error_logger.dart';
import '../../auth/domain/rbac_guard.dart';
import '../../auth/providers/session_provider.dart';

/// Daftar tab yang diizinkan untuk sesi aktif (Master: 4 Tab, Kasir: 3 Tab).
final allowedTabsProvider = Provider<List<AppTab>>((ref) {
  final session = ref.watch(sessionProvider);
  if (!session.isAuthenticated) {
    return const [];
  }
  return RbacGuard.allowedTabsForRole(session.activeRole);
});

/// Riverpod 3.x [Notifier] untuk mengelola tab aktif dengan proteksi RBAC keras.
///
/// Meskipun dipanggil langsung via kode/router, role `KASIR` akan selalu ditolak
/// mengakses [AppTab.profil] dan otomatis diarahkan kembali ke [AppTab.kasir].
class NavigationTabNotifier extends Notifier<AppTab> {
  @override
  AppTab build() {
    // Rebuild otomatis saat sesi/role berubah (termasuk saat Ganti Shift)
    ref.watch(sessionProvider.select((s) => (s.activeUserId, s.activeRole)));
    return AppTab.kasir;
  }

  /// Memilih tab tujuan; mengembalikan `false` jika diblokir oleh [RbacGuard].
  bool selectTab(AppTab target) {
    final session = ref.read(sessionProvider);
    if (!session.isAuthenticated) {
      return false;
    }
    if (!RbacGuard.canAccessTab(session.activeRole, target)) {
      return false;
    }
    state = target;
    AppErrorLogger.instance.recordBreadcrumb(
      'Tab: ${target.label} (${session.activeRole})',
    );
    return true;
  }

  /// Memilih tab berdasarkan indeks pada bar navigasi yang tampak di layar.
  bool selectByVisibleIndex(int visibleIndex) {
    final allowed = ref.read(allowedTabsProvider);
    if (visibleIndex < 0 || visibleIndex >= allowed.length) {
      return false;
    }
    return selectTab(allowed[visibleIndex]);
  }
}

final navigationTabProvider = NotifierProvider<NavigationTabNotifier, AppTab>(
  NavigationTabNotifier.new,
);
