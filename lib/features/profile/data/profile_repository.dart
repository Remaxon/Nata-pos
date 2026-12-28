import 'package:drift/drift.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/chunked_query.dart';
import '../../../core/utils/pin_hasher.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/daos/auth_dao.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/rbac_guard.dart';

/// Pengecualian validasi aksi pada modul Profil Master.
class ProfileActionException implements Exception {
  const ProfileActionException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Ringkasan keterkaitan riwayat akun Kasir di database lokal sebelum penghapusan.
class CashierHistorySummary {
  const CashierHistorySummary({
    required this.transactionCount,
    required this.kasbonPaymentCount,
    required this.auditLogCount,
  });

  final int transactionCount;
  final int kasbonPaymentCount;
  final int auditLogCount;

  int get totalCount => transactionCount + kasbonPaymentCount + auditLogCount;

  bool get hasHistory => totalCount > 0;
}

/// Satu entri log audit stok & harga (`stock_price_logs`) lengkap dengan nama produk & aktor.
class ActivityLogEntry {
  const ActivityLogEntry({
    required this.log,
    required this.productName,
    required this.baseUnit,
    required this.actorName,
  });

  final StockPriceLog log;
  final String productName;
  final String baseUnit;
  final String actorName;
}

/// Repository Eksklusif Role Master untuk Profil Toko, PIN Master, Template Struk,
/// Manajemen Kasir (edit/nonaktif tanpa hapus riwayat), dan Log Aktivitas.
class ProfileRepository {
  ProfileRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  DateTime _nowUtc() => _clock().toUtc();

  /// Memperbarui profil toko (nama, alamat, telepon, logo lokal, QRIS lokal, ambang stok).
  Future<Store> updateStoreProfile({
    required String storeId,
    required String actorRole,
    required String storeName,
    required String address,
    required String phone,
    String? logoPath,
    bool clearLogo = false,
    String? qrisImagePath,
    bool clearQris = false,
    int? minStockDefault,
  }) async {
    RbacGuard.assertMasterAccess(actorRole, action: 'mengubah profil toko');

    final cleanName = storeName.trim();
    if (cleanName.length < 2) {
      throw const ProfileActionException('Nama toko minimal 2 karakter.');
    }
    if (minStockDefault != null && minStockDefault < 0) {
      throw const ProfileActionException(
        'Ambang batas stok menipis tidak boleh negatif.',
      );
    }

    final existing = await (_db.select(
      _db.stores,
    )..where((t) => t.storeId.equals(storeId))).getSingleOrNull();
    if (existing == null) {
      throw const ProfileActionException('Data toko tidak ditemukan.');
    }

    final resolvedLogo = clearLogo ? null : (logoPath ?? existing.logoPath);
    final resolvedQris = clearQris
        ? null
        : (qrisImagePath ?? existing.qrisImagePath);
    final nowIso = _nowUtc().toIso8601String();

    await (_db.update(
      _db.stores,
    )..where((t) => t.storeId.equals(storeId))).write(
      StoresCompanion(
        storeName: Value(cleanName),
        address: Value(address.trim()),
        phone: Value(phone.trim()),
        logoPath: Value(resolvedLogo),
        qrisImagePath: Value(resolvedQris),
        minStockDefault: Value(minStockDefault ?? existing.minStockDefault),
        updatedAt: Value(nowIso),
      ),
    );

    return (_db.select(
      _db.stores,
    )..where((t) => t.storeId.equals(storeId))).getSingle();
  }

  /// Mengubah PIN Master 4 digit setelah memverifikasi PIN Master saat ini.
  Future<void> changeMasterPin({
    required String actorUserId,
    required String actorRole,
    required String currentPin,
    required String newPin,
  }) async {
    RbacGuard.assertMasterAccess(actorRole, action: 'mengubah PIN Master');

    if (!AuthRepository.isValidPinFormat(currentPin)) {
      throw const ProfileActionException('PIN saat ini wajib 4 digit angka.');
    }
    if (!AuthRepository.isValidPinFormat(newPin)) {
      throw const ProfileActionException('PIN baru wajib 4 digit angka.');
    }

    final master = await _db.authDao.getUserById(actorUserId);
    if (master == null || master.role != UserRole.master) {
      throw const ProfileActionException('Akun Master tidak ditemukan.');
    }

    if (!PinHasher.verifyPin(currentPin, master.pinSalt, master.pinHash)) {
      throw const ProfileActionException('PIN Master saat ini tidak cocok.');
    }

    final newSalt = PinHasher.generateSalt();
    await _db.authDao.updateUserPin(
      userId: master.userId,
      pinHash: PinHasher.hashPin(newPin, newSalt),
      pinSalt: newSalt,
      updatedAtIso: _nowUtc().toIso8601String(),
    );
  }

