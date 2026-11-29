import '../../../core/constants/app_constants.dart';

/// Pengatur jeda anti-dobel-scan (**FR-05 / TC-02**):
/// - Barcode yang sama dalam jeda `< 1,2 detik` diabaikan agar item tidak
///   terhitung ganda saat kamera tetap menyala.
/// - Barcode berbeda langsung diterima tanpa menunggu 1,2 detik agar kasir
///   bisa memindai barang berikutnya secepat mungkin.
class BarcodeDebouncer {
  BarcodeDebouncer({
    this.debounceDuration = NataConstants.barcodeScanDebounce,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Duration debounceDuration;
  final DateTime Function() _clock;

  String? _lastBarcode;
  DateTime? _lastAcceptedAt;

  bool shouldAccept(String rawBarcode) {
    final normalized = rawBarcode.trim();
    if (normalized.isEmpty) return false;

    final now = _clock();
    if (_lastBarcode == normalized && _lastAcceptedAt != null) {
      if (now.difference(_lastAcceptedAt!) < debounceDuration) {
        return false;
      }
    }

    _lastBarcode = normalized;
    _lastAcceptedAt = now;
    return true;
  }

  void reset() {
    _lastBarcode = null;
    _lastAcceptedAt = null;
  }
}
