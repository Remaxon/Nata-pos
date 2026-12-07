import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

import '../../../core/constants/app_constants.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/daos/auth_dao.dart';

/// Informasi perangkat Bluetooth yang sudah dipasangkan (paired) di Android.
class PairedBluetoothDevice {
  const PairedBluetoothDevice({
    required this.name,
    required this.macAddress,
  });

  final String name;
  final String macAddress;
}

/// Hasil operasi koneksi atau Test Print Bluetooth.
class BluetoothOperationResult {
  const BluetoothOperationResult.success(this.message) : isSuccess = true;
  const BluetoothOperationResult.failure(this.message) : isSuccess = false;

  final bool isSuccess;
  final String message;
}

/// Abstraksi pairing & koneksi printer thermal Bluetooth agar mudah diuji tanpa hardware.
abstract interface class BluetoothManagerAdapter {
  Future<bool> isBluetoothEnabled();
  Future<bool> isPermissionGranted();
  Future<bool> requestBluetoothPermission();
  Future<bool> openAppSettings();
  Future<List<PairedBluetoothDevice>> getPairedDevices();
  Future<bool> connect(String macAddress);
  Future<bool> disconnect();
  Future<bool> isConnected();
  Future<bool> writeBytes(List<int> bytes);
}

/// Implementasi default memakai `print_bluetooth_thermal` & channel izin Android 12+.
class ThermalBluetoothManagerAdapter implements BluetoothManagerAdapter {
  const ThermalBluetoothManagerAdapter();

  static const MethodChannel _permChannel = MethodChannel(
    'com.nata.nata_pos/bluetooth_permissions',
  );

  @override
  Future<bool> isBluetoothEnabled() => PrintBluetoothThermal.bluetoothEnabled;

  @override
  Future<bool> isPermissionGranted() =>
      PrintBluetoothThermal.isPermissionBluetoothGranted;

  @override
  Future<bool> requestBluetoothPermission() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final granted =
            await _permChannel.invokeMethod<bool>('requestPermissions');
        if (granted == true) return true;
      } on MissingPluginException {
        // Fallback ke pengecekan status plugin
      } on PlatformException {
        // Fallback ke pengecekan status plugin
      }
    }
    return isPermissionGranted();
  }

  @override
  Future<bool> openAppSettings() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final opened =
            await _permChannel.invokeMethod<bool>('openAppSettings');
        return opened == true;
      } on MissingPluginException {
        return false;
      } on PlatformException {
        return false;
      }
    }
    return false;
  }

  @override
  Future<List<PairedBluetoothDevice>> getPairedDevices() async {
    final devices = await PrintBluetoothThermal.pairedBluetooths;
    return devices
        .map(
          (d) => PairedBluetoothDevice(
            name: d.name.trim().isEmpty ? 'Perangkat Bluetooth' : d.name,
            macAddress: d.macAdress,
          ),
        )
        .toList();
  }

  @override
  Future<bool> connect(String macAddress) =>
      PrintBluetoothThermal.connect(macPrinterAddress: macAddress);

  @override
  Future<bool> disconnect() => PrintBluetoothThermal.disconnect;

  @override
  Future<bool> isConnected() => PrintBluetoothThermal.connectionStatus;

  @override
  Future<bool> writeBytes(List<int> bytes) =>
      PrintBluetoothThermal.writeBytes(bytes);
}

/// Layanan pairing Bluetooth Scanner/Printer, penyimpanan printer pilihan,
/// pratinjau lebar struk (58mm 32 kolom / 80mm 48 kolom), dan Test Print ESC/POS.
class BluetoothDeviceService {
  BluetoothDeviceService(
    this._db, {
    BluetoothManagerAdapter? adapter,
    this.timeout = const Duration(seconds: 6),
  }) : _adapter = adapter ?? const ThermalBluetoothManagerAdapter();

  final AppDatabase _db;
  final BluetoothManagerAdapter _adapter;
  final Duration timeout;

  Future<bool> isBluetoothEnabled() async {
    try {
      return await _adapter.isBluetoothEnabled().timeout(timeout);
    } catch (_) {
      return false;
    }
  }

