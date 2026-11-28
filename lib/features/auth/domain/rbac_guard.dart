import '../../../core/constants/app_constants.dart';

/// Destinasi tab utama shell navigasi adaptif NATA POS.
enum AppTab {
  kasir('Kasir'),
  barang('Barang'),
  transaksi('Transaksi'),
  profil('Profil');

  const AppTab(this.label);
  final String label;
}

/// Pengecualian pelanggaran otorisasi RBAC (BR-01) pada lapisan repository/provider.
class UnauthorizedRoleException implements Exception {
  const UnauthorizedRoleException(this.message);

  final String message;

  @override
  String toString() => 'UnauthorizedRoleException: $message';
}

/// Penjaga aturan RBAC 2 Role (Master vs Kasir) di UI, router/provider, dan repository.
///
/// - `MASTER`: 4 Tab (`Kasir`, `Barang`, `Transaksi`, `Profil`), akses penuh
///   Profil Toko, Laporan Laba/Rugi, Kelola Kasir, dan Void Transaksi.
/// - `KASIR`: 3 Tab (`Kasir`, `Barang`, `Transaksi`), Tab `Profil` disembunyikan
///   total & diblokir dari Profil, Laba/Rugi, Kelola Kasir, dan Void Transaksi.
abstract final class RbacGuard {
  static List<AppTab> allowedTabsForRole(String role) {
    if (role == UserRole.master) {
      return const [
        AppTab.kasir,
        AppTab.barang,
        AppTab.transaksi,
        AppTab.profil,
      ];
    }
    return const [
      AppTab.kasir,
      AppTab.barang,
      AppTab.transaksi,
    ];
  }

  static bool canAccessTab(String role, AppTab tab) {
    return allowedTabsForRole(role).contains(tab);
  }

  static bool canAccessProfile(String role) => role == UserRole.master;

  static bool canAccessProfitLossReport(String role) => role == UserRole.master;

  static bool canVoidTransaction(String role) => role == UserRole.master;

  static bool canManageCashiers(String role) => role == UserRole.master;

  /// Memastikan aktor memiliki role `MASTER`; melempar [UnauthorizedRoleException]
  /// apabila dipanggil oleh `KASIR` atau role tidak dikenal.
  static void assertMasterAccess(String role, {required String action}) {
    if (role != UserRole.master) {
      throw UnauthorizedRoleException(
        'Akses ditolak: role $role tidak diizinkan untuk $action.',
      );
    }
  }
}
