import 'dart:convert';
import 'dart:io';

import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/chunked_query.dart';
import '../../../core/utils/pin_hasher.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/daos/auth_dao.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/rbac_guard.dart';

/// Pengecualian proses Ekspor / Validasi / Impor Backup Lokal JSON.
class BackupException implements Exception {
  const BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Ringkasan hasil validasi file Backup JSON sebelum konfirmasi restore.
class BackupValidationSummary {
  const BackupValidationSummary({
    required this.storeId,
    required this.storeName,
    required this.schemaVersion,
    required this.exportedAt,
    required this.userCount,
    required this.productCount,
    required this.transactionCount,
    required this.kasbonCount,
  });

  final String storeId;
  final String storeName;
  final int schemaVersion;
  final String exportedAt;
  final int userCount;
  final int productCount;
  final int transactionCount;
  final int kasbonCount;
}

/// Hasil akhir pemulihan Backup JSON lokal yang sukses.
class BackupRestoreResult {
  const BackupRestoreResult({
    required this.store,
    required this.masterUser,
    required this.summary,
  });

  final Store store;
  final User masterUser;
  final BackupValidationSummary summary;
}

/// Layanan Ekspor & Impor Backup Lokal JSON khusus Plan Free (serta cadangan Master).
///
/// Melakukan validasi keras `schema_version`, integritas tabel & akun Master,
/// serta **konfirmasi PIN Master 4 digit** sebelum menimpa database lokal dalam
/// 1 blok transaksi ACID.
class LocalBackupService {
  LocalBackupService(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  static const int minSupportedSchemaVersion = 1;

  /// Mengekspor seluruh data toko (10 tabel ERD) ke format JSON terstruktur.
  Future<String> exportBackupJson({
    required String storeId,
    required String actorRole,
  }) async {
    RbacGuard.assertMasterAccess(actorRole, action: 'mengekspor backup lokal');

    final stores = await (_db.select(
      _db.stores,
    )..where((t) => t.storeId.equals(storeId))).get();
    if (stores.isEmpty) {
      throw const BackupException('Data toko tidak ditemukan untuk di-backup.');
    }

    final users = await (_db.select(
      _db.users,
    )..where((t) => t.storeId.equals(storeId))).get();
    final products = await (_db.select(
      _db.products,
    )..where((t) => t.storeId.equals(storeId))).get();
    final productIds = products.map((p) => p.productId).toList();
    final productUnits = await fetchInChunks<String, ProductUnit>(
      productIds,
      (chunk) => (_db.select(
        _db.productUnits,
      )..where((t) => t.productId.isIn(chunk))).get(),
    );

    final transactions = await (_db.select(
      _db.transactions,
    )..where((t) => t.storeId.equals(storeId))).get();
    final trxIds = transactions.map((t) => t.trxId).toList();
    final transactionItems = await fetchInChunks<String, TransactionItem>(
      trxIds,
      (chunk) => (_db.select(
        _db.transactionItems,
      )..where((t) => t.trxId.isIn(chunk))).get(),
    );

    final kasbonRecords = await (_db.select(
      _db.kasbonRecords,
    )..where((t) => t.storeId.equals(storeId))).get();
    final kasbonPayments = await (_db.select(
      _db.kasbonPayments,
    )..where((t) => t.storeId.equals(storeId))).get();
    final stockPriceLogs = await (_db.select(
      _db.stockPriceLogs,
    )..where((t) => t.storeId.equals(storeId))).get();
    final syncQueue = await _db.select(_db.syncQueue).get();

    final payload = {
      'app': NataConstants.appName,
      'format_version': 1,
      'schema_version': _db.schemaVersion,
      'exported_at': _clock().toUtc().toIso8601String(),
      'store_id': storeId,
      'tables': {
        'stores': stores.map((r) => r.toJson()).toList(),
        'users': users.map((r) => r.toJson()).toList(),
        'products': products.map((r) => r.toJson()).toList(),
        'product_units': productUnits.map((r) => r.toJson()).toList(),
        'transactions': transactions.map((r) => r.toJson()).toList(),
        'transaction_items': transactionItems.map((r) => r.toJson()).toList(),
        'kasbon_records': kasbonRecords.map((r) => r.toJson()).toList(),
        'kasbon_payments': kasbonPayments.map((r) => r.toJson()).toList(),
        'stock_price_logs': stockPriceLogs.map((r) => r.toJson()).toList(),
        'sync_queue': syncQueue.map((r) => r.toJson()).toList(),
      },
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Memvalidasi isi JSON backup serta kompatibilitas `schema_version` sebelum impor.
  BackupValidationSummary validateBackupJson(String rawJson) {
    final decoded = _decodeAndValidateMap(rawJson);
    final schemaVersion = decoded['schema_version'] as int;
    final tables = decoded['tables'] as Map<String, dynamic>;

    final storesList = _readRowList(tables, 'stores');
    final usersList = _readRowList(tables, 'users');
    final productsList = _readRowList(tables, 'products');
    final trxsList = _readRowList(tables, 'transactions');
    final kasbonsList = _readRowList(tables, 'kasbon_records');

    if (storesList.isEmpty) {
      throw const BackupException(
        'File backup tidak valid: data toko (stores) kosong.',
      );
    }
    final hasMaster = usersList.any(
      (u) => u['role'] == UserRole.master && (u['isActive'] ?? true) == true,
    );
    if (!hasMaster) {
      throw const BackupException(
        'File backup tidak valid: tidak ditemukan akun Master yang aktif.',
      );
    }

    final primaryStore = storesList.first;
    return BackupValidationSummary(
      storeId: primaryStore['storeId']?.toString() ?? '',
      storeName: primaryStore['storeName']?.toString() ?? 'Toko NATA',
      schemaVersion: schemaVersion,
      exportedAt: decoded['exported_at']?.toString() ?? '',
      userCount: usersList.length,
      productCount: productsList.length,
      transactionCount: trxsList.length,
      kasbonCount: kasbonsList.length,
    );
  }

  /// Mengimpor Backup JSON lokal setelah validasi `schema_version` & **konfirmasi PIN Master**.
  Future<BackupRestoreResult> restoreBackupJson({
    required String rawJson,
    required String actorUserId,
    required String actorRole,
    required String masterPin,
  }) async {
    RbacGuard.assertMasterAccess(actorRole, action: 'mengimpor backup lokal');

    if (!AuthRepository.isValidPinFormat(masterPin)) {
      throw const BackupException('PIN Master wajib tepat 4 digit angka.');
    }

    final activeMaster = await _db.authDao.getUserById(actorUserId);
    if (activeMaster == null || activeMaster.role != UserRole.master) {
      throw const BackupException('Akun Master aktif tidak ditemukan.');
    }
    if (!PinHasher.verifyPin(
      masterPin,
      activeMaster.pinSalt,
      activeMaster.pinHash,
    )) {
      throw const BackupException(
        'Konfirmasi gagal: PIN Master yang dimasukkan salah.',
      );
    }

    final summary = validateBackupJson(rawJson);
    final decoded = _decodeAndValidateMap(rawJson);
    final tables = decoded['tables'] as Map<String, dynamic>;

    final storeRows = _readRowList(
      tables,
      'stores',
    ).map((m) => Store.fromJson(m)).toList();
    final userRows = _readRowList(
      tables,
      'users',
    ).map((m) => User.fromJson(m)).toList();
    final productRows = _readRowList(
      tables,
      'products',
    ).map((m) => Product.fromJson(m)).toList();
    final unitRows = _readRowList(
      tables,
      'product_units',
    ).map((m) => ProductUnit.fromJson(m)).toList();
    final trxRows = _readRowList(
      tables,
      'transactions',
    ).map((m) => PosTransaction.fromJson(m)).toList();
    final itemRows = _readRowList(
      tables,
      'transaction_items',
    ).map((m) => TransactionItem.fromJson(m)).toList();
    final kasbonRows = _readRowList(tables, 'kasbon_records').map((m) {
      // Kompatibilitas mundur backup schema v2 (tanpa customerAddress) -> v3
      final normalized = Map<String, dynamic>.from(m);
      normalized.putIfAbsent('customerAddress', () => null);
      return KasbonRecord.fromJson(normalized);
    }).toList();
    final paymentRows = _readRowList(
      tables,
      'kasbon_payments',
    ).map((m) => KasbonPayment.fromJson(m)).toList();
    final logRows = _readRowList(
      tables,
      'stock_price_logs',
    ).map((m) => StockPriceLog.fromJson(m)).toList();
    final queueRows = _readRowList(
      tables,
      'sync_queue',
    ).map((m) => SyncQueueEntry.fromJson(m)).toList();

    await _db.transaction(() async {
      // Hapus data lama dalam urutan child -> parent agar FK tetap valid
      await _db.delete(_db.syncQueue).go();
      await _db.delete(_db.stockPriceLogs).go();
      await _db.delete(_db.kasbonPayments).go();
      await _db.delete(_db.kasbonRecords).go();
      await _db.delete(_db.transactionItems).go();
      await _db.delete(_db.transactions).go();
      await _db.delete(_db.productUnits).go();
      await _db.delete(_db.products).go();
      await _db.delete(_db.users).go();
      await _db.delete(_db.stores).go();

      // Masukkan ulang dalam urutan parent -> child via Drift batch untuk
      // throughput tinggi pada ribuan baris (trigger FTS5 tetap aktif otomatis).
      await _db.batch((batch) {
        if (storeRows.isNotEmpty) batch.insertAll(_db.stores, storeRows);
        if (userRows.isNotEmpty) batch.insertAll(_db.users, userRows);
        if (productRows.isNotEmpty) batch.insertAll(_db.products, productRows);
        if (unitRows.isNotEmpty) batch.insertAll(_db.productUnits, unitRows);
        if (trxRows.isNotEmpty) batch.insertAll(_db.transactions, trxRows);
        if (itemRows.isNotEmpty) {
          batch.insertAll(_db.transactionItems, itemRows);
        }
        if (kasbonRows.isNotEmpty) {
          batch.insertAll(_db.kasbonRecords, kasbonRows);
        }
        if (paymentRows.isNotEmpty) {
          batch.insertAll(_db.kasbonPayments, paymentRows);
        }
        if (logRows.isNotEmpty) batch.insertAll(_db.stockPriceLogs, logRows);
        if (queueRows.isNotEmpty) batch.insertAll(_db.syncQueue, queueRows);
      });
    });

    final restoredStore = storeRows.first;
    final restoredMaster = userRows.firstWhere(
      (u) => u.role == UserRole.master && u.isActive,
    );

    return BackupRestoreResult(
      store: restoredStore,
      masterUser: restoredMaster,
      summary: summary,
    );
  }

  /// Menghapus seluruh data toko lokal (termasuk data demo) dalam 1 transaksi ACID
  /// setelah **konfirmasi PIN Master 4 digit**, sehingga perangkat kembali ke
  /// layar Setup Toko baru tanpa perlu uninstall aplikasi.
  Future<void> resetLocalStore({
    required String actorUserId,
    required String actorRole,
    required String masterPin,
  }) async {
    RbacGuard.assertMasterAccess(actorRole, action: 'mereset data toko lokal');

    if (!AuthRepository.isValidPinFormat(masterPin)) {
      throw const BackupException('PIN Master wajib tepat 4 digit angka.');
    }

    final activeMaster = await _db.authDao.getUserById(actorUserId);
    if (activeMaster == null || activeMaster.role != UserRole.master) {
      throw const BackupException('Akun Master aktif tidak ditemukan.');
    }
    if (!PinHasher.verifyPin(
      masterPin,
      activeMaster.pinSalt,
      activeMaster.pinHash,
    )) {
      throw const BackupException(
        'Konfirmasi gagal: PIN Master yang dimasukkan salah.',
      );
    }

    await _db.transaction(() async {
      await _db.delete(_db.syncQueue).go();
      await _db.delete(_db.stockPriceLogs).go();
      await _db.delete(_db.kasbonPayments).go();
      await _db.delete(_db.kasbonRecords).go();
      await _db.delete(_db.transactionItems).go();
      await _db.delete(_db.transactions).go();
      await _db.delete(_db.productUnits).go();
      await _db.delete(_db.products).go();
      await _db.delete(_db.users).go();
      await _db.delete(_db.stores).go();
      await (_db.delete(_db.localSettings)..where(
            (t) => t.settingKey.isIn(const [
              LocalSettingKeys.recoveryQuestion,
              LocalSettingKeys.recoveryAnswerHash,
              LocalSettingKeys.recoveryAnswerSalt,
              LocalSettingKeys.receiptShowLogo,
              LocalSettingKeys.lastSyncAt,
              LocalSettingKeys.onboardingTourSeenMaster,
              LocalSettingKeys.onboardingTourSeenKasir,
            ]),
          ))
          .go();
    });
  }

  /// Menyimpan file `.json` backup ke direktori sementara dan membagikannya via Share Sheet.
  Future<String> saveAndShareBackupJson({
    required String storeName,
    required String jsonContent,
  }) async {
    final now = _clock().toLocal();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
    final cleanStore = storeName
        .replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_')
        .trim();
    final fileName = 'NATA_Backup_${cleanStore}_$stamp.json';
    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName',
    );
    await file.writeAsString(jsonContent, flush: true);

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/json')],
        subject: 'Backup Lokal NATA POS — $storeName',
        text: 'File cadangan data lokal JSON untuk $storeName.',
      ),
    );
    return file.path;
  }