  /// Memperbarui pengaturan Template Struk Thermal (58mm/80mm, header, footer, toggle logo).
  Future<Store> updateReceiptTemplate({
    required String storeId,
    required String actorRole,
    required int paperSize,
    required String receiptHeader,
    required String receiptFooter,
    required bool showLogoOnReceipt,
  }) async {
    RbacGuard.assertMasterAccess(actorRole, action: 'mengubah template struk');

    if (paperSize != NataConstants.paperSize58mm &&
        paperSize != NataConstants.paperSize80mm) {
      throw const ProfileActionException(
        'Ukuran kertas thermal hanya mendukung 58mm atau 80mm.',
      );
    }

    final nowIso = _nowUtc().toIso8601String();
    await (_db.update(
      _db.stores,
    )..where((t) => t.storeId.equals(storeId))).write(
      StoresCompanion(
        paperSize: Value(paperSize),
        receiptHeader: Value(receiptHeader.trim()),
        receiptFooter: Value(
          receiptFooter.trim().isEmpty
              ? 'Terima kasih telah berbelanja!'
              : receiptFooter.trim(),
        ),
        updatedAt: Value(nowIso),
      ),
    );

    await _db.authDao.setSetting(
      LocalSettingKeys.receiptShowLogo,
      showLogoOnReceipt ? '1' : '0',
    );

    return (_db.select(
      _db.stores,
    )..where((t) => t.storeId.equals(storeId))).getSingle();
  }

  /// Membaca preferensi toggle Tampilkan Logo Toko pada struk thermal.
  Future<bool> getShowLogoOnReceipt() async {
    final raw = await _db.authDao.getSetting(LocalSettingKeys.receiptShowLogo);
    return raw == '1';
  }

  /// Mengedit nama, PIN (opsional), atau status aktif akun Kasir tanpa pernah
  /// menghapus record pengguna maupun riwayat transaksinya.
  Future<User> updateCashierAccount({
    required String actorRole,
    required String cashierUserId,
    required String fullName,
    String? newPin,
    bool? isActive,
  }) async {
    RbacGuard.assertMasterAccess(actorRole, action: 'mengubah akun Kasir');

    final existing = await _db.authDao.getUserById(cashierUserId);
    if (existing == null || existing.role != UserRole.kasir) {
      throw const ProfileActionException('Akun Kasir tidak ditemukan.');
    }

    final cleanName = fullName.trim();
    if (cleanName.length < 2) {
      throw const ProfileActionException('Nama kasir minimal 2 karakter.');
    }

    final cleanPin = newPin?.trim();
    if (cleanPin != null &&
        cleanPin.isNotEmpty &&
        !AuthRepository.isValidPinFormat(cleanPin)) {
      throw const ProfileActionException(
        'PIN Kasir baru wajib tepat 4 digit angka.',
      );
    }

    final nowIso = _nowUtc().toIso8601String();
    String? nextHash;
    String? nextSalt;
    if (cleanPin != null && cleanPin.isNotEmpty) {
      nextSalt = PinHasher.generateSalt();
      nextHash = PinHasher.hashPin(cleanPin, nextSalt);
    }

    await (_db.update(_db.users)..where(
          (t) => t.userId.equals(cashierUserId) & t.role.equals(UserRole.kasir),
        ))
        .write(
          UsersCompanion(
            fullName: Value(cleanName),
            isActive: Value(isActive ?? existing.isActive),
            pinHash: nextHash != null ? Value(nextHash) : const Value.absent(),
            pinSalt: nextSalt != null ? Value(nextSalt) : const Value.absent(),
            failedAttempts: nextHash != null
                ? const Value(0)
                : const Value.absent(),
            lockedUntil: nextHash != null
                ? const Value(null)
                : const Value.absent(),
            updatedAt: Value(nowIso),
          ),
        );

    return (await _db.authDao.getUserById(cashierUserId))!;
  }

