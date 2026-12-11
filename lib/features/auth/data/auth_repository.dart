import 'package:drift/drift.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/pin_hasher.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/daos/auth_dao.dart';
import '../../../data/local/seed/toko_ayuk_seeder.dart';
import '../../../data/local/tables/pos_tables.dart';
import '../domain/rbac_guard.dart';

/// Hasil pengecekan sesi perangkat pada Splash Screen.
class DeviceSessionCheck {
  const DeviceSessionCheck({
    required this.hasStoreSetup,
    required this.deviceId,
    this.store,
    this.planType,
    this.hasActiveUsers = false,
  });

  final bool hasStoreSetup;
  final String deviceId;
  final Store? store;
  final String? planType;
  final bool hasActiveUsers;
}

/// Alasan kegagalan login PIN 4 digit.
enum PinLoginFailureReason {
  userNotFound,
  userInactive,
  invalidPinFormat,
  wrongPin,
  lockedOut,
}

/// Hasil verifikasi login PIN 4 digit (termasuk informasi sisa percobaan & lockout).
class PinLoginResult {
  const PinLoginResult._({
    required this.isSuccess,
    this.user,
    this.store,
    this.failureReason,
    this.remainingAttempts = 0,
    this.remainingLockoutSeconds = 0,
    this.lockedUntil,
    this.message = '',
  });

  factory PinLoginResult.success({required User user, required Store store}) {
    return PinLoginResult._(
      isSuccess: true,
      user: user,
      store: store,
      remainingAttempts: NataConstants.maxFailedPinAttempts,
    );
  }

  factory PinLoginResult.failure({
    required PinLoginFailureReason reason,
    required String message,
    int remainingAttempts = 0,
    int remainingLockoutSeconds = 0,
    DateTime? lockedUntil,
  }) {
    return PinLoginResult._(
      isSuccess: false,
      failureReason: reason,
      remainingAttempts: remainingAttempts,
      remainingLockoutSeconds: remainingLockoutSeconds,
      lockedUntil: lockedUntil,
      message: message,
    );
  }

  final bool isSuccess;
  final User? user;
  final Store? store;
  final PinLoginFailureReason? failureReason;
  final int remainingAttempts;
  final int remainingLockoutSeconds;
  final DateTime? lockedUntil;
  final String message;
}

/// Daftar pertanyaan pemulihan lokal bawaan untuk reset PIN Master offline.
const List<String> kDefaultRecoveryQuestions = [
  'Apa nama jalan lokasi toko Anda?',
  'Siapa nama panggilan ibu kandung Anda?',
  'Apa nama barang paling laris di toko Anda?',
  'Di kota mana Anda dilahirkan?',
];

/// Repository autentikasi, setup awal toko, lockout PIN 30 detik, dan kelola Kasir.
class AuthRepository {
  AuthRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  DateTime _nowUtc() => _clock().toUtc();

  static bool isValidPinFormat(String pin) {
    return RegExp(r'^\d{4}$').hasMatch(pin);
  }

  /// Pengecekan sesi pada Splash Screen: membaca `stores.plan_type` & `device_id`.
  Future<DeviceSessionCheck> checkDeviceSession() async {
    final deviceId = await _db.authDao.getOrCreateDeviceId();
    final store = await _db.authDao.getPrimaryStore();
    if (store == null) {
      return DeviceSessionCheck(hasStoreSetup: false, deviceId: deviceId);
    }

    final activeUsers = await _db.authDao.getUsersForStore(
      store.storeId,
      onlyActive: true,
    );
    return DeviceSessionCheck(
      hasStoreSetup: true,
      deviceId: deviceId,
      store: store,
      planType: store.planType,
      hasActiveUsers: activeUsers.isNotEmpty,
    );
  }

