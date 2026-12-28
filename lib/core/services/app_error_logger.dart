import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../constants/app_constants.dart';

/// Sumber kategori error aplikasi untuk memudahkan pemilahan pelacakan bug.
enum AppErrorSource {
  flutterUi('FLUTTER_UI', 'UI / Layout'),
  platformAsync('PLATFORM_ASYNC', 'Async / Sistem'),
  appAction('APP_ACTION', 'Aksi App');

  const AppErrorSource(this.code, this.label);

  final String code;
  final String label;

  static AppErrorSource fromCode(String? raw) {
    for (final v in values) {
      if (v.code == raw) return v;
    }
    return AppErrorSource.appAction;
  }
}

/// Satu entri log error terstruktur yang disimpan secara lokal (100% offline).
class AppErrorLogEntry {
  const AppErrorLogEntry({
    required this.id,
    required this.timestampIso,
    required this.source,
    required this.message,
    required this.context,
    required this.stackTrace,
    required this.breadcrumbs,
    required this.deviceSummary,
  });

  final String id;
  final String timestampIso;
  final AppErrorSource source;
  final String message;
  final String context;
  final String stackTrace;
  final List<String> breadcrumbs;
  final String deviceSummary;

  Map<String, dynamic> toJson() => {
        'id': id,
        'timestamp_iso': timestampIso,
        'source': source.code,
        'message': message,
        'context': context,
        'stack_trace': stackTrace,
        'breadcrumbs': breadcrumbs,
        'device_summary': deviceSummary,
      };

  factory AppErrorLogEntry.fromJson(Map<String, dynamic> map) {
    final rawCrumbs = map['breadcrumbs'];
    final crumbs = rawCrumbs is List
        ? rawCrumbs.map((e) => e.toString()).toList()
        : const <String>[];
    return AppErrorLogEntry(
      id: map['id']?.toString() ?? '',
      timestampIso: map['timestamp_iso']?.toString() ?? '',
      source: AppErrorSource.fromCode(map['source']?.toString()),
      message: map['message']?.toString() ?? 'Unknown error',
      context: map['context']?.toString() ?? '',
      stackTrace: map['stack_trace']?.toString() ?? '',
      breadcrumbs: crumbs,
      deviceSummary: map['device_summary']?.toString() ?? '',
    );
  }
}

/// Layanan perekam log error aplikasi NATA POS (100% offline, tanpa layanan pihak ketiga).
///
/// Menangkap otomatis:
/// 1. Seluruh error UI/Widget/Layout (`FlutterError.onError`).
/// 2. Seluruh uncaught async/platform error (`PlatformDispatcher.instance.onError`).
/// 3. Error bisnis/aksi yang dicatat manual lewat [recordError].
///
/// Menyimpan maksimal [maxEntries] log terbaru ke file JSONL lokal agar tetap
/// tersedia setelah aplikasi ditutup/restart dan mudah disalin atau dibagikan.
class AppErrorLogger {
  AppErrorLogger._({
    File? storageFile,
    DateTime Function()? clock,
    this.maxEntries = 200,
    this.maxBreadcrumbs = 10,
  })  : _customStorageFile = storageFile,
        _clock = clock ?? DateTime.now;

  /// Instance singleton global untuk dipakai sejak `main()`.
  static final AppErrorLogger instance = AppErrorLogger._();

  /// Constructor khusus unit test dengan file penyimpanan & clock terisolasi.
  factory AppErrorLogger.forTesting({
    File? storageFile,
    DateTime Function()? clock,
    int maxEntries = 200,
    int maxBreadcrumbs = 10,
  }) {
    return AppErrorLogger._(
      storageFile: storageFile,
      clock: clock,
      maxEntries: maxEntries,
      maxBreadcrumbs: maxBreadcrumbs,
    );
  }

  final File? _customStorageFile;
  final DateTime Function() _clock;
  final int maxEntries;
  final int maxBreadcrumbs;

  final ValueNotifier<List<AppErrorLogEntry>> entriesListenable =
      ValueNotifier<List<AppErrorLogEntry>>(const <AppErrorLogEntry>[]);

  final List<String> _breadcrumbs = <String>[];
  Future<void>? _persistActive;
  bool _persistPending = false;
  bool _initialized = false;
  bool _handlersInstalled = false;
  bool _isRecording = false;
  int _seq = 0;