  /// Menghitung jumlah riwayat transaksi, cicilan kasbon, dan log audit milik kasir.
  Future<CashierHistorySummary> getCashierHistorySummary({
    required String actorRole,
    required String cashierUserId,
  }) async {
    RbacGuard.assertMasterAccess(actorRole, action: 'memeriksa riwayat Kasir');

    final trxs =
        await (_db.select(_db.transactions)..where(
              (t) =>
                  t.cashierId.equals(cashierUserId) |
                  t.voidByUserId.equals(cashierUserId),
            ))
            .get();
    final payments = await (_db.select(
      _db.kasbonPayments,
    )..where((t) => t.receivedByUserId.equals(cashierUserId))).get();
    final logs = await (_db.select(
      _db.stockPriceLogs,
    )..where((t) => t.actorUserId.equals(cashierUserId))).get();

    return CashierHistorySummary(
      transactionCount: trxs.length,
      kasbonPaymentCount: payments.length,
      auditLogCount: logs.length,
    );
  }

  /// Menghapus akun Kasir secara permanen (eksklusif Role Master) **hanya jika**
  /// belum memiliki riwayat transaksi, cicilan kasbon, atau log audit agar
  /// integritas Foreign Key & laporan laba historis tetap utuh 100%.
  Future<void> deleteCashierAccount({
    required String actorRole,
    required String cashierUserId,
  }) async {
    RbacGuard.assertMasterAccess(actorRole, action: 'menghapus akun Kasir');

    final existing = await _db.authDao.getUserById(cashierUserId);
    if (existing == null || existing.role != UserRole.kasir) {
      throw const ProfileActionException(
        'Akun Kasir tidak ditemukan atau bukan akun Kasir.',
      );
    }

    final summary = await getCashierHistorySummary(
      actorRole: actorRole,
      cashierUserId: cashierUserId,
    );
    if (summary.hasHistory) {
      throw ProfileActionException(
        'Akun kasir "${existing.fullName}" sudah memiliki riwayat '
        '(${summary.transactionCount} transaksi, '
        '${summary.kasbonPaymentCount} cicilan kasbon, '
        '${summary.auditLogCount} log audit) sehingga tidak dapat dihapus permanen. '
        'Gunakan opsi Nonaktifkan agar laporan & riwayat tetap utuh.',
      );
    }

    await (_db.delete(_db.users)..where(
          (t) => t.userId.equals(cashierUserId) & t.role.equals(UserRole.kasir),
        ))
        .go();
  }

  /// Mengambil daftar Log Aktivitas stok & harga (`stock_price_logs`) milik toko.
  Future<List<ActivityLogEntry>> getActivityLogs({
    required String storeId,
    required String actorRole,
    String? actionType,
    int limit = 150,
  }) async {
    RbacGuard.assertMasterAccess(actorRole, action: 'melihat log aktivitas');

    final query = _db.select(_db.stockPriceLogs)
      ..where((t) {
        final byStore = t.storeId.equals(storeId);
        if (actionType != null && actionType.isNotEmpty) {
          return byStore & t.actionType.equals(actionType);
        }
        return byStore;
      })
      ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
      ..limit(limit);

    final logs = await query.get();
    if (logs.isEmpty) return const [];

    final productIds = logs.map((l) => l.productId).toSet().toList();
    final products = await fetchInChunks<String, Product>(
      productIds,
      (chunk) => (_db.select(
        _db.products,
      )..where((t) => t.productId.isIn(chunk))).get(),
    );
    final productById = {for (final p in products) p.productId: p};

    final users = await (_db.select(
      _db.users,
    )..where((t) => t.storeId.equals(storeId))).get();
    final userNameById = {for (final u in users) u.userId: u.fullName};

    return logs.map((log) {
      final prod = productById[log.productId];
      return ActivityLogEntry(
        log: log,
        productName: prod?.name ?? 'Produk',
        baseUnit: prod?.baseUnit ?? 'Pcs',
        actorName: userNameById[log.actorUserId] ?? log.actorRole,
      );
    }).toList();
  }
}