  /// First-Time Setup Lokal (Plan Free) atau Registrasi Toko (Plan Pro).
  Future<Store> completeFirstTimeSetup({
    required String storeName,
    required String ownerName,
    required String masterPin,
    required String recoveryQuestion,
    required String recoveryAnswer,
    String planType = PlanType.free,
    String? cloudEmail,
    String phone = '',
    String? initialCashierName,
    String? initialCashierPin,
  }) async {
    final cleanStoreName = storeName.trim();
    final cleanOwnerName = ownerName.trim();
    final cleanQuestion = recoveryQuestion.trim();
    final cleanAnswer = recoveryAnswer.trim().toLowerCase();

    if (cleanStoreName.length < 2) {
      throw ArgumentError('Nama toko minimal 2 karakter.');
    }
    if (cleanOwnerName.length < 2) {
      throw ArgumentError('Nama pemilik minimal 2 karakter.');
    }
    if (!isValidPinFormat(masterPin)) {
      throw ArgumentError('PIN Master wajib tepat 4 digit angka.');
    }
    if (cleanQuestion.isEmpty || cleanAnswer.length < 2) {
      throw ArgumentError(
        'Pertanyaan dan jawaban pemulihan lokal wajib diisi (minimal 2 karakter).',
      );
    }
    if (!PlanType.values.contains(planType)) {
      throw ArgumentError('Tipe paket tidak valid: $planType');
    }

    final deviceId = await _db.authDao.getOrCreateDeviceId();
    final nowIso = _nowUtc().toIso8601String();

    return _db.transaction(() async {
      final storeId = generateUuidV4();
      await _db
          .into(_db.stores)
          .insert(
            StoresCompanion.insert(
              storeId: Value(storeId),
              storeName: cleanStoreName,
              phone: Value(phone.trim()),
              planType: Value(planType),
              cloudAccountEmail: Value(
                cloudEmail?.trim().isEmpty ?? true ? null : cloudEmail!.trim(),
              ),
              receiptHeader: Value(cleanStoreName.toUpperCase()),
              receiptFooter: Value(
                'Terima kasih telah berbelanja di $cleanStoreName!',
              ),
              paperSize: const Value(NataConstants.paperSize58mm),
              minStockDefault: const Value(NataConstants.defaultMinStock),
              deviceCode: const Value('D1'),
              updatedAt: Value(nowIso),
            ),
          );

      final masterSalt = PinHasher.generateSalt();
      await _db
          .into(_db.users)
          .insert(
            UsersCompanion.insert(
              userId: Value(generateUuidV4()),
              storeId: storeId,
              fullName: cleanOwnerName,
              role: UserRole.master,
              pinHash: PinHasher.hashPin(masterPin, masterSalt),
              pinSalt: masterSalt,
              deviceId: Value(deviceId),
              updatedAt: Value(nowIso),
            ),
          );

      if (initialCashierName != null &&
          initialCashierName.trim().length >= 2 &&
          initialCashierPin != null &&
          isValidPinFormat(initialCashierPin)) {
        final cashierSalt = PinHasher.generateSalt();
        await _db
            .into(_db.users)
            .insert(
              UsersCompanion.insert(
                userId: Value(generateUuidV4()),
                storeId: storeId,
                fullName: initialCashierName.trim(),
                role: UserRole.kasir,
                pinHash: PinHasher.hashPin(initialCashierPin, cashierSalt),
                pinSalt: cashierSalt,
                deviceId: Value(deviceId),
                updatedAt: Value(nowIso),
              ),
            );
      }

      // Simpan pertanyaan pemulihan lokal & hash jawaban (salted SHA-256)
      final answerSalt = PinHasher.generateSalt();
      await _db.authDao.setSetting(
        LocalSettingKeys.recoveryQuestion,
        cleanQuestion,
      );
      await _db.authDao.setSetting(
        LocalSettingKeys.recoveryAnswerSalt,
        answerSalt,
      );
      await _db.authDao.setSetting(
        LocalSettingKeys.recoveryAnswerHash,
        PinHasher.hashPin(cleanAnswer, answerSalt),
      );

      return (_db.select(
        _db.stores,
      )..where((t) => t.storeId.equals(storeId))).getSingle();
    });
  }

  /// Menanam data contoh Toko Ayuk beserta pertanyaan pemulihan demo lokal.
  Future<Store> seedDemoTokoAyuk() async {
    final deviceId = await _db.authDao.getOrCreateDeviceId();
    final seed = await TokoAyukSeeder.seedIfEmpty(_db);

    final existingQuestion = await _db.authDao.getSetting(
      LocalSettingKeys.recoveryQuestion,
    );
    if (existingQuestion == null) {
      final salt = PinHasher.generateSalt();
      await _db.authDao.setSetting(
        LocalSettingKeys.recoveryQuestion,
        kDefaultRecoveryQuestions.first,
      );
      await _db.authDao.setSetting(LocalSettingKeys.recoveryAnswerSalt, salt);
      await _db.authDao.setSetting(
        LocalSettingKeys.recoveryAnswerHash,
        PinHasher.hashPin('merdeka', salt),
      );
    }

    await (_db.update(_db.users)..where((t) => t.storeId.equals(seed.storeId)))
        .write(UsersCompanion(deviceId: Value(deviceId)));

    return (_db.select(
      _db.stores,
    )..where((t) => t.storeId.equals(seed.storeId))).getSingle();
  }

