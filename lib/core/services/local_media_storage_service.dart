import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// Jenis aset gambar lokal toko yang dikelola di direktori permanen aplikasi.
enum StoreImageKind {
  logo('logo'),
  qris('qris');

  const StoreImageKind(this.prefix);
  final String prefix;
}

/// Layanan penyimpanan gambar permanen (Logo Toko & QRIS Statis) di bawah
/// `getApplicationDocumentsDirectory()/nata_media/` agar file tidak pernah
/// terhapus oleh pembersihan cache sistem Android (`FilePicker` temp cache).
class LocalMediaStorageService {
  LocalMediaStorageService({
    Future<Directory> Function()? documentsDirectoryProvider,
    DateTime Function()? clock,
  })  : _documentsDirectoryProvider =
            documentsDirectoryProvider ?? getApplicationDocumentsDirectory,
        _clock = clock ?? DateTime.now;

  static const String managedFolderName = 'nata_media';
  static const Set<String> _allowedExtensions = {
    '.png',
    '.jpg',
    '.jpeg',
    '.webp',
  };

  final Future<Directory> Function() _documentsDirectoryProvider;
  final DateTime Function() _clock;

  /// Menyalin gambar yang dipilih pengguna (dari path cache `FilePicker` atau
  /// raw bytes) ke direktori permanen aplikasi dan mengembalikan path barunya.
  ///
  /// Jika [sourcePath] sudah berada di dalam direktori permanen toko ini dan
  /// file-nya ada, path tersebut dikembalikan langsung tanpa menduplikasi file.
  Future<String> persistStoreImage({
    required String storeId,
    required StoreImageKind kind,
    String? sourcePath,
    Uint8List? bytes,
    String? originalFileName,
  }) async {
    final docsDir = await _documentsDirectoryProvider();
    final safeStoreSegment =
        storeId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final targetDir = Directory(
      '${docsDir.path}${Platform.pathSeparator}$managedFolderName'
      '${Platform.pathSeparator}$safeStoreSegment',
    );
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }

    final cleanSource = sourcePath?.trim();
    if (cleanSource != null && cleanSource.isNotEmpty) {
      final srcFile = File(cleanSource);
      if (await srcFile.exists()) {
        final normalizedTargetPrefix =
            '${targetDir.path}${Platform.pathSeparator}';
        if (srcFile.path.startsWith(normalizedTargetPrefix)) {
          return srcFile.path;
        }
        final ext = _extractExtension(originalFileName ?? srcFile.path);
        final destFile = File(
          '${targetDir.path}${Platform.pathSeparator}'
          '${kind.prefix}_${_clock().toUtc().millisecondsSinceEpoch}$ext',
        );
        await srcFile.copy(destFile.path);
        return destFile.path;
      }
    }

    if (bytes != null && bytes.isNotEmpty) {
      final ext = _extractExtension(originalFileName ?? '');
      final destFile = File(
        '${targetDir.path}${Platform.pathSeparator}'
        '${kind.prefix}_${_clock().toUtc().millisecondsSinceEpoch}$ext',
      );
      await destFile.writeAsBytes(bytes, flush: true);
      return destFile.path;
    }

    throw const FileSystemException(
      'File gambar sumber tidak ditemukan atau tidak dapat dibaca.',
    );
  }

  /// Menghapus file lama yang dikelola di `nata_media` apabila sudah diganti
  /// atau dihapus pengguna (tidak pernah menyentuh file luar/galeri pengguna).
  Future<void> deleteManagedImageIfUnused(
    String? oldPath, {
    String? keepPath,
  }) async {
    final cleanOld = oldPath?.trim();
    if (cleanOld == null || cleanOld.isEmpty) return;
    if (cleanOld == keepPath?.trim()) return;

    try {
      final docsDir = await _documentsDirectoryProvider();
      final managedRoot =
          '${docsDir.path}${Platform.pathSeparator}$managedFolderName'
          '${Platform.pathSeparator}';
      if (!cleanOld.startsWith(managedRoot)) {
        return;
      }
      final file = File(cleanOld);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Jangan menggagalkan penyimpanan profil bila pembersihan file lama gagal.
    }
  }

  static String _extractExtension(String nameOrPath) {
    final dotIdx = nameOrPath.lastIndexOf('.');
    if (dotIdx < 0 || dotIdx == nameOrPath.length - 1) return '.png';
    final candidate = nameOrPath.substring(dotIdx).toLowerCase();
    return _allowedExtensions.contains(candidate) ? candidate : '.png';
  }
}
