import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_constants.dart';
import '../../../data/local/app_database.dart';

/// Status validasi per baris pada pratinjau Import Barang Massal.
enum BulkImportRowStatus { valid, duplicate, invalid }

/// Satu baris produk valid hasil parsing file `.xlsx` / `.csv` yang siap disimpan.
class BulkImportProductDraft {
  const BulkImportProductDraft({
    required this.rowNumber,
    required this.name,
    required this.costPrice,
    required this.sellPrice,
    required this.stockQty,
    required this.baseUnit,
    required this.category,
    this.barcode,
    required this.minStock,
    this.expiredDate,
  });

  final int rowNumber;
  final String name;
  final int costPrice;
  final int sellPrice;
  final int stockQty;
  final String baseUnit;
  final String category;
  final String? barcode;
  final int minStock;
  final String? expiredDate;
}

/// Representasi 1 baris pada layar pratinjau impor (valid, duplikat, atau error).
class BulkImportPreviewRow {
  const BulkImportPreviewRow({
    required this.rowNumber,
    required this.rawName,
    required this.rawBarcode,
    required this.status,
    required this.message,
    this.draft,
  });

  final int rowNumber;
  final String rawName;
  final String? rawBarcode;
  final BulkImportRowStatus status;
  final String message;
  final BulkImportProductDraft? draft;
}

/// Hasil parsing & validasi lengkap satu file Excel/CSV sebelum disimpan ke DB.
class BulkImportParseResult {
  const BulkImportParseResult({
    required this.fileName,
    required this.rows,
    this.fatalError,
  });

  final String fileName;
  final List<BulkImportPreviewRow> rows;
  final String? fatalError;

  List<BulkImportPreviewRow> get validRows =>
      rows.where((r) => r.status == BulkImportRowStatus.valid).toList();

  List<BulkImportPreviewRow> get duplicateRows =>
      rows.where((r) => r.status == BulkImportRowStatus.duplicate).toList();

  List<BulkImportPreviewRow> get invalidRows =>
      rows.where((r) => r.status == BulkImportRowStatus.invalid).toList();

  List<BulkImportProductDraft> get validDrafts => validRows
      .map((r) => r.draft)
      .whereType<BulkImportProductDraft>()
      .toList();

  int get totalRows => rows.length;
  int get validCount => validRows.length;
  int get duplicateCount => duplicateRows.length;
  int get invalidCount => invalidRows.length;
}

/// Layanan murni untuk membuat Template Excel resmi NATA POS dan mem-parsing
/// file `.xlsx` / `.csv` dengan validasi per baris & deteksi duplikat ketat.
class BulkProductImportService {
  static const String templateSheetName = 'Data_Barang';
  static const String templateFileName = 'Template_Import_Barang_NATA.xlsx';

  static const List<String> templateHeaders = [
    'Nama*',
    'Harga Beli*',
    'Harga Jual*',
    'Stok Awal*',
    'Satuan Dasar',
    'Kategori',
    'Barcode',
    'Min. Stok',
    'Expired (YYYY-MM-DD)',
  ];

  /// Membuat bytes file Template Excel `.xlsx` siap pakai (100% offline).
  static Uint8List buildTemplateExcelBytes({
    int defaultMinStock = NataConstants.defaultMinStock,
  }) {
    final excel = Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet();
    if (defaultSheet != null && defaultSheet != templateSheetName) {
      excel.rename(defaultSheet, templateSheetName);
    }

    final sheet = excel[templateSheetName];
    sheet.appendRow(templateHeaders.map(TextCellValue.new).toList());

    // 2 baris contoh produk UMKM agar pemilik warung langsung paham formatnya
    sheet.appendRow([
      TextCellValue('Minyak Goreng 1L'),
      IntCellValue(15500),
      IntCellValue(18000),
      IntCellValue(24),
      TextCellValue('Pouch'),
      TextCellValue('Sembako'),
      TextCellValue('8990001000011'),
      IntCellValue(defaultMinStock),
      TextCellValue('2027-06-30'),
    ]);
    sheet.appendRow([
      TextCellValue('Teh Gelas 200ml'),
      IntCellValue(900),
      IntCellValue(1500),
      IntCellValue(48),
      TextCellValue('Cup'),
      TextCellValue('Minuman'),
      TextCellValue(''),
      IntCellValue(10),
      TextCellValue(''),
    ]);

    final encoded = excel.save();
    return Uint8List.fromList(encoded ?? const <int>[]);
  }