  Future<bool> isPermissionGranted() async {
    try {
      return await _adapter.isPermissionGranted().timeout(timeout);
    } catch (_) {
      return false;
    }
  }

  /// Meminta izin runtime `BLUETOOTH_CONNECT` & `BLUETOOTH_SCAN` pada Android 12+.
  Future<bool> requestBluetoothPermission() async {
    try {
      return await _adapter.requestBluetoothPermission();
    } catch (_) {
      return false;
    }
  }

  /// Membuka halaman Pengaturan Aplikasi Android bila izin Bluetooth ditolak permanen.
  Future<bool> openAppSettings() async {
    try {
      return await _adapter.openAppSettings();
    } catch (_) {
      return false;
    }
  }

  /// Mencoba menghubungkan ulang ke printer yang terakhir disimpan.
  Future<BluetoothOperationResult> reconnectSavedPrinter() async {
    final saved = await getSavedPrinter();
    if (saved == null) {
      return const BluetoothOperationResult.failure(
        'Belum ada printer yang tersimpan. Pilih printer dari daftar di bawah.',
      );
    }
    return connectAndSave(saved);
  }

  Future<bool> isConnected() async {
    try {
      return await _adapter.isConnected().timeout(timeout);
    } catch (_) {
      return false;
    }
  }

  Future<List<PairedBluetoothDevice>> getPairedDevices() async {
    try {
      return await _adapter.getPairedDevices().timeout(timeout);
    } catch (_) {
      return const [];
    }
  }

  Future<PairedBluetoothDevice?> getSavedPrinter() async {
    final mac = await _db.authDao.getSetting(LocalSettingKeys.printerMac);
    if (mac == null || mac.trim().isEmpty) return null;
    final name =
        await _db.authDao.getSetting(LocalSettingKeys.printerName) ?? 'Printer';
    return PairedBluetoothDevice(name: name, macAddress: mac);
  }

  Future<BluetoothOperationResult> connectAndSave(
    PairedBluetoothDevice device,
  ) async {
    try {
      final enabled = await _adapter.isBluetoothEnabled().timeout(timeout);
      if (!enabled) {
        return const BluetoothOperationResult.failure(
          'Bluetooth HP mati. Nyalakan Bluetooth lalu coba lagi.',
        );
      }

      final connected =
          await _adapter.connect(device.macAddress).timeout(timeout);
      if (!connected) {
        return BluetoothOperationResult.failure(
          'Gagal menghubungkan ke ${device.name} (${device.macAddress}). Pastikan printer menyala.',
        );
      }

      await _db.authDao.setSetting(LocalSettingKeys.printerName, device.name);
      await _db.authDao
          .setSetting(LocalSettingKeys.printerMac, device.macAddress);
      return BluetoothOperationResult.success(
        'Terhubung ke ${device.name} (${device.macAddress}).',
      );
    } on TimeoutException {
      return BluetoothOperationResult.failure(
        'Koneksi ke ${device.name} timeout. Periksa jarak & daya printer.',
      );
    } catch (e) {
      return BluetoothOperationResult.failure(
        'Gagal terhubung ke printer: $e',
      );
    }
  }

  Future<BluetoothOperationResult> disconnect() async {
    try {
      await _adapter.disconnect().timeout(timeout);
      return const BluetoothOperationResult.success(
        'Koneksi printer Bluetooth diputuskan.',
      );
    } catch (e) {
      return BluetoothOperationResult.failure('Gagal memutuskan printer: $e');
    }
  }

