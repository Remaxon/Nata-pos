import 'package:drift/drift.dart';

import '../../../core/constants/app_constants.dart';
import '../app_database.dart';
import '../tables/pos_tables.dart';

part 'auth_dao.g.dart';

/// Kunci penyimpanan konfigurasi lokal perangkat di tabel `local_settings`.
abstract final class LocalSettingKeys {
  static const String deviceId = 'device_id';
  static const String recoveryQuestion = 'recovery_question';
  static const String recoveryAnswerHash = 'recovery_answer_hash';
  static const String recoveryAnswerSalt = 'recovery_answer_salt';
  static const String receiptShowLogo = 'receipt_show_logo';
  static const String printerName = 'printer_name';
  static const String printerMac = 'printer_mac';
  static const String lastSyncAt = 'last_sync_at';
  static const String uiTextScale = 'ui_text_scale';
  static const String onboardingTourSeenMaster = 'onboarding_tour_seen_master';
  static const String onboardingTourSeenKasir = 'onboarding_tour_seen_kasir';
}

/// DAO autentikasi, pengecekan sesi toko/perangkat, pengguna, dan lockout PIN.
@DriftAccessor(tables: [Stores, Users, LocalSettings])
class AuthDao extends DatabaseAccessor<AppDatabase> with _$AuthDaoMixin {
  AuthDao(super.db);

  /// Mengambil toko utama yang terdaftar di perangkat ini (null jika belum setup).
  Future<Store?> getPrimaryStore() {
    return (select(stores)..limit(1)).getSingleOrNull();
  }

  /// Mengambil pengguna berdasarkan `user_id`.
  Future<User?> getUserById(String userId) {
    return (select(users)..where((t) => t.userId.equals(userId)))
        .getSingleOrNull();
  }

  /// Mengambil seluruh pengguna milik [storeId] (bisa difilter aktif / role).
  Future<List<User>> getUsersForStore(
    String storeId, {
    String? role,
    bool onlyActive = true,
  }) {
    final query = select(users)
      ..where((t) {
        Expression<bool> condition = t.storeId.equals(storeId);
        if (onlyActive) {
          condition = condition & t.isActive.equals(true);
        }
        if (role != null) {
          condition = condition & t.role.equals(role);
        }
        return condition;
      })
      ..orderBy([
        (t) => OrderingTerm.asc(t.role),
        (t) => OrderingTerm.asc(t.fullName),
      ]);
    return query.get();
  }

  /// Memantau daftar pengguna pada [storeId] secara reaktif.
  Stream<List<User>> watchUsersForStore(
    String storeId, {
    String? role,
    bool onlyActive = false,
  }) {
    final query = select(users)
      ..where((t) {
        Expression<bool> condition = t.storeId.equals(storeId);
        if (onlyActive) {
          condition = condition & t.isActive.equals(true);
        }
        if (role != null) {
          condition = condition & t.role.equals(role);
        }
        return condition;
      })
      ..orderBy([
        (t) => OrderingTerm.asc(t.role),
        (t) => OrderingTerm.asc(t.fullName),
      ]);
    return query.watch();
  }

  /// Mengambil nilai setting lokal berdasarkan [key].
  Future<String?> getSetting(String key) async {
    final row = await (select(localSettings)
          ..where((t) => t.settingKey.equals(key)))
        .getSingleOrNull();
    return row?.settingValue;
  }

  /// Menyimpan atau memperbarui setting lokal perangkat.
  Future<void> setSetting(String key, String value) {
    return into(localSettings).insertOnConflictUpdate(
      LocalSettingsCompanion.insert(
        settingKey: key,
        settingValue: value,
        updatedAt: Value(nowUtcIso8601()),
      ),
    );
  }

  /// Mendapatkan `device_id` unik perangkat ini (membuat baru bila belum ada).
  Future<String> getOrCreateDeviceId() async {
    final existing = await getSetting(LocalSettingKeys.deviceId);
    if (existing != null && existing.trim().isNotEmpty) {
      return existing;
    }
    final generated = 'DEV-${generateUuidV4().substring(0, 8).toUpperCase()}';
    await setSetting(LocalSettingKeys.deviceId, generated);
    return generated;
  }

  /// Memperbarui `failed_attempts` dan `locked_until` saat PIN salah.
  Future<void> recordFailedPinAttempt({
    required String userId,
    required int failedAttempts,
    required String? lockedUntilIso,
    required String updatedAtIso,
  }) {
    return (update(users)..where((t) => t.userId.equals(userId))).write(
      UsersCompanion(
        failedAttempts: Value(failedAttempts),
        lockedUntil: Value(lockedUntilIso),
        updatedAt: Value(updatedAtIso),
      ),
    );
  }

  /// Mereset percobaan salah dan mencatat `last_login_at` + `device_id` saat login sukses.
  Future<void> recordSuccessfulLogin({
    required String userId,
    required String deviceId,
    required String loginAtIso,
  }) {
    return (update(users)..where((t) => t.userId.equals(userId))).write(
      UsersCompanion(
        failedAttempts: const Value(0),
        lockedUntil: const Value(null),
        deviceId: Value(deviceId),
        lastLoginAt: Value(loginAtIso),
        updatedAt: Value(loginAtIso),
      ),
    );
  }

  /// Mengganti PIN pengguna sekaligus membuka kunci lockout.
  Future<void> updateUserPin({
    required String userId,
    required String pinHash,
    required String pinSalt,
    required String updatedAtIso,
  }) {
    return (update(users)..where((t) => t.userId.equals(userId))).write(
      UsersCompanion(
        pinHash: Value(pinHash),
        pinSalt: Value(pinSalt),
        failedAttempts: const Value(0),
        lockedUntil: const Value(null),
        updatedAt: Value(updatedAtIso),
      ),
    );
  }

  /// Mengaktifkan atau menonaktifkan akun Kasir (Master tidak boleh dinonaktifkan).
  Future<void> setCashierActive({
    required String userId,
    required bool isActive,
  }) {
    return (update(users)
          ..where(
            (t) => t.userId.equals(userId) & t.role.equals(UserRole.kasir),
          ))
        .write(
      UsersCompanion(
        isActive: Value(isActive),
        updatedAt: Value(nowUtcIso8601()),
      ),
    );
  }
}
