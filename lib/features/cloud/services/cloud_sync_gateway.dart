import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';

/// Pengecualian saat sinkronisasi ke server Cloud Supabase gagal / offline.
class CloudSyncException implements Exception {
  const CloudSyncException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Kontrak gateway sinkronisasi Cloud (Supabase PostgREST + RPC `apply_stock_delta`).
///
/// Memisahkan detail HTTP/PostgREST agar Outbox Sync Worker, Initial Push, dan
/// simulasi 2 perangkat offline (**TC-10**) dapat diuji 100% deterministik.
abstract interface class CloudSyncGateway {
  bool get isAvailable;

  /// Mengirim batch `UPSERT` baris data ke tabel Supabase [table].
  Future<void> upsertRows({
    required String table,
    required List<Map<String, dynamic>> rows,
    String? onConflict,
  });

  /// Memanggil RPC atomik & idempoten `apply_stock_delta` di PostgreSQL Supabase.
  /// Mengembalikan nilai stok akhir di Cloud (atau null jika tidak tersedia).
  Future<int?> applyStockDelta({
    required String logId,
    required String storeId,
    required String productId,
    required String actorUserId,
    required String actorRole,
    required String actionType,
    required int stockDelta,
    required int oldValue,
    required int newValue,
    required String note,
    required String createdAt,
  });

  /// Mengambil stok terkini produk di Cloud (untuk rekonsiliasi multi-perangkat).
  Future<int?> fetchProductStock({
    required String storeId,
    required String productId,
  });
}

/// Implementasi produksi memakai `supabase_flutter` (`Postgrest` + RPC).
class SupabaseCloudSyncGateway implements CloudSyncGateway {
  const SupabaseCloudSyncGateway();

  SupabaseClient? get _client =>
      SupabaseConfig.isInitialized ? Supabase.instance.client : null;

  @override
  bool get isAvailable =>
      SupabaseConfig.isInitialized && _client?.auth.currentSession != null;

  SupabaseClient _requireClient() {
    final client = _client;
    if (client == null) {
      throw const CloudSyncException(
        'Supabase belum dikonfigurasi pada build ini.',
      );
    }
    if (client.auth.currentSession == null) {
      throw const CloudSyncException(
        'Sesi akun Cloud belum aktif. Silakan masuk terlebih dahulu.',
      );
    }
    return client;
  }

  @override
  Future<void> upsertRows({
    required String table,
    required List<Map<String, dynamic>> rows,
    String? onConflict,
  }) async {
    if (rows.isEmpty) return;
    final client = _requireClient();
    try {
      await client.from(table).upsert(rows, onConflict: onConflict);
    } catch (e) {
      throw CloudSyncException('Gagal upsert tabel $table: $e');
    }
  }

  @override
  Future<int?> applyStockDelta({
    required String logId,
    required String storeId,
    required String productId,
    required String actorUserId,
    required String actorRole,
    required String actionType,
    required int stockDelta,
    required int oldValue,
    required int newValue,
    required String note,
    required String createdAt,
  }) async {
    final client = _requireClient();
    try {
      final result = await client.rpc<dynamic>(
        'apply_stock_delta',
        params: {
          'p_log_id': logId,
          'p_store_id': storeId,
          'p_product_id': productId,
          'p_actor_user_id': actorUserId,
          'p_actor_role': actorRole,
          'p_action_type': actionType,
          'p_stock_delta': stockDelta,
          'p_old_value': oldValue,
          'p_new_value': newValue,
          'p_note': note,
          'p_created_at': createdAt,
        },
      );
      if (result is int) return result;
      if (result is num) return result.toInt();
      return null;
    } catch (e) {
      throw CloudSyncException('Gagal memanggil RPC apply_stock_delta: $e');
    }
  }

  @override
  Future<int?> fetchProductStock({
    required String storeId,
    required String productId,
  }) async {
    final client = _requireClient();
    try {
      final row = await client
          .from('products')
          .select('stock_qty')
          .eq('store_id', storeId)
          .eq('product_id', productId)
          .maybeSingle();
      final qty = row?['stock_qty'];
      if (qty is int) return qty;
      if (qty is num) return qty.toInt();
      return null;
    } catch (e) {
      throw CloudSyncException('Gagal membaca stok Cloud: $e');
    }
  }
}
