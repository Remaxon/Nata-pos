import 'dart:async';

import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:share_plus/share_plus.dart';

import '../data/checkout_repository.dart';
import 'receipt_formatter.dart';

/// Hasil percobaan cetak struk Bluetooth (selalu terpisah dari transaksi DB).
class PrintReceiptResult {
  const PrintReceiptResult.success() : isSuccess = true, errorMessage = null;

  const PrintReceiptResult.failure(this.errorMessage) : isSuccess = false;

  final bool isSuccess;
  final String? errorMessage;
}

/// Abstraksi printer thermal Bluetooth (memudahkan unit test TC-09 tanpa hardware).
abstract interface class BluetoothPrinterAdapter {
  Future<bool> isBluetoothEnabled();
  Future<bool> isConnected();
  Future<bool> connect(String macAddress);
  Future<bool> writeBytes(List<int> bytes);
}

/// Implementasi default memakai `print_bluetooth_thermal`.
class ThermalBluetoothPrinterAdapter implements BluetoothPrinterAdapter {
  const ThermalBluetoothPrinterAdapter();

  @override
  Future<bool> isBluetoothEnabled() => PrintBluetoothThermal.bluetoothEnabled;

  @override
  Future<bool> isConnected() => PrintBluetoothThermal.connectionStatus;

  @override
  Future<bool> connect(String macAddress) =>
      PrintBluetoothThermal.connect(macPrinterAddress: macAddress);

  @override
  Future<bool> writeBytes(List<int> bytes) =>
      PrintBluetoothThermal.writeBytes(bytes);
}

/// Abstraksi Share Intent teks nota WhatsApp (memudahkan unit test TC-09).
abstract interface class ReceiptShareAdapter {
  Future<void> shareText(String text, {String? subject});
}

/// Implementasi default memakai `SharePlus.instance.share(...)`.
class SharePlusReceiptAdapter implements ReceiptShareAdapter {
  const SharePlusReceiptAdapter();

  @override
  Future<void> shareText(String text, {String? subject}) async {
    await SharePlus.instance.share(ShareParams(text: text, subject: subject));
  }
}

/// Layanan output struk (Bluetooth Thermal & Share WhatsApp).
///
/// Sesuai aturan bisnis NATA POS & **TC-09**: kegagalan koneksi/cetak printer
/// Bluetooth tidak pernah membatalkan transaksi `COMPLETED` dan selalu
/// mengembalikan hasil aman agar UI menawarkan **Coba Lagi** atau **Kirim Nota WA**.
class ReceiptOutputService {
  ReceiptOutputService({
    BluetoothPrinterAdapter? printerAdapter,
    ReceiptShareAdapter? shareAdapter,
    this.savedPrinterMacLoader,
    this.printTimeout = const Duration(seconds: 5),
  }) : _printerAdapter =
           printerAdapter ?? const ThermalBluetoothPrinterAdapter(),
       _shareAdapter = shareAdapter ?? const SharePlusReceiptAdapter();

  final BluetoothPrinterAdapter _printerAdapter;
  final ReceiptShareAdapter _shareAdapter;
  final Future<String?> Function()? savedPrinterMacLoader;
  final Duration printTimeout;

  Future<PrintReceiptResult> printThermalReceipt(CheckoutReceipt receipt) {
    return printThermalBytes(ReceiptFormatter.buildEscPosBytes(receipt));
  }

  /// Mengirim payload ESC/POS apa pun (nota penjualan, bukti bayar kasbon, dll.)
  /// ke printer thermal Bluetooth dengan auto-reconnect printer tersimpan.
  Future<PrintReceiptResult> printThermalBytes(List<int> escPosBytes) async {
    try {
      final enabled = await _printerAdapter.isBluetoothEnabled().timeout(
        printTimeout,
      );
      if (!enabled) {
        return const PrintReceiptResult.failure(
          'Bluetooth HP dalam keadaan mati. Nyalakan Bluetooth atau kirim Nota WA.',
        );
      }

      var connected = await _printerAdapter.isConnected().timeout(printTimeout);
      if (!connected && savedPrinterMacLoader != null) {
        final savedMac = (await savedPrinterMacLoader!())?.trim();
        if (savedMac != null && savedMac.isNotEmpty) {
          connected = await _printerAdapter
              .connect(savedMac)
              .timeout(printTimeout);
        }
      }
      if (!connected) {
        return const PrintReceiptResult.failure(
          'Gagal terhubung ke printer thermal. Pastikan printer menyala & terpasang, atau kirim Nota WA.',
        );
      }

      final written = await _printerAdapter
          .writeBytes(escPosBytes)
          .timeout(printTimeout);
      if (!written) {
        return const PrintReceiptResult.failure(
          'Printer tidak merespons saat mencetak struk. Silakan coba lagi atau kirim Nota WA.',
        );
      }

      return const PrintReceiptResult.success();
    } on TimeoutException {
      return const PrintReceiptResult.failure(
        'Koneksi printer timeout (5 detik). Periksa printer atau kirim Nota WA.',
      );
    } catch (e) {
      return PrintReceiptResult.failure(
        'Gagal mencetak struk: $e. Gunakan opsi Coba Lagi atau Kirim Nota WA.',
      );
    }
  }

  Future<String> shareReceiptToWhatsApp(CheckoutReceipt receipt) async {
    final text = ReceiptFormatter.formatWhatsAppReceipt(receipt);
    await _shareAdapter.shareText(
      text,
      subject: 'Nota ${receipt.transaction.invoiceNo}',
    );
    return text;
  }
}
