import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../data/local/daos/auth_dao.dart';
import '../../../data/local/database_provider.dart';
import '../../auth/providers/session_provider.dart';
import '../services/outbox_sync_worker.dart';

/// Status tampilan indikator sinkronisasi Cloud di header aplikasi.
enum CloudSyncStatusKind { localFree, synced, syncing, pending, offlineError }

/// Snapshot state sinkronisasi Cloud Plan Pro (Riverpod 3.x).
class CloudSyncState {
  const CloudSyncState({
    this.kind = CloudSyncStatusKind.localFree,
    this.pendingCount = 0,
    this.failedCount = 0,
    this.lastSyncedAt,
    this.lastError,
    this.nextRetryDelay,
  });

  final CloudSyncStatusKind kind;
  final int pendingCount;
  final int failedCount;
  final String? lastSyncedAt;
  final String? lastError;
  final Duration? nextRetryDelay;

  CloudSyncState copyWith({
    CloudSyncStatusKind? kind,
    int? pendingCount,
    int? failedCount,
    String? lastSyncedAt,
    String? lastError,
    bool clearError = false,
    Duration? nextRetryDelay,
    bool clearNextRetryDelay = false,
  }) {
    return CloudSyncState(
      kind: kind ?? this.kind,
      pendingCount: pendingCount ?? this.pendingCount,
      failedCount: failedCount ?? this.failedCount,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      lastError: clearError ? null : (lastError ?? this.lastError),
      nextRetryDelay: clearNextRetryDelay
          ? null
          : (nextRetryDelay ?? this.nextRetryDelay),
    );
  }
}

/// Riverpod 3.x [Notifier] untuk mengelola status sync header & Outbox Sync Worker.
class CloudSyncNotifier extends Notifier<CloudSyncState> {
  @override
  CloudSyncState build() {
    final planType = ref.watch(
      sessionProvider.select((s) => s.store?.planType),
    );
    if (planType != PlanType.pro) {
      return const CloudSyncState(kind: CloudSyncStatusKind.localFree);
    }
    return const CloudSyncState(kind: CloudSyncStatusKind.synced);
  }

  /// Membaca ulang jumlah antrean `sync_queue` & timestamp sinkronisasi terakhir.
  Future<void> refreshStatus() async {
    final store = ref.read(sessionProvider).store;
    if (store == null || store.planType != PlanType.pro) {
      state = const CloudSyncState(kind: CloudSyncStatusKind.localFree);
      return;
    }

    final worker = ref.read(outboxSyncWorkerProvider);
    final counts = await worker.getQueueCounts();
    final lastSync = await ref
        .read(authDaoProvider)
        .getSetting(LocalSettingKeys.lastSyncAt);

    final nextKind = counts.failedCount > 0
        ? CloudSyncStatusKind.offlineError
        : (counts.pendingCount > 0
              ? CloudSyncStatusKind.pending
              : CloudSyncStatusKind.synced);

    state = state.copyWith(
      kind: nextKind,
      pendingCount: counts.pendingCount,
      failedCount: counts.failedCount,
      lastSyncedAt: lastSync,
      clearError: counts.failedCount == 0,
    );
  }

  /// Menjalankan satu siklus Outbox Sync Worker (FIFO + backoff + RPC `apply_stock_delta`).
  Future<SyncRunResult> syncNow({bool ignoreBackoff = true}) async {
    final store = ref.read(sessionProvider).store;
    if (store == null || store.planType != PlanType.pro) {
      state = const CloudSyncState(kind: CloudSyncStatusKind.localFree);
      return const SyncRunResult(
        processedCount: 0,
        failedCount: 0,
        remainingPendingCount: 0,
      );
    }

    state = state.copyWith(kind: CloudSyncStatusKind.syncing, clearError: true);

    final worker = ref.read(outboxSyncWorkerProvider);
    final result = await worker.processPendingQueue(
      ignoreBackoff: ignoreBackoff,
    );
    final lastSync = await ref
        .read(authDaoProvider)
        .getSetting(LocalSettingKeys.lastSyncAt);

    final nextKind = result.failedCount > 0
        ? CloudSyncStatusKind.offlineError
        : (result.remainingPendingCount > 0
              ? CloudSyncStatusKind.pending
              : CloudSyncStatusKind.synced);

    state = CloudSyncState(
      kind: nextKind,
      pendingCount: result.remainingPendingCount,
      failedCount: result.failedCount,
      lastSyncedAt: lastSync,
      lastError: result.lastError,
      nextRetryDelay: result.nextRetryDelay,
    );

    return result;
  }
}

final cloudSyncProvider = NotifierProvider<CloudSyncNotifier, CloudSyncState>(
  CloudSyncNotifier.new,
);
