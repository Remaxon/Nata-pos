/// Deskripsi ringkas satuan produk untuk perhitungan konversi multi-satuan.
class UnitConversionSpec {
  const UnitConversionSpec({
    required this.unitName,
    required this.conversionQty,
    required this.unitPrice,
    required this.isBase,
  });

  final String unitName;
  final int conversionQty;
  final int unitPrice;
  final bool isBase;
}

/// Utilitas murni konversi multi-satuan (Pcs / Renceng / Paket / Dus) berbasis
/// bilangan bulat (`int`) agar bebas galat floating-point.
abstract final class UnitConverter {
  /// Mengonversi jumlah penjualan pada satuan terpilih ke satuan dasar (`base_unit`).
  ///
  /// Contoh: 2 Dus (isi 12 Botol) => `2 * 12 = 24` Botol.
  static int toBaseUnits({
    required int qty,
    required int conversionQty,
  }) {
    if (qty < 1) {
      throw ArgumentError.value(qty, 'qty', 'Jumlah minimal 1');
    }
    if (conversionQty < 1) {
      throw ArgumentError.value(
        conversionQty,
        'conversionQty',
        'Faktor konversi minimal 1',
      );
    }
    return qty * conversionQty;
  }

  /// Menghitung maksimum satuan grosir yang tersedia dari stok satuan dasar.
  ///
  /// Contoh: stok 29 Botol, 1 Dus = 12 Botol => maksimal `2` Dus.
  static int maxSellableUnits({
    required int baseStockQty,
    required int conversionQty,
  }) {
    if (conversionQty < 1) {
      throw ArgumentError.value(
        conversionQty,
        'conversionQty',
        'Faktor konversi minimal 1',
      );
    }
    if (baseStockQty <= 0) return 0;
    return baseStockQty ~/ conversionQty;
  }

  /// Menghitung total HPP (modal) untuk satu satuan terpilih.
  ///
  /// Contoh: HPP 1 Botol = Rp28.000, 1 Dus = 12 Botol => HPP Dus = Rp336.000.
  static int calculateUnitHpp({
    required int baseCostPrice,
    required int conversionQty,
  }) {
    if (baseCostPrice < 0) {
      throw ArgumentError.value(
        baseCostPrice,
        'baseCostPrice',
        'HPP dasar tidak boleh negatif',
      );
    }
    if (conversionQty < 1) {
      throw ArgumentError.value(
        conversionQty,
        'conversionQty',
        'Faktor konversi minimal 1',
      );
    }
    return baseCostPrice * conversionQty;
  }

  /// Menghitung nominal hemat dibanding membeli eceran per satuan dasar.
  ///
  /// Contoh: Minyak 1 Botol Rp34.000, 1 Dus (12 Botol) Rp390.000
  /// => `(34.000 * 12) - 390.000 = 18.000`.
  static int calculateSavings({
    required int baseUnitPrice,
    required int conversionQty,
    required int unitPrice,
  }) {
    if (baseUnitPrice < 0 || unitPrice < 0 || conversionQty < 1) {
      throw ArgumentError('Parameter harga atau konversi tidak valid');
    }
    final normalTotal = baseUnitPrice * conversionQty;
    final savings = normalTotal - unitPrice;
    return savings > 0 ? savings : 0;
  }

  /// Menghitung subtotal baris transaksi dengan validasi keras diskon item:
  /// `0 <= itemDiscount <= qty * unitPrice`.
  static int calculateLineSubtotal({
    required int qty,
    required int unitPrice,
    int itemDiscount = 0,
  }) {
    if (qty < 1) {
      throw ArgumentError.value(qty, 'qty', 'Jumlah minimal 1');
    }
    if (unitPrice < 0) {
      throw ArgumentError.value(
        unitPrice,
        'unitPrice',
        'Harga satuan tidak boleh negatif',
      );
    }
    final gross = qty * unitPrice;
    if (itemDiscount < 0 || itemDiscount > gross) {
      throw RangeError.range(
        itemDiscount,
        0,
        gross,
        'itemDiscount',
        'Diskon item harus di antara 0 dan subtotal kotor ($gross)',
      );
    }
    return gross - itemDiscount;
  }

  /// Memformat tampilan stok dasar beserta ekuivalen satuan terbesarnya.
  ///
  /// Contoh:
  /// - `24 Botol` dengan satuan `Dus (12)` => `"24 Botol (2 Dus)"`
  /// - `29 Botol` dengan satuan `Dus (12)` => `"29 Botol (2 Dus 5 Botol)"`
  /// - `5 Botol` dengan satuan `Dus (12)` => `"5 Botol"`
  static String formatStockBreakdown({
    required int baseStockQty,
    required String baseUnitName,
    List<UnitConversionSpec> units = const [],
  }) {
    final baseLabel = '$baseStockQty $baseUnitName';
    if (baseStockQty <= 0 || units.isEmpty) {
      return baseLabel;
    }

    final largerUnits = units.where((u) => u.conversionQty > 1).toList()
      ..sort((a, b) => b.conversionQty.compareTo(a.conversionQty));

    if (largerUnits.isEmpty) {
      return baseLabel;
    }

    final largest = largerUnits.first;
    final fullPacks = baseStockQty ~/ largest.conversionQty;
    if (fullPacks <= 0) {
      return baseLabel;
    }

    final remainder = baseStockQty % largest.conversionQty;
    if (remainder == 0) {
      return '$baseLabel ($fullPacks ${largest.unitName})';
    }
    return '$baseLabel ($fullPacks ${largest.unitName} $remainder $baseUnitName)';
  }
}