  /// Mengembalikan sisa detik lockout aktif pengguna (0 bila tidak terkunci).
  int getRemainingLockoutSeconds(User user) {
    final lockedUntilRaw = user.lockedUntil;
    if (lockedUntilRaw == null || lockedUntilRaw.isEmpty) return 0;
    final lockedUntil = DateTime.tryParse(lockedUntilRaw)?.toUtc();
    if (lockedUntil == null) return 0;

    final diffMs = lockedUntil.difference(_nowUtc()).inMilliseconds;
    if (diffMs <= 0) return 0;
    return (diffMs / 1000).ceil();
  }

  /// Verifikasi PIN 4 digit salted SHA-256 + lockout 30 detik setelah 5x salah.
  Future<PinLoginResult> verifyPinLogin({
    required String userId,
    required String pin,
  }) async {
    final user = await _db.authDao.getUserById(userId);
    if (user == null) {
      return PinLoginResult.failure(
        reason: PinLoginFailureReason.userNotFound,
        message: 'Akun pengguna tidak ditemukan.',
      );
    }
    if (!user.isActive) {
      return PinLoginResult.failure(
        reason: PinLoginFailureReason.userInactive,
        message: 'Akun ini telah dinonaktifkan oleh Master.',
      );
    }

    final now = _nowUtc();
    final lockedUntilRaw = user.lockedUntil;
    if (lockedUntilRaw != null && lockedUntilRaw.isNotEmpty) {
      final lockedUntil = DateTime.tryParse(lockedUntilRaw)?.toUtc();
      if (lockedUntil != null && now.isBefore(lockedUntil)) {
        final remainingSeconds =
            (lockedUntil.difference(now).inMilliseconds / 1000).ceil();
        return PinLoginResult.failure(
          reason: PinLoginFailureReason.lockedOut,
          remainingAttempts: 0,
          remainingLockoutSeconds: remainingSeconds,
          lockedUntil: lockedUntil,
          message:
              'Terlalu banyak percobaan salah. Coba lagi dalam $remainingSeconds detik.',
        );
      }
    }

    if (!isValidPinFormat(pin)) {
      return PinLoginResult.failure(
        reason: PinLoginFailureReason.invalidPinFormat,
        remainingAttempts:
            NataConstants.maxFailedPinAttempts -
            (user.failedAttempts % NataConstants.maxFailedPinAttempts),
        message: 'PIN harus terdiri dari 4 digit angka.',
      );
    }

    final isMatch = PinHasher.verifyPin(pin, user.pinSalt, user.pinHash);
    final nowIso = now.toIso8601String();

    if (isMatch) {
      final deviceId = await _db.authDao.getOrCreateDeviceId();
      await _db.authDao.recordSuccessfulLogin(
        userId: user.userId,
        deviceId: deviceId,
        loginAtIso: nowIso,
      );
      final updatedUser = (await _db.authDao.getUserById(user.userId))!;
      final store = await (_db.select(
        _db.stores,
      )..where((t) => t.storeId.equals(user.storeId))).getSingle();
      return PinLoginResult.success(user: updatedUser, store: store);
    }

    // Jika sebelumnya sudah lewat masa lockout, mulai hitungan dari 0 lagi.
    final bool lockoutExpired =
        lockedUntilRaw != null &&
        lockedUntilRaw.isNotEmpty &&
        DateTime.tryParse(lockedUntilRaw)?.toUtc().isBefore(now) == true;
    final previousAttempts = lockoutExpired ? 0 : user.failedAttempts;
    final nextAttempts = previousAttempts + 1;

    if (nextAttempts >= NataConstants.maxFailedPinAttempts) {
      final lockedUntil = now.add(NataConstants.pinLockoutDuration);
      await _db.authDao.recordFailedPinAttempt(
        userId: user.userId,
        failedAttempts: nextAttempts,
        lockedUntilIso: lockedUntil.toIso8601String(),
        updatedAtIso: nowIso,
      );
      final seconds = NataConstants.pinLockoutDuration.inSeconds;
      return PinLoginResult.failure(
        reason: PinLoginFailureReason.lockedOut,
        remainingAttempts: 0,
        remainingLockoutSeconds: seconds,
        lockedUntil: lockedUntil,
        message:
            'PIN salah ${NataConstants.maxFailedPinAttempts}x berturut-turut. Input dikunci $seconds detik.',
      );
    }

    await _db.authDao.recordFailedPinAttempt(
      userId: user.userId,
      failedAttempts: nextAttempts,
      lockedUntilIso: null,
      updatedAtIso: nowIso,
    );
    final remaining = NataConstants.maxFailedPinAttempts - nextAttempts;
    return PinLoginResult.failure(
      reason: PinLoginFailureReason.wrongPin,
      remainingAttempts: remaining,
      message:
          'PIN salah. Sisa percobaan: $remaining dari ${NataConstants.maxFailedPinAttempts}.',
    );
  }

