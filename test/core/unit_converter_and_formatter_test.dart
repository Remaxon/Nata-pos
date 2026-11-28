import 'package:flutter_test/flutter_test.dart';
import 'package:nata_pos/core/theme/app_theme.dart';
import 'package:nata_pos/core/utils/currency_formatter.dart';
import 'package:nata_pos/core/utils/pin_hasher.dart';
import 'package:nata_pos/core/utils/unit_converter.dart';

void main() {
  group('CurrencyFormatter (INTEGER Rupiah)', () {
    test('formatRupiah formats zero, thousands, millions, and negatives', () {
      expect(formatRupiah(0), 'Rp0');
      expect(formatRupiah(500), 'Rp500');
      expect(formatRupiah(3500), 'Rp3.500');
      expect(formatRupiah(68000), 'Rp68.000');
      expect(formatRupiah(1250000), 'Rp1.250.000');
      expect(formatRupiah(-15000), '-Rp15.000');
      expect(formatRupiah(15000, withSymbol: false), '15.000');
      expect(formatRupiah(15000, showSign: true), '+Rp15.000');
    });

    test('parseRupiah extracts integer Rupiah safely', () {
      expect(parseRupiah('Rp68.000'), 68000);
      expect(parseRupiah('Rp 1.250.000'), 1250000);
      expect(parseRupiah('-Rp15.000'), -15000);
      expect(parseRupiah(''), isNull);
      expect(parseRupiah('abc'), isNull);
    });

    test('generateInvoiceNo follows NATA-[device]-[YYMMDD]-[4digit]', () {
      final invoice = generateInvoiceNo(
        deviceCode: 'd1',
        date: DateTime.utc(2026, 11, 25),
        sequence: 1,
      );
      expect(invoice, 'NATA-D1-261125-0001');

      final invoice42 = generateInvoiceNo(
        deviceCode: 'D2',
        date: DateTime.utc(2026, 1, 5),
        sequence: 42,
      );
      expect(invoice42, 'NATA-D2-260105-0042');
    });
  });

  group('PinHasher (Salted SHA-256)', () {
    test('verifies matching PIN and rejects wrong PIN or salt', () {
      final salt1 = PinHasher.generateSalt();
      final salt2 = PinHasher.generateSalt();
      final hash1 = PinHasher.hashPin('1234', salt1);
      final hash2 = PinHasher.hashPin('1234', salt2);

      expect(salt1, isNot(equals(salt2)));
      expect(hash1, isNot(equals(hash2)));
      expect(PinHasher.verifyPin('1234', salt1, hash1), isTrue);
      expect(PinHasher.verifyPin('0000', salt1, hash1), isFalse);
      expect(PinHasher.verifyPin('1234', salt2, hash1), isFalse);
    });
  });

  group('UnitConverter (Konversi Multi-Satuan)', () {
    test('toBaseUnits converts Pcs, Renceng, Paket, and Dus accurately', () {
      expect(UnitConverter.toBaseUnits(qty: 1, conversionQty: 1), 1);
      expect(UnitConverter.toBaseUnits(qty: 3, conversionQty: 5), 15);
      expect(UnitConverter.toBaseUnits(qty: 2, conversionQty: 6), 12);
      expect(UnitConverter.toBaseUnits(qty: 2, conversionQty: 12), 24);
      expect(UnitConverter.toBaseUnits(qty: 1, conversionQty: 40), 40);

      expect(
        () => UnitConverter.toBaseUnits(qty: 0, conversionQty: 1),
        throwsArgumentError,
      );
      expect(
        () => UnitConverter.toBaseUnits(qty: 1, conversionQty: 0),
        throwsArgumentError,
      );
    });

    test('maxSellableUnits computes floor division of base stock', () {
      expect(
        UnitConverter.maxSellableUnits(baseStockQty: 24, conversionQty: 12),
        2,
      );
      expect(
        UnitConverter.maxSellableUnits(baseStockQty: 29, conversionQty: 12),
        2,
      );
      expect(
        UnitConverter.maxSellableUnits(baseStockQty: 11, conversionQty: 12),
        0,
      );
      expect(
        UnitConverter.maxSellableUnits(baseStockQty: -3, conversionQty: 6),
        0,
      );
    });

    test('calculateUnitHpp & calculateSavings compute integer totals', () {
      // Minyak Goreng 2L: HPP 28.000/Botol, Ecer 34.000, Paket(6)=198.000, Dus(12)=390.000
      expect(
        UnitConverter.calculateUnitHpp(baseCostPrice: 28000, conversionQty: 12),
        336000,
      );
      expect(
        UnitConverter.calculateSavings(
          baseUnitPrice: 34000,
          conversionQty: 6,
          unitPrice: 198000,
        ),
        6000,
      );
      expect(
        UnitConverter.calculateSavings(
          baseUnitPrice: 34000,
          conversionQty: 12,
          unitPrice: 390000,
        ),
        18000,
      );
      // Tidak mengembalikan hemat negatif jika harga paket >= harga eceran
      expect(
        UnitConverter.calculateSavings(
          baseUnitPrice: 34000,
          conversionQty: 6,
          unitPrice: 210000,
        ),
        0,
      );
    });

    test('calculateLineSubtotal enforces 0 <= itemDiscount <= gross', () {
      expect(
        UnitConverter.calculateLineSubtotal(
          qty: 2,
          unitPrice: 198000,
          itemDiscount: 6000,
        ),
        390000,
      );
      // Diskon 100% (subtotal minimal Rp0) diizinkan
      expect(
        UnitConverter.calculateLineSubtotal(
          qty: 1,
          unitPrice: 10000,
          itemDiscount: 10000,
        ),
        0,
      );
      expect(
        () => UnitConverter.calculateLineSubtotal(
          qty: 1,
          unitPrice: 10000,
          itemDiscount: -1,
        ),
        throwsRangeError,
      );
      expect(
        () => UnitConverter.calculateLineSubtotal(
          qty: 1,
          unitPrice: 10000,
          itemDiscount: 10001,
        ),
        throwsRangeError,
      );
    });

    test('formatStockBreakdown formats stock with largest pack unit', () {
      const units = [
        UnitConversionSpec(
          unitName: 'Botol',
          conversionQty: 1,
          unitPrice: 34000,
          isBase: true,
        ),
        UnitConversionSpec(
          unitName: 'Paket',
          conversionQty: 6,
          unitPrice: 198000,
          isBase: false,
        ),
        UnitConversionSpec(
          unitName: 'Dus',
          conversionQty: 12,
          unitPrice: 390000,
          isBase: false,
        ),
      ];

      expect(
        UnitConverter.formatStockBreakdown(
          baseStockQty: 24,
          baseUnitName: 'Botol',
          units: units,
        ),
        '24 Botol (2 Dus)',
      );
      expect(
        UnitConverter.formatStockBreakdown(
          baseStockQty: 29,
          baseUnitName: 'Botol',
          units: units,
        ),
        '29 Botol (2 Dus 5 Botol)',
      );
      expect(
        UnitConverter.formatStockBreakdown(
          baseStockQty: 5,
          baseUnitName: 'Botol',
          units: units,
        ),
        '5 Botol',
      );
    });
  });

  group('AppTheme (Biru Solid WCAG)', () {
    test('uses solid #1D63ED primary and tabular figures for price/display', () {
      expect(NataColors.primary.toARGB32(), 0xFF1D63ED);
      expect(NataColors.primaryDark.toARGB32(), 0xFF1E40AF);
      expect(NataColors.textPrimary.toARGB32(), 0xFF0F172A);
      expect(NataTextStyles.tabularFigures, isNotEmpty);
    });
  });
}
