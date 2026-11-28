/// Helper pemformatan nominal Rupiah berbasis `int` (dilarang `double`).
///
/// Format standar NATA POS: `Rp68.000`, `Rp0`, `-Rp15.000`.
String formatRupiah(
  int amount, {
  bool withSymbol = true,
  bool showSign = false,
}) {
  final isNegative = amount < 0;
  final digits = amount.abs().toString();
  final buffer = StringBuffer();

  for (var i = 0; i < digits.length; i++) {
    final remaining = digits.length - i;
    if (i > 0 && remaining % 3 == 0) {
      buffer.write('.');
    }
    buffer.write(digits[i]);
  }

  final sign = isNegative ? '-' : (showSign && amount > 0 ? '+' : '');
  final prefix = withSymbol ? 'Rp' : '';
  return '$sign$prefix$buffer';
}

/// Mengonversi input teks nominal Rupiah (misal `Rp 15.000`) menjadi `int`.
/// Mengembalikan `null` jika tidak mengandung digit yang valid.
int? parseRupiah(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return null;
  final isNegative = trimmed.startsWith('-');
  final digitsOnly = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
  if (digitsOnly.isEmpty) return null;
  final parsed = int.tryParse(digitsOnly);
  if (parsed == null) return null;
  return isNegative ? -parsed : parsed;
}

/// Menghasilkan nomor struk anti-bentrok lintas perangkat:
/// `NATA-[device_code]-[YYMMDD]-[4digit]`, contoh `NATA-D1-261125-0001`.
String generateInvoiceNo({
  required String deviceCode,
  required DateTime date,
  required int sequence,
}) {
  if (sequence < 1) {
    throw ArgumentError.value(sequence, 'sequence', 'Urutan minimal 1');
  }
  final cleanCode = deviceCode.trim().toUpperCase();
  final yy = (date.year % 100).toString().padLeft(2, '0');
  final mm = date.month.toString().padLeft(2, '0');
  final dd = date.day.toString().padLeft(2, '0');
  final seq = sequence.toString().padLeft(4, '0');
  return 'NATA-$cleanCode-$yy$mm$dd-$seq';
}