  List<AppErrorLogEntry> get entries => entriesListenable.value;

  List<String> get recentBreadcrumbs => List<String>.unmodifiable(_breadcrumbs);

  bool get isHandlersInstalled => _handlersInstalled;

  File? _resolveStorageFile() {
    if (_customStorageFile != null) return _customStorageFile;
    if (kIsWeb) return null;
    try {
      return File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}nata_pos_error_logs.jsonl',
      );
    } catch (_) {
      return null;
    }
  }

  /// Memuat log error yang tersimpan dari sesi sebelumnya.
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    final file = _resolveStorageFile();
    if (file == null) return;

    try {
      if (!await file.exists()) return;
      final lines = await file.readAsLines();
      final loaded = <AppErrorLogEntry>[];
      for (final line in lines) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        try {
          final decoded = jsonDecode(trimmed);
          if (decoded is Map<String, dynamic>) {
            loaded.add(AppErrorLogEntry.fromJson(decoded));
          }
        } catch (_) {
          // Lewati baris rusak tanpa mengganggu log lain.
        }
      }
      // Simpan urutan terbaru di atas (batas maxEntries).
      final ordered = loaded.reversed.take(maxEntries).toList();
      entriesListenable.value = List<AppErrorLogEntry>.unmodifiable(ordered);
    } catch (_) {
      // Jangan sampai inisialisasi logger membatalkan startup aplikasi.
    }
  }

  /// Memasang global error handler Flutter & PlatformDispatcher.
  void installGlobalHandlers({bool presentInDebug = true}) {
    if (_handlersInstalled) return;
    _handlersInstalled = true;

    FlutterError.onError = (FlutterErrorDetails details) {
      final ctxParts = <String>[
        if (details.library != null && details.library!.trim().isNotEmpty)
          details.library!.trim(),
        if (details.context != null) details.context!.toDescription(),
      ];
      recordError(
        error: details.exceptionAsString(),
        stackTrace: details.stack,
        source: AppErrorSource.flutterUi,
        context: ctxParts.isEmpty ? 'Flutter Widget/Render' : ctxParts.join(' · '),
      );
      if (kDebugMode && presentInDebug) {
        FlutterError.presentError(details);
      }
    };

    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      recordError(
        error: error,
        stackTrace: stack,
        source: AppErrorSource.platformAsync,
        context: 'Uncaught Async / Platform',
      );
      // Di debug tetap kembalikan false agar konsol menampilkan error asli;
      // di release kembalikan true agar error async yang bisa pulih tidak crash.
      return !kDebugMode;
    };
  }

  /// Mencatat jejak navigasi/aksi terakhir agar mudah merekonstruksi langkah bug.
  void recordBreadcrumb(String label) {
    final clean = label.trim();
    if (clean.isEmpty) return;

    final now = _clock().toLocal();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final ss = now.second.toString().padLeft(2, '0');
    final stamped = '[$hh:$mm:$ss] $clean';

    _breadcrumbs.add(stamped);
    if (_breadcrumbs.length > maxBreadcrumbs) {
      _breadcrumbs.removeRange(0, _breadcrumbs.length - maxBreadcrumbs);
    }
  }

  /// Mencatat satu entri error baru ke memori + file JSONL lokal secara aman.
  AppErrorLogEntry? recordError({
    required Object error,
    StackTrace? stackTrace,
    AppErrorSource source = AppErrorSource.appAction,
    String? context,
  }) {
    // Cegah rekursi tak terbatas jika error terjadi saat logger sedang menulis.
    if (_isRecording) return null;
    _isRecording = true;

    try {
      final nowUtc = _clock().toUtc();
      _seq++;
      final id = '${nowUtc.millisecondsSinceEpoch}-$_seq';
      final trimmedMessage = _truncate(error.toString().trim(), 600);
      final trimmedStack = _trimStackTrace(stackTrace, maxLines: 30);

      final entry = AppErrorLogEntry(
        id: id,
        timestampIso: nowUtc.toIso8601String(),
        source: source,
        message: trimmedMessage.isEmpty ? 'Unknown error' : trimmedMessage,
        context: (context ?? '').trim(),
        stackTrace: trimmedStack,
        breadcrumbs: List<String>.unmodifiable(_breadcrumbs),
        deviceSummary: _buildDeviceSummary(),
      );

      final nextList = <AppErrorLogEntry>[entry, ...entriesListenable.value];
      if (nextList.length > maxEntries) {
        nextList.removeRange(maxEntries, nextList.length);
      }
      entriesListenable.value = List<AppErrorLogEntry>.unmodifiable(nextList);

      _schedulePersist();
      return entry;
    } catch (_) {
      return null;
    } finally {
      _isRecording = false;
    }
  }

  /// Menunggu seluruh antrean tulis file lokal selesai (berguna di unit test).
  Future<void> flush() async {
    while (_persistActive != null || _persistPending) {
      final active = _persistActive;
      if (active != null) {
        await active;
      } else {
        _persistActive = _drainPersistLoop();
        await _persistActive;
      }
    }
  }

  /// Menghapus seluruh log error dari memori dan file lokal.
  Future<void> clearLogs() async {
    entriesListenable.value = const <AppErrorLogEntry>[];
    final file = _resolveStorageFile();
    if (file == null) return;
    _schedulePersist();
    await flush();
  }

  /// Memformat satu entri error menjadi teks siap salin/kirim.
  static String formatSingleEntry(AppErrorLogEntry entry) {
    final buf = StringBuffer()
      ..writeln('Waktu    : ${_formatLocalTimestamp(entry.timestampIso)}')
      ..writeln('Sumber   : ${entry.source.label} (${entry.source.code})');
    if (entry.context.isNotEmpty) {
      buf.writeln('Konteks  : ${entry.context}');
    }
    if (entry.deviceSummary.isNotEmpty) {
      buf.writeln('Perangkat: ${entry.deviceSummary}');
    }
    buf.writeln('Pesan    : ${entry.message}');
    if (entry.breadcrumbs.isNotEmpty) {
      buf.writeln('Jejak Aksi Terakhir:');
      for (final crumb in entry.breadcrumbs) {
        buf.writeln('  - $crumb');
      }
    }
    if (entry.stackTrace.isNotEmpty) {
      buf.writeln('Stack Trace:');
      buf.writeln(entry.stackTrace);
    }
    return buf.toString().trimRight();
  }

  /// Memformat seluruh (atau sebagian) log menjadi laporan diagnostik `.txt`.
  String formatReportText({
    String? storeName,
    String? deviceId,
    List<AppErrorLogEntry>? subset,
  }) {
    final list = subset ?? entriesListenable.value;
    final nowLocal = _formatLocalTimestamp(_clock().toUtc().toIso8601String());
    final buf = StringBuffer()
      ..writeln('==================================================')
      ..writeln('LAPORAN LOG ERROR — ${NataConstants.appName}')
      ..writeln('==================================================')
      ..writeln('Diekspor  : $nowLocal')
      ..writeln('Toko      : ${storeName ?? '-'}')
      ..writeln('Device ID : ${deviceId ?? '-'}')
      ..writeln('Platform  : ${_buildDeviceSummary()}')
      ..writeln('Total Log : ${list.length}')
      ..writeln('==================================================');

    if (list.isEmpty) {
      buf.writeln('\nTidak ada log error tercatat.');
      return buf.toString();
    }

    for (var i = 0; i < list.length; i++) {
      buf
        ..writeln()
        ..writeln('--- #${i + 1} ---')
        ..writeln(formatSingleEntry(list[i]));
    }
    return buf.toString();
  }

  /// Menyimpan laporan log error ke file `.txt` dan membagikannya via Share Sheet.
  Future<String> exportAndShareLogFile({
    String? storeName,
    String? deviceId,
    List<AppErrorLogEntry>? subset,
  }) async {
    final report = formatReportText(
      storeName: storeName,
      deviceId: deviceId,
      subset: subset,
    );
    final now = _clock().toLocal();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
    final fileName = 'NATA_ErrorLog_$stamp.txt';
    final file =
        File('${Directory.systemTemp.path}${Platform.pathSeparator}$fileName');
    await file.writeAsString(report, flush: true);

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'text/plain')],
        subject: 'Log Error NATA POS ($stamp)',
        text: 'File log error diagnostik aplikasi NATA POS.',
      ),
    );
    return file.path;
  }

  /// Menjadwalkan penyimpanan file JSONL secara coalesced agar burst error
  /// (mis. puluhan/ribuan error cepat) tidak memicu ratusan full-file fsync
  /// berturut-turut di main thread maupun disk.
  void _schedulePersist() {
    if (_resolveStorageFile() == null) return;
    _persistPending = true;
    _persistActive ??= _drainPersistLoop();
  }

  Future<void> _drainPersistLoop() async {
    try {
      while (_persistPending) {
        _persistPending = false;
        final file = _resolveStorageFile();
        if (file == null) break;

        // Tulis snapshot terbaru secara kronologis (lama -> baru).
        final snapshotNewestFirst = entriesListenable.value;
        final lines = snapshotNewestFirst.reversed
            .map((e) => jsonEncode(e.toJson()))
            .join('\n');

        try {
          await file.writeAsString(
            lines.isEmpty ? '' : '$lines\n',
            flush: true,
          );
        } catch (_) {
          // Abaikan kegagalan I/O agar tidak memicu crash baru.
        }
      }
    } finally {
      _persistActive = null;
      if (_persistPending) {
        _persistActive = _drainPersistLoop();
      }
    }
  }

  static String _buildDeviceSummary() {
    if (kIsWeb) return 'Web';
    try {
      final os = Platform.operatingSystem;
      final version = Platform.operatingSystemVersion.split('\n').first.trim();
      final views = PlatformDispatcher.instance.views;
      if (views.isNotEmpty) {
        final view = views.first;
        final dpr = view.devicePixelRatio > 0 ? view.devicePixelRatio : 1.0;
        final w = (view.physicalSize.width / dpr).round();
        final h = (view.physicalSize.height / dpr).round();
        if (w > 0 && h > 0) {
          return '$os ($version) · ${w}x${h}dp';
        }
      }
      return '$os ($version)';
    } catch (_) {
      return defaultTargetPlatform.name;
    }
  }

  static String _trimStackTrace(StackTrace? stack, {required int maxLines}) {
    if (stack == null) return '';
    final rawLines = stack
        .toString()
        .split('\n')
        .map((l) => l.trimRight())
        .where((l) => l.isNotEmpty)
        .toList();
    if (rawLines.length <= maxLines) return rawLines.join('\n');
    return '${rawLines.take(maxLines).join('\n')}\n... (+${rawLines.length - maxLines} baris)';
  }

  static String _truncate(String value, int maxLen) {
    if (value.length <= maxLen) return value;
    return '${value.substring(0, maxLen)}...';
  }

  static String _formatLocalTimestamp(String iso) {
    final parsed = DateTime.tryParse(iso)?.toLocal();
    if (parsed == null) return iso;
    final dd = parsed.day.toString().padLeft(2, '0');
    final mm = parsed.month.toString().padLeft(2, '0');
    final yyyy = parsed.year.toString().padLeft(4, '0');
    final hh = parsed.hour.toString().padLeft(2, '0');
    final min = parsed.minute.toString().padLeft(2, '0');
    final sec = parsed.second.toString().padLeft(2, '0');
    return '$dd/$mm/$yyyy $hh:$min:$sec';
  }
}

/// NavigatorObserver ringan untuk mencatat jejak perpindahan halaman/modal ke
/// breadcrumb [AppErrorLogger] agar pelacakan bug di perangkat lebih mudah.
class NataErrorBreadcrumbObserver extends NavigatorObserver {
  NataErrorBreadcrumbObserver({AppErrorLogger? logger})
      : _logger = logger ?? AppErrorLogger.instance;

  final AppErrorLogger _logger;

  String _describeRoute(Route<dynamic>? route) {
    if (route == null) return 'Unknown';
    final name = route.settings.name;
    if (name != null && name.trim().isNotEmpty) return name.trim();
    return route.runtimeType.toString();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _logger.recordBreadcrumb('Buka: ${_describeRoute(route)}');
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    _logger.recordBreadcrumb('Tutup: ${_describeRoute(route)}');
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    _logger.recordBreadcrumb('Ganti ke: ${_describeRoute(newRoute)}');
  }
}