  /// Menyimpan template ke folder sementara dan membagikannya lewat Share Sheet.
  static Future<String> shareTemplateExcel({
    int defaultMinStock = NataConstants.defaultMinStock,
  }) async {
    final bytes = buildTemplateExcelBytes(defaultMinStock: defaultMinStock);
    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}$templateFileName',
    );
    await file.writeAsBytes(bytes, flush: true);

    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile(
            file.path,
            mimeType:
                'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          ),
        ],
        subject: 'Template Import Barang Massal — NATA POS',
        text:
            'Isi daftar barang pada sheet Data_Barang (kolom bertanda * wajib diisi), lalu impor kembali ke NATA POS.',
      ),
    );
    return file.path;
  }

  /// Mem-parsing file `.xlsx` atau `.csv` menjadi pratinjau tervalidasi.
  ///
  /// Aturan duplikat (sesuai desain terkunci):
  /// - Barcode aktif yang sudah ada di DB atau muncul di baris valid sebelumnya -> `duplicate` (dilewati).
  /// - Nama produk (case-insensitive, trim spasi berlebih) yang sudah ada di DB atau muncul sebelumnya -> `duplicate` (dilewati).
  static BulkImportParseResult parseBytes({
    required Uint8List bytes,
    required String fileName,
    required List<Product> existingActiveProducts,
    int defaultMinStock = NataConstants.defaultMinStock,
  }) {
    final lowerName = fileName.toLowerCase();
    final List<List<String>> rawTable;

    try {
      if (lowerName.endsWith('.csv')) {
        rawTable = _decodeCsvTable(bytes);
      } else if (lowerName.endsWith('.xlsx')) {
        rawTable = _decodeExcelTable(bytes);
      } else {
        return BulkImportParseResult(
          fileName: fileName,
          rows: const [],
          fatalError:
              'Format file tidak didukung. Pilih file Excel (.xlsx) atau CSV (.csv).',
        );
      }
    } catch (e) {
      return BulkImportParseResult(
        fileName: fileName,
        rows: const [],
        fatalError:
            'File tidak dapat dibaca. Pastikan file .xlsx / .csv tidak rusak atau terproteksi kata sandi ($e).',
      );
    }

    if (rawTable.isEmpty) {
      return BulkImportParseResult(
        fileName: fileName,
        rows: const [],
        fatalError: 'File kosong. Gunakan Template Excel resmi NATA POS.',
      );
    }

    // Cari baris header pertama yang tidak kosong
    int headerIndex = -1;
    for (var i = 0; i < rawTable.length; i++) {
      if (rawTable[i].any((cell) => cell.trim().isNotEmpty)) {
        headerIndex = i;
        break;
      }
    }
    if (headerIndex == -1) {
      return BulkImportParseResult(
        fileName: fileName,
        rows: const [],
        fatalError: 'File tidak memiliki baris header maupun data barang.',
      );
    }

    final headerMap = _resolveHeaderColumns(rawTable[headerIndex]);
    final missingRequired = <String>[];
    if (headerMap['name'] == null) missingRequired.add('Nama');
    if (headerMap['costPrice'] == null) missingRequired.add('Harga Beli');
    if (headerMap['sellPrice'] == null) missingRequired.add('Harga Jual');
    if (headerMap['stockQty'] == null) missingRequired.add('Stok Awal');

    if (missingRequired.isNotEmpty) {
      return BulkImportParseResult(
        fileName: fileName,
        rows: const [],
        fatalError:
            'Kolom wajib tidak ditemukan di baris judul: ${missingRequired.join(', ')}. Unduh Template Excel NATA untuk memastikan format header sesuai.',
      );
    }

    // Indeks duplikat dari produk aktif yang sudah ada di toko
    final existingNames = <String, String>{};
    final existingBarcodes = <String, String>{};
    for (final p in existingActiveProducts) {
      if (p.isArchived) continue;
      existingNames[_normalizeName(p.name)] = p.name;
      final bc = p.barcode?.trim();
      if (bc != null && bc.isNotEmpty) {
        existingBarcodes[bc] = p.name;
      }
    }

    // Indeks duplikat internal di dalam file yang sedang diimpor
    final seenFileNames = <String, int>{};
    final seenFileBarcodes = <String, int>{};

    final previewRows = <BulkImportPreviewRow>[];
    for (var i = headerIndex + 1; i < rawTable.length; i++) {
      final row = rawTable[i];
      if (row.every((c) => c.trim().isEmpty)) {
        continue; // Abaikan baris kosong sepenuhnya
      }

      final excelRowNum = i + 1; // 1-indexed mengikuti nomor baris Excel
      String cellAt(String key) {
        final colIdx = headerMap[key];
        if (colIdx == null || colIdx < 0 || colIdx >= row.length) return '';
        return row[colIdx].trim();
      }

      final rawName = _collapseSpaces(cellAt('name'));
      final rawCost = cellAt('costPrice');
      final rawSell = cellAt('sellPrice');
      final rawStock = cellAt('stockQty');
      final rawUnit = _collapseSpaces(cellAt('baseUnit'));
      final rawCategory = _collapseSpaces(cellAt('category'));
      final rawBarcode = cellAt('barcode');
      final rawMinStock = cellAt('minStock');
      final rawExpired = cellAt('expiredDate');

      final cleanBarcode = rawBarcode.isEmpty ? null : rawBarcode;

      // 1. Validasi format kolom
      final errors = <String>[];
      if (rawName.length < 2) {
        errors.add('Nama minimal 2 karakter');
      }

      final costPrice = _parseNonNegativeInt(rawCost);
      if (costPrice == null) {
        errors.add('Harga Beli harus angka bulat >= 0');
      }

      final sellPrice = _parseNonNegativeInt(rawSell);
      if (sellPrice == null) {
        errors.add('Harga Jual harus angka bulat >= 0');
      }

      final stockQty = _parseNonNegativeInt(rawStock);
      if (stockQty == null) {
        errors.add('Stok Awal harus angka bulat >= 0');
      }

      int minStock = defaultMinStock;
      if (rawMinStock.isNotEmpty) {
        final parsedMin = _parseNonNegativeInt(rawMinStock);
        if (parsedMin == null) {
          errors.add('Min. Stok harus angka bulat >= 0');
        } else {
          minStock = parsedMin;
        }
      }

      String? normalizedExpired;
      if (rawExpired.isNotEmpty) {
        normalizedExpired = _normalizeExpiredDate(rawExpired);
        if (normalizedExpired == null) {
          errors.add('Expired harus format YYYY-MM-DD');
        }
      }

      if (errors.isNotEmpty) {
        previewRows.add(
          BulkImportPreviewRow(
            rowNumber: excelRowNum,
            rawName: rawName.isEmpty ? '(Tanpa Nama)' : rawName,
            rawBarcode: cleanBarcode,
            status: BulkImportRowStatus.invalid,
            message: errors.join('; '),
          ),
        );
        continue;
      }

      // 2. Cek duplikasi terhadap DB & antar-baris dalam file
      final normalizedName = _normalizeName(rawName);
      if (cleanBarcode != null && existingBarcodes.containsKey(cleanBarcode)) {
        previewRows.add(
          BulkImportPreviewRow(
            rowNumber: excelRowNum,
            rawName: rawName,
            rawBarcode: cleanBarcode,
            status: BulkImportRowStatus.duplicate,
            message:
                'Barcode "$cleanBarcode" sudah dipakai oleh "${existingBarcodes[cleanBarcode]}"',
          ),
        );
        continue;
      }
      if (existingNames.containsKey(normalizedName)) {
        previewRows.add(
          BulkImportPreviewRow(
            rowNumber: excelRowNum,
            rawName: rawName,
            rawBarcode: cleanBarcode,
            status: BulkImportRowStatus.duplicate,
            message:
                'Nama barang sudah terdaftar ("${existingNames[normalizedName]}")',
          ),
        );
        continue;
      }
      if (cleanBarcode != null && seenFileBarcodes.containsKey(cleanBarcode)) {
        previewRows.add(
          BulkImportPreviewRow(
            rowNumber: excelRowNum,
            rawName: rawName,
            rawBarcode: cleanBarcode,
            status: BulkImportRowStatus.duplicate,
            message:
                'Barcode "$cleanBarcode" duplikat dengan baris #${seenFileBarcodes[cleanBarcode]} di file ini',
          ),
        );
        continue;
      }
      if (seenFileNames.containsKey(normalizedName)) {
        previewRows.add(
          BulkImportPreviewRow(
            rowNumber: excelRowNum,
            rawName: rawName,
            rawBarcode: cleanBarcode,
            status: BulkImportRowStatus.duplicate,
            message:
                'Nama barang duplikat dengan baris #${seenFileNames[normalizedName]} di file ini',
          ),
        );
        continue;
      }

      seenFileNames[normalizedName] = excelRowNum;
      if (cleanBarcode != null) {
        seenFileBarcodes[cleanBarcode] = excelRowNum;
      }

      final draft = BulkImportProductDraft(
        rowNumber: excelRowNum,
        name: rawName,
        costPrice: costPrice!,
        sellPrice: sellPrice!,
        stockQty: stockQty!,
        baseUnit: rawUnit.isEmpty ? 'Pcs' : rawUnit,
        category: rawCategory.isEmpty ? 'Umum' : rawCategory,
        barcode: cleanBarcode,
        minStock: minStock,
        expiredDate: normalizedExpired,
      );

      previewRows.add(
        BulkImportPreviewRow(
          rowNumber: excelRowNum,
          rawName: rawName,
          rawBarcode: cleanBarcode,
          status: BulkImportRowStatus.valid,
          message: 'Siap diimpor',
          draft: draft,
        ),
      );
    }

    if (previewRows.isEmpty) {
      return BulkImportParseResult(
        fileName: fileName,
        rows: const [],
        fatalError:
            'Tidak ada baris data produk di bawah judul kolom. Tambahkan minimal 1 barang lalu pilih ulang file.',
      );
    }

    return BulkImportParseResult(fileName: fileName, rows: previewRows);
  }

  static List<List<String>> _decodeExcelTable(Uint8List bytes) {
    final excel = Excel.decodeBytes(bytes);
    if (excel.tables.isEmpty) return const [];

    Sheet? targetSheet = excel.tables[templateSheetName];
    if (targetSheet == null || targetSheet.rows.isEmpty) {
      for (final sheet in excel.tables.values) {
        if (sheet.rows.isNotEmpty) {
          targetSheet = sheet;
          break;
        }
      }
    }
    if (targetSheet == null) return const [];

    return targetSheet.rows
        .map((row) => row.map(_cellValueToString).toList())
        .toList();
  }

  static String _cellValueToString(Data? cell) {
    final value = cell?.value;
    if (value == null) return '';
    return switch (value) {
      TextCellValue(:final value) => value.toString(),
      IntCellValue(:final value) => value.toString(),
      DoubleCellValue(:final value) =>
        value == value.truncateToDouble()
            ? value.toInt().toString()
            : value.toString(),
      BoolCellValue(:final value) => value ? 'true' : 'false',
      DateCellValue(:final year, :final month, :final day) =>
        '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}',
      DateTimeCellValue(:final year, :final month, :final day) =>
        '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}',
      _ => value.toString(),
    };
  }

  static List<List<String>> _decodeCsvTable(Uint8List bytes) {
    var content = utf8.decode(bytes, allowMalformed: true);
    // Hapus UTF-8 BOM bila ada
    if (content.startsWith('\uFEFF')) {
      content = content.substring(1);
    }
    final normalized = content
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final lines = normalized.split('\n');
    final firstNonEmpty = lines.firstWhere(
      (l) => l.trim().isNotEmpty,
      orElse: () => '',
    );
    if (firstNonEmpty.isEmpty) return const [];

    // Deteksi pemisah: Excel regional Indonesia sering memakai titik koma (;)
    final commaCount = ','.allMatches(firstNonEmpty).length;
    final semiCount = ';'.allMatches(firstNonEmpty).length;
    final delimiter = semiCount > commaCount ? ';' : ',';

    final rows = <List<String>>[];
    for (final line in lines) {
      if (line.trim().isEmpty) continue;
      rows.add(_splitCsvLine(line, delimiter));
    }
    return rows;
  }

  static List<String> _splitCsvLine(String line, String delimiter) {
    final result = <String>[];
    final buf = StringBuffer();
    var inQuotes = false;
    final delimUnit = delimiter.codeUnitAt(0);

    for (var i = 0; i < line.length; i++) {
      final ch = line.codeUnitAt(i);
      if (ch == 34) {
        // Double quote (")
        if (inQuotes && i + 1 < line.length && line.codeUnitAt(i + 1) == 34) {
          buf.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch == delimUnit && !inQuotes) {
        result.add(buf.toString());
        buf.clear();
      } else {
        buf.writeCharCode(ch);
      }
    }
    result.add(buf.toString());
    return result;
  }

  static Map<String, int> _resolveHeaderColumns(List<String> headerRow) {
    final map = <String, int>{};
    for (var i = 0; i < headerRow.length; i++) {
      final h = headerRow[i]
          .toLowerCase()
          .replaceAll('*', '')
          .replaceAll(RegExp(r'\([^)]*\)'), '')
          .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
          .trim();
      if (h.isEmpty) continue;

      if (!map.containsKey('name') &&
          (h == 'nama' ||
              h == 'nama barang' ||
              h == 'nama produk' ||
              h == 'produk' ||
              h == 'barang' ||
              h == 'name')) {
        map['name'] = i;
      } else if (!map.containsKey('costPrice') &&
          (h == 'harga beli' ||
              h == 'hpp' ||
              h == 'modal' ||
              h == 'harga modal' ||
              h == 'harga beli hpp' ||
              h == 'cost price')) {
        map['costPrice'] = i;
      } else if (!map.containsKey('sellPrice') &&
          (h == 'harga jual' ||
              h == 'jual' ||
              h == 'harga' ||
              h == 'sell price')) {
        map['sellPrice'] = i;
      } else if (!map.containsKey('stockQty') &&
          (h == 'stok awal' ||
              h == 'stok' ||
              h == 'stock' ||
              h == 'jumlah stok' ||
              h == 'qty')) {
        map['stockQty'] = i;
      } else if (!map.containsKey('baseUnit') &&
          (h == 'satuan dasar' ||
              h == 'satuan' ||
              h == 'unit' ||
              h == 'base unit')) {
        map['baseUnit'] = i;
      } else if (!map.containsKey('category') &&
          (h == 'kategori' || h == 'category')) {
        map['category'] = i;
      } else if (!map.containsKey('barcode') &&
          (h == 'barcode' || h == 'kode barcode' || h == 'sku')) {
        map['barcode'] = i;
      } else if (!map.containsKey('minStock') &&
          (h == 'min stok' ||
              h == 'stok minimal' ||
              h == 'minimal stok' ||
              h == 'min stock')) {
        map['minStock'] = i;
      } else if (!map.containsKey('expiredDate') &&
          (h == 'expired' ||
              h == 'tanggal expired' ||
              h == 'kedaluwarsa' ||
              h == 'exp' ||
              h == 'expired date')) {
        map['expiredDate'] = i;
      }
    }
    return map;
  }

  /// Parsing angka Rupiah/stok bulat non-negatif yang toleran format ribuan
  /// (`15.000`, `15,000`, `Rp 15.000`, `15000.0`). Menolak negatif & pecahan.
  static int? _parseNonNegativeInt(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return null;
    if (s.startsWith('-')) return null;

    // Hilangkan prefix mata uang (Rp / IDR) dan spasi
    s = s.replaceAll(RegExp(r'^(rp\.?|idr)\s*', caseSensitive: false), '');
    s = s.replaceAll(' ', '');
    if (s.isEmpty) return null;

    // Angka polos
    final direct = int.tryParse(s);
    if (direct != null) return direct >= 0 ? direct : null;

    // Format ribuan bertitik (15.000 / 1.250.000) atau berkoma (15,000)
    // WAJIB dicek SEBELUM desimal nol agar "15.000" dibaca 15000, bukan 15.
    if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(s)) {
      return int.tryParse(s.replaceAll('.', ''));
    }
    if (RegExp(r'^\d{1,3}(,\d{3})+$').hasMatch(s)) {
      return int.tryParse(s.replaceAll(',', ''));
    }

    // Format ribuan + desimal nol di belakang (mis. 15.000,00 atau 15,000.00)
    final idWithDecimals = RegExp(r'^(\d{1,3}(?:\.\d{3})+),0+$').firstMatch(s);
    if (idWithDecimals != null) {
      return int.tryParse(idWithDecimals.group(1)!.replaceAll('.', ''));
    }
    final enWithDecimals = RegExp(r'^(\d{1,3}(?:,\d{3})+)\.0+$').firstMatch(s);
    if (enWithDecimals != null) {
      return int.tryParse(enWithDecimals.group(1)!.replaceAll(',', ''));
    }

    // Format desimal bulat dari Excel (mis. "15000.0" atau "15000.00")
    final zeroDecimalMatch = RegExp(r'^(\d+)[.,]0{1,2}$').firstMatch(s);
    if (zeroDecimalMatch != null) {
      return int.tryParse(zeroDecimalMatch.group(1)!);
    }

    return null;
  }

  static String? _normalizeExpiredDate(String raw) {
    final s = raw.trim();
    final isoMatch = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
    if (isoMatch != null) {
      final y = int.parse(isoMatch.group(1)!);
      final m = int.parse(isoMatch.group(2)!);
      final d = int.parse(isoMatch.group(3)!);
      final dt = DateTime.tryParse(
        '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}',
      );
      if (dt != null && dt.year == y && dt.month == m && dt.day == d) {
        return '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
      }
      return null;
    }

    // Format umum Indonesia DD/MM/YYYY atau DD-MM-YYYY
    final dmyMatch = RegExp(r'^(\d{1,2})[/-](\d{1,2})[/-](\d{4})$').firstMatch(s);
    if (dmyMatch != null) {
      final d = int.parse(dmyMatch.group(1)!);
      final m = int.parse(dmyMatch.group(2)!);
      final y = int.parse(dmyMatch.group(3)!);
      final candidate =
          '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
      final dt = DateTime.tryParse(candidate);
      if (dt != null && dt.year == y && dt.month == m && dt.day == d) {
        return candidate;
      }
    }
    return null;
  }

  static String _collapseSpaces(String input) =>
      input.trim().replaceAll(RegExp(r'\s+'), ' ');

  static String _normalizeName(String input) =>
      _collapseSpaces(input).toLowerCase();
}