  /// Membaca pertanyaan pemulihan lokal yang tersimpan di perangkat.
  Future<String?> getRecoveryQuestion() {
    return _db.authDao.getSetting(LocalSettingKeys.recoveryQuestion);
  }

  /// Reset PIN Master offline menggunakan jawaban pertanyaan pemulihan lokal.
  Future<bool> resetMasterPinWithRecovery({
    required String storeId,
    required String recoveryAnswer,
    required String newPin,
  }) async {
    if (!isValidPinFormat(newPin)) {
      throw ArgumentError('PIN baru wajib tepat 4 digit angka.');
    }

    final expectedHash = await _db.authDao.getSetting(
      LocalSettingKeys.recoveryAnswerHash,
    );
    final salt = await _db.authDao.getSetting(
      LocalSettingKeys.recoveryAnswerSalt,
    );
    if (expectedHash == null || salt == null) return false;

    final normalizedAnswer = recoveryAnswer.trim().toLowerCase();
    if (!PinHasher.verifyPin(normalizedAnswer, salt, expectedHash)) {
      return false;
    }

    final masters = await _db.authDao.getUsersForStore(
      storeId,
      role: UserRole.master,
      onlyActive: true,
    );
    if (masters.isEmpty) return false;

    final newSalt = PinHasher.generateSalt();
    await _db.authDao.updateUserPin(
      userId: masters.first.userId,
      pinHash: PinHasher.hashPin(newPin, newSalt),
      pinSalt: newSalt,
      updatedAtIso: _nowUtc().toIso8601String(),
    );
    return true;
  }

  /// Menambah akun Kasir baru (dilindungi RBAC: hanya `MASTER`).
  Future<User> createCashierAccount({
    required String actorRole,
    required String storeId,
    required String fullName,
    required String pin,
  }) async {
    RbacGuard.assertMasterAccess(actorRole, action: 'menambah akun Kasir');

    final cleanName = fullName.trim();
    if (cleanName.length < 2) {
      throw ArgumentError('Nama kasir minimal 2 karakter.');
    }
    if (!isValidPinFormat(pin)) {
      throw ArgumentError('PIN Kasir wajib tepat 4 digit angka.');
    }

    final deviceId = await _db.authDao.getOrCreateDeviceId();
    final salt = PinHasher.generateSalt();
    final nowIso = _nowUtc().toIso8601String();
    final userId = generateUuidV4();

    await _db
        .into(_db.users)
        .insert(
          UsersCompanion.insert(
            userId: Value(userId),
            storeId: storeId,
            fullName: cleanName,
            role: UserRole.kasir,
            pinHash: PinHasher.hashPin(pin, salt),
            pinSalt: salt,
            deviceId: Value(deviceId),
            updatedAt: Value(nowIso),
          ),
        );

    return (await _db.authDao.getUserById(userId))!;
  }

  /// Mengaktifkan / menonaktifkan akun Kasir (dilindungi RBAC: hanya `MASTER`).
  Future<void> setCashierStatus({
    required String actorRole,
    required String cashierUserId,
    required bool isActive,
  }) async {
    RbacGuard.assertMasterAccess(
      actorRole,
      action: 'mengubah status akun Kasir',
    );
    await _db.authDao.setCashierActive(
      userId: cashierUserId,
      isActive: isActive,
    );
  }
}
