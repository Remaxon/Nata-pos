import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/local/database_provider.dart';
import '../../auth/providers/session_provider.dart';
import '../data/transaction_repository.dart';

/// Riverpod 3.x [Notifier] untuk filter periode/status pada Riwayat Transaksi.
class TransactionHistoryFilterNotifier
    extends Notifier<TransactionHistoryFilter> {
  @override
  TransactionHistoryFilter build() {
    ref.watch(sessionProvider.select((s) => s.storeId));
    return TransactionHistoryFilter.today;
  }

  void select(TransactionHistoryFilter filter) => state = filter;
}

final transactionHistoryFilterProvider =
    NotifierProvider<
      TransactionHistoryFilterNotifier,
      TransactionHistoryFilter
    >(TransactionHistoryFilterNotifier.new);

/// Riverpod 3.x [AsyncNotifier] daftar Riwayat Transaksi sesuai filter aktif.
class TransactionHistoryNotifier
    extends AsyncNotifier<List<TransactionSummary>> {
  @override
  Future<List<TransactionSummary>> build() async {
    final storeId = ref.watch(sessionProvider.select((s) => s.storeId));
    if (storeId == null) return const [];
    final filter = ref.watch(transactionHistoryFilterProvider);
    return ref
        .watch(transactionRepositoryProvider)
        .getTransactions(storeId, filter: filter);
  }
}

final transactionHistoryProvider =
    AsyncNotifierProvider<TransactionHistoryNotifier, List<TransactionSummary>>(
      TransactionHistoryNotifier.new,
    );

/// Riverpod 3.x [AsyncNotifier] catatan Retur Barang untuk Riwayat Transaksi
/// (mengikuti filter aktif yang sama dengan daftar transaksi).
class StockReturnHistoryNotifier extends AsyncNotifier<List<StockReturnEntry>> {
  @override
  Future<List<StockReturnEntry>> build() async {
    final storeId = ref.watch(sessionProvider.select((s) => s.storeId));
    if (storeId == null) return const [];
    final filter = ref.watch(transactionHistoryFilterProvider);
    return ref
        .watch(transactionRepositoryProvider)
        .getStockReturns(storeId, filter: filter);
  }
}

final stockReturnHistoryProvider =
    AsyncNotifierProvider<StockReturnHistoryNotifier, List<StockReturnEntry>>(
      StockReturnHistoryNotifier.new,
    );

/// Riverpod 3.x [AsyncNotifier] daftar catatan piutang Buku Kasbon pelanggan.
class KasbonListNotifier extends AsyncNotifier<List<KasbonWithDetails>> {
  @override
  Future<List<KasbonWithDetails>> build() async {
    final storeId = ref.watch(sessionProvider.select((s) => s.storeId));
    if (storeId == null) return const [];
    return ref.watch(transactionRepositoryProvider).getKasbonRecords(storeId);
  }
}

final kasbonListProvider =
    AsyncNotifierProvider<KasbonListNotifier, List<KasbonWithDetails>>(
      KasbonListNotifier.new,
    );