  /// Mencetak struk uji coba ESC/POS sesuai pengaturan kertas toko (58mm / 80mm).
  Future<BluetoothOperationResult> sendTestPrint({
    required Store store,
    required bool showLogo,
  }) async {
    try {
      final enabled = await _adapter.isBluetoothEnabled().timeout(timeout);
      if (!enabled) {
        return const BluetoothOperationResult.failure(
          'Bluetooth mati. Aktifkan Bluetooth terlebih dahulu.',
        );
      }
      var connected = await _adapter.isConnected().timeout(timeout);
      if (!connected) {
        final saved = await getSavedPrinter();
        if (saved != null) {
          connected =
              await _adapter.connect(saved.macAddress).timeout(timeout);
        }
      }
      if (!connected) {
        return const BluetoothOperationResult.failure(
          'Belum ada printer Bluetooth yang terhubung. Pilih perangkat lalu tekan Hubungkan.',
        );
      }

      final bytes = buildTestPrintEscPosBytes(
        storeName: store.storeName,
        address: store.address,
        header: store.receiptHeader,
        footer: store.receiptFooter,
        paperSize: store.paperSize,
        showLogo: showLogo,
      );

      final ok = await _adapter.writeBytes(bytes).timeout(timeout);
      if (!ok) {
        return const BluetoothOperationResult.failure(
          'Printer tidak merespons saat Test Print. Cek kertas & baterai printer.',
        );
      }

      return BluetoothOperationResult.success(
        'Test Print (${store.paperSize}mm) berhasil dikirim ke printer!',
      );
    } on TimeoutException {
      return const BluetoothOperationResult.failure(
        'Test Print timeout. Pastikan printer menyala & berada di dekat HP.',
      );
    } catch (e) {
      return BluetoothOperationResult.failure('Test Print gagal: $e');
    }
  }

  /// Menghasilkan daftar baris teks pratinjau struk thermal 58mm (32 kolom)
  /// atau 80mm (48 kolom) untuk Live Preview & Test Print.
  static List<String> buildReceiptPreviewLines({
    required String storeName,
    required String address,
    required String header,
    required String footer,
    required int paperSize,
    required bool showLogo,
  }) {
    final width = paperSize == NataConstants.paperSize80mm ? 48 : 32;
    final divider = '-' * width;
    final resolvedHeader =
        header.trim().isNotEmpty ? header.trim() : storeName.toUpperCase();
    final resolvedFooter = footer.trim().isNotEmpty
        ? footer.trim()
        : 'Terima kasih telah berbelanja!';

    String center(String text) {
      final clean = _sanitize(text);
      if (clean.length >= width) return clean.substring(0, width);
      final padLeft = (width - clean.length) ~/ 2;
      return '${' ' * padLeft}$clean';
    }

    String lr(String left, String right) {
      final l = _sanitize(left);
      final r = _sanitize(right);
      final gap = width - l.length - r.length;
      if (gap >= 1) return '$l${' ' * gap}$r';
      final maxLeft = width - r.length - 1;
      if (maxLeft <= 0) return r;
      return '${l.substring(0, maxLeft)} $r';
    }

    return [
      if (showLogo) center('[ LOGO TOKO ]'),
      center(resolvedHeader),
      if (address.trim().isNotEmpty) center(address.trim()),
      divider,
      'No   : NATA-D1-261129-0001',
      'Kasir: Master (Test Print)',
      divider,
      lr('Beras Pandan 5kg (1x)', '68.000'),
      lr('Kopi Kapal Api (2x)', '25.000'),
      divider,
      lr('TOTAL', 'Rp93.000'),
      lr('Tunai', '100.000'),
      lr('Kembali', '7.000'),
      divider,
      center(resolvedFooter),
      center('Format ${paperSize}mm ($width kolom)'),
    ];
  }

  /// Menghasilkan byte ESC/POS untuk Test Print printer thermal 58mm / 80mm.
  static List<int> buildTestPrintEscPosBytes({
    required String storeName,
    required String address,
    required String header,
    required String footer,
    required int paperSize,
    required bool showLogo,
  }) {
    final lines = buildReceiptPreviewLines(
      storeName: storeName,
      address: address,
      header: header,
      footer: footer,
      paperSize: paperSize,
      showLogo: showLogo,
    );

    final bytes = <int>[0x1B, 0x40]; // ESC @ initialize
    for (final line in lines) {
      bytes.addAll(latin1.encode(_sanitize(line)));
      bytes.add(0x0A);
    }
    bytes.addAll([0x0A, 0x0A, 0x0A, 0x1D, 0x56, 0x42, 0x00]); // feed & cut
    return bytes;
  }

  static String _sanitize(String input) {
    return input
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll('·', '.')
        .replaceAll(RegExp(r'[^\x20-\x7E]'), '');
  }
}
