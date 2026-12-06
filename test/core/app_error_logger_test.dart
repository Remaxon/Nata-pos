import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nata_pos/core/services/app_error_logger.dart';
import 'package:nata_pos/core/theme/app_theme.dart';
import 'package:nata_pos/data/local/app_database.dart';
import 'package:nata_pos/data/local/database_provider.dart';
import 'package:nata_pos/data/local/seed/toko_ayuk_seeder.dart';
import 'package:nata_pos/features/auth/providers/session_provider.dart';
import 'package:nata_pos/features/profile/presentation/profil_tab_screen.dart';
import 'package:nata_pos/features/profile/presentation/screens/error_log_screen.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('AppErrorLogger — Penyimpanan Offline, Breadcrumb, & Format Laporan', () {
    test(
      'persists errors to JSONL file, enforces maxEntries, reloads on restart, formats report, and clears',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('nata_err_test_');
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });
        final logFile =
            File('${tempDir.path}${Platform.pathSeparator}errors.jsonl');

        var fakeNow = DateTime.utc(2026, 12, 6, 13, 0, 0);
        final logger = AppErrorLogger.forTesting(
          storageFile: logFile,
          clock: () => fakeNow,
          maxEntries: 3,
          maxBreadcrumbs: 2,
        );

        logger.recordBreadcrumb('Tab: Kasir');
        logger.recordBreadcrumb('Buka Checkout');
        logger.recordBreadcrumb('Klik Bayar'); // batas 2 -> hanya 2 terakhir

        expect(logger.recentBreadcrumbs, hasLength(2));
        expect(logger.recentBreadcrumbs.first, contains('Buka Checkout'));
        expect(logger.recentBreadcrumbs.last, contains('Klik Bayar'));

        // Catat 4 error -> hanya 3 terbaru yang dipertahankan
        for (var i = 1; i <= 4; i++) {
          fakeNow = fakeNow.add(const Duration(seconds: 5));
          logger.recordError(
            error: 'Simulasi Error #$i',
            stackTrace: StackTrace.current,
            source: i.isEven
                ? AppErrorSource.platformAsync
                : AppErrorSource.flutterUi,
            context: 'Konteks #$i',
          );
        }
        await logger.flush();

        expect(logger.entries, hasLength(3));
        expect(logger.entries.first.message, 'Simulasi Error #4');
        expect(logger.entries.last.message, 'Simulasi Error #2');
        expect(logger.entries.first.breadcrumbs, hasLength(2));
        expect(logger.entries.first.stackTrace, isNotEmpty);

        // Simulasi restart aplikasi: muat ulang dari file yang sama
        final reloaded = AppErrorLogger.forTesting(
          storageFile: logFile,
          clock: () => fakeNow,
        );
        await reloaded.initialize();
        expect(reloaded.entries, hasLength(3));
        expect(reloaded.entries.first.message, 'Simulasi Error #4');
        expect(reloaded.entries.first.source, AppErrorSource.platformAsync);

        // Format laporan diagnostik mengandung header, jejak aksi, & stack trace
        final report = reloaded.formatReportText(
          storeName: 'Toko Ayuk',
          deviceId: 'DEV-001',
        );
        expect(report, contains('LAPORAN LOG ERROR — NATA POS'));
        expect(report, contains('Toko Ayuk'));
        expect(report, contains('Simulasi Error #4'));
        expect(report, contains('Jejak Aksi Terakhir:'));
        expect(report, contains('Stack Trace:'));

        // Bersihkan log -> memori & file ikut kosong
        await reloaded.clearLogs();
        expect(reloaded.entries, isEmpty);
        expect(await logFile.readAsString(), isEmpty);
      },
    );
  });

  group('ErrorLogScreen & ProfilTabScreen Widget Tests', () {
    testWidgets(
      'Master sees ErrorLogScreen with filter, expandable details, and clear flow; Kasir is blocked',
      (tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final store = await (db.select(db.stores)
              ..where((t) => t.storeId.equals(seed.storeId)))
            .getSingle();
        final master = (await db.authDao.getUserById(seed.masterUserId))!;
        final cashier = (await db.authDao.getUserById(seed.cashierUserId))!;

        final testLogger = AppErrorLogger.forTesting(
          clock: () => DateTime.utc(2026, 12, 6, 13, 30, 0),
        );
        testLogger.recordBreadcrumb('Tab: Kasir (MASTER)');
        testLogger.recordError(
          error: 'Duplicate GlobalKeys detected in widget tree.',
          stackTrace: StackTrace.fromString('#0 framework.dart:6286'),
          source: AppErrorSource.flutterUi,
          context: 'widgets library',
        );
        testLogger.recordError(
          error: 'Timeout koneksi printer Bluetooth',
          stackTrace: StackTrace.fromString('#0 bluetooth_service.dart:44'),
          source: AppErrorSource.platformAsync,
          context: 'Uncaught Async',
        );

        final container = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        // 1. Role Kasir diblokir mengakses ErrorLogScreen
        container
            .read(sessionProvider.notifier)
            .setAuthenticatedSession(store: store, user: cashier);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: ErrorLogScreen(logger: testLogger),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Akses Ditolak'), findsOneWidget);

        // 2. Role Master melihat menu Log Error di ProfilTabScreen
        container
            .read(sessionProvider.notifier)
            .setAuthenticatedSession(store: store, user: master);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const ProfilTabScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('menu_error_logs')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byKey(const Key('menu_error_logs')), findsOneWidget);

        // 3. Buka ErrorLogScreen dengan logger terisolasi
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: ErrorLogScreen(logger: testLogger),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('2 Error Tercatat'), findsOneWidget);
        expect(
          find.text('Duplicate GlobalKeys detected in widget tree.'),
          findsOneWidget,
        );
        expect(
          find.text('Timeout koneksi printer Bluetooth'),
          findsOneWidget,
        );

        // Filter khusus UI / Layout -> hanya 1 error tampil
        await tester.tap(find.byKey(const Key('error_filter_FLUTTER_UI')));
        await tester.pumpAndSettle();
        expect(
          find.text('Duplicate GlobalKeys detected in widget tree.'),
          findsOneWidget,
        );
        expect(find.text('Timeout koneksi printer Bluetooth'), findsNothing);

        // Tap kartu untuk membuka breadcrumb & stack trace
        await tester.tap(
          find.text('Duplicate GlobalKeys detected in widget tree.'),
        );
        await tester.pumpAndSettle();
        expect(find.text('Jejak Aksi Sebelum Error:'), findsOneWidget);
        expect(find.textContaining('Tab: Kasir (MASTER)'), findsOneWidget);
        expect(find.text('Stack Trace:'), findsOneWidget);
        expect(find.textContaining('framework.dart:6286'), findsOneWidget);

        // Hapus semua log dengan dialog konfirmasi
        await tester.tap(find.byKey(const Key('clear_error_logs_button')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('confirm_clear_error_logs_button')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Tidak Ada Error Tercatat'), findsOneWidget);
      },
    );
  });
}