  Map<String, dynamic> _decodeAndValidateMap(String rawJson) {
    dynamic parsed;
    try {
      parsed = jsonDecode(rawJson);
    } catch (_) {
      throw const BackupException(
        'File backup tidak valid: format JSON rusak atau tidak dapat dibaca.',
      );
    }

    if (parsed is! Map<String, dynamic>) {
      throw const BackupException(
        'File backup tidak valid: struktur akar JSON harus berupa objek.',
      );
    }

    final schemaVersion = parsed['schema_version'];
    if (schemaVersion is! int) {
      throw const BackupException(
        'File backup tidak valid: field schema_version tidak ditemukan.',
      );
    }
    if (schemaVersion < minSupportedSchemaVersion ||
        schemaVersion > _db.schemaVersion) {
      throw BackupException(
        'Versi skema backup (v$schemaVersion) tidak kompatibel dengan versi aplikasi saat ini (v${_db.schemaVersion}).',
      );
    }

    final tables = parsed['tables'];
    if (tables is! Map<String, dynamic>) {
      throw const BackupException(
        'File backup tidak valid: objek tables tidak ditemukan.',
      );
    }

    return parsed;
  }

  List<Map<String, dynamic>> _readRowList(
    Map<String, dynamic> tables,
    String key,
  ) {
    final value = tables[key];
    if (value == null) return const [];
    if (value is! List) {
      throw BackupException(
        'File backup tidak valid: tabel "$key" harus berupa daftar (array).',
      );
    }
    return value.map((item) {
      if (item is! Map<String, dynamic>) {
        throw BackupException(
          'File backup tidak valid: baris pada tabel "$key" rusak.',
        );
      }
      return item;
    }).toList();
  }
}
