import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/local/database_provider.dart';
import '../../auth/domain/rbac_guard.dart';
import '../../auth/providers/session_provider.dart';
import '../data/profile_repository.dart';
import '../services/profit_loss_report_service.dart';

/// Filter jenis aksi untuk halaman Log Aktivitas (`stock_price_logs`).
class ActivityLogFilterNotifier extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(sessionProvider.select((s) => s.storeId));
    return null; // null = Semua
  }

  void select(String? actionType) => state = actionType;
}

final activityLogFilterProvider =
    NotifierProvider<ActivityLogFilterNotifier, String?>(
      ActivityLogFilterNotifier.new,
    );

/// Daftar Log Aktivitas stok & harga milik toko (eksklusif Role Master).
class ActivityLogsNotifier extends AsyncNotifier<List<ActivityLogEntry>> {
  @override
  Future<List<ActivityLogEntry>> build() async {
    final session = ref.watch(sessionProvider);
    final storeId = session.storeId;
    if (storeId == null || !RbacGuard.canAccessProfile(session.activeRole)) {
      return const [];
    }
    final filter = ref.watch(activityLogFilterProvider);
    return ref
        .watch(profileRepositoryProvider)
        .getActivityLogs(
          storeId: storeId,
          actorRole: session.activeRole,
          actionType: filter,
        );
  }
}

final activityLogsProvider =
    AsyncNotifierProvider<ActivityLogsNotifier, List<ActivityLogEntry>>(
      ActivityLogsNotifier.new,
    );

/// State bulan & tahun terpilih pada Laporan Laba/Rugi Bulanan.
class ReportMonthNotifier extends Notifier<({int year, int month})> {
  @override
  ({int year, int month}) build() {
    final now = ref.watch(clockProvider)().toLocal();
    return (year: now.year, month: now.month);
  }

  void previousMonth() {
    if (state.month == 1) {
      state = (year: state.year - 1, month: 12);
    } else {
      state = (year: state.year, month: state.month - 1);
    }
  }

  void nextMonth() {
    if (state.month == 12) {
      state = (year: state.year + 1, month: 1);
    } else {
      state = (year: state.year, month: state.month + 1);
    }
  }

  void select(int year, int month) => state = (year: year, month: month);
}

final reportMonthProvider =
    NotifierProvider<ReportMonthNotifier, ({int year, int month})>(
      ReportMonthNotifier.new,
    );

/// Data Laporan Laba/Rugi Bulanan berbasis Akrual (eksklusif Role Master).
class MonthlyProfitLossNotifier
    extends AsyncNotifier<MonthlyProfitLossReport?> {
  @override
  Future<MonthlyProfitLossReport?> build() async {
    final session = ref.watch(sessionProvider);
    final storeId = session.storeId;
    if (storeId == null ||
        !RbacGuard.canAccessProfitLossReport(session.activeRole)) {
      return null;
    }
    final period = ref.watch(reportMonthProvider);
    return ref
        .watch(profitLossReportServiceProvider)
        .generateMonthlyReport(
          storeId: storeId,
          actorRole: session.activeRole,
          year: period.year,
          month: period.month,
        );
  }
}

final monthlyProfitLossProvider =
    AsyncNotifierProvider<MonthlyProfitLossNotifier, MonthlyProfitLossReport?>(
      MonthlyProfitLossNotifier.new,
    );

/// Preferensi toggle Tampilkan Logo Toko pada Template Struk Thermal.
class ReceiptShowLogoNotifier extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async {
    ref.watch(sessionProvider.select((s) => s.storeId));
    return ref.watch(profileRepositoryProvider).getShowLogoOnReceipt();
  }
}

final receiptShowLogoProvider =
    AsyncNotifierProvider<ReceiptShowLogoNotifier, bool>(
      ReceiptShowLogoNotifier.new,
    );
