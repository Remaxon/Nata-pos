/// Feature flags rilis aplikasi NATA POS.
///
/// Secara default v1.0 dirilis dalam mode **100% Offline (Plan Free)** sehingga
/// seluruh jalur Plan Pro Cloud dikunci dan opsi data demo hanya muncul di
/// mode debug (atau bila diaktifkan eksplisit via `--dart-define`).
abstract final class NataFeatureFlags {
  /// Aktifkan jalur Plan Pro Cloud (Supabase) saat siap rilis Pro:
  /// `flutter build appbundle --dart-define=ENABLE_PRO_CLOUD=true ...`
  static const bool enableProCloud = bool.fromEnvironment(
    'ENABLE_PRO_CLOUD',
    defaultValue: false,
  );

  /// `true` untuk rilis v1.0 Offline-First (seluruh jalur Plan Pro dikunci).
  static bool get offlineOnly => !enableProCloud;

  /// Aktifkan tombol data demo Toko Ayuk pada build non-debug bila diperlukan.
  static const bool enableDemoModeFlag = bool.fromEnvironment(
    'ENABLE_DEMO_MODE',
    defaultValue: false,
  );
}

/// Konstanta domain bisnis NATA POS yang mengunci aturan SRS & ERD.
abstract final class NataConstants {
  static const String appName = 'NATA POS';

  // Aturan PIN & Keamanan (BR-01)
  static const int pinLength = 4;
  static const int maxFailedPinAttempts = 5;
  static const Duration pinLockoutDuration = Duration(seconds: 30);

  // Aturan Transaksi & Scanner
  static const Duration barcodeScanDebounce = Duration(seconds: 2);
  static const int minVoidReasonLength = 5;
  static const int defaultMinStock = 5;
  static const int paperSize58mm = 58;
  static const int paperSize80mm = 80;

  // Breakpoint Responsif Adaptif (DESIGN_SYSTEM.md)
  static const double tabletBreakpoint = 600.0;
  static const double minTouchTarget = 48.0;
}

/// Jenis paket langganan toko (`stores.plan_type`).
abstract final class PlanType {
  static const String free = 'FREE';
  static const String pro = 'PRO';
  static const List<String> values = [free, pro];
}

/// Role pengguna POS (`users.role`).
abstract final class UserRole {
  static const String master = 'MASTER';
  static const String kasir = 'KASIR';
  static const List<String> values = [master, kasir];
}

/// Metode pembayaran transaksi (`transactions.payment_method`).
abstract final class PaymentMethod {
  static const String tunai = 'TUNAI';
  static const String transfer = 'TRANSFER';
  static const String qris = 'QRIS';
  static const String kasbon = 'KASBON';
  static const List<String> allValues = [tunai, transfer, qris, kasbon];
  static const List<String> kasbonPaymentValues = [tunai, transfer, qris];
}

/// Status transaksi (`transactions.status`).
abstract final class TransactionStatus {
  static const String completed = 'COMPLETED';
  static const String voided = 'VOID';
  static const List<String> values = [completed, voided];
}

/// Status catatan kasbon (`kasbon_records.status`).
abstract final class KasbonStatus {
  static const String belumLunas = 'BELUM_LUNAS';
  static const String lunas = 'LUNAS';
  static const String voided = 'VOID';
  static const List<String> values = [belumLunas, lunas, voided];
}

/// Jenis aksi audit stok & harga (`stock_price_logs.action_type`).
abstract final class StockActionType {
  static const String restock = 'RESTOCK';
  static const String priceUpdate = 'PRICE_UPDATE';
  static const String retur = 'RETUR';
  static const String sale = 'SALE';
  static const String voidRestore = 'VOID_RESTORE';
  static const List<String> values = [
    restock,
    priceUpdate,
    retur,
    sale,
    voidRestore,
  ];
}

/// Status sinkronisasi record lokal (`sync_status`).
abstract final class SyncStatus {
  static const String synced = 'SYNCED';
  static const String pending = 'PENDING';
  static const String failed = 'FAILED';
}

/// Operasi antrean sinkronisasi outbox (`sync_queue.operation`).
abstract final class SyncOperation {
  static const String upsert = 'UPSERT';
  static const String delta = 'DELTA';
  static const List<String> values = [upsert, delta];
}

/// Status item antrean sinkronisasi (`sync_queue.status`).
abstract final class SyncQueueStatus {
  static const String pending = 'PENDING';
  static const String syncing = 'SYNCING';
  static const String failed = 'FAILED';
  static const List<String> values = [pending, syncing, failed];
}
