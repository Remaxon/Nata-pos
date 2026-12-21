import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nata_pos/core/constants/app_constants.dart';
import 'package:nata_pos/core/providers/ui_preferences_provider.dart';
import 'package:nata_pos/core/theme/app_theme.dart';
import 'package:nata_pos/data/local/app_database.dart';
import 'package:nata_pos/data/local/daos/auth_dao.dart';
import 'package:nata_pos/data/local/database_provider.dart';
import 'package:nata_pos/data/local/seed/toko_ayuk_seeder.dart';
import 'package:nata_pos/features/auth/data/auth_repository.dart';
import 'package:nata_pos/features/auth/domain/rbac_guard.dart';
import 'package:nata_pos/features/auth/providers/session_provider.dart';
import 'package:nata_pos/features/navigation/presentation/adaptive_shell_screen.dart';
import 'package:nata_pos/features/navigation/providers/navigation_provider.dart';
import 'package:nata_pos/features/profile/services/local_backup_service.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  Widget buildShellApp({
    required ProviderContainer container,
    bool disableAnimations = true,
    UiTextScalePreference textScale = UiTextScalePreference.normal,
    EdgeInsets padding = EdgeInsets.zero,
  }) {
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) {
          final media = MediaQuery.of(context);
          return MediaQuery(
            data: media.copyWith(
              disableAnimations: disableAnimations,
              padding: padding,
              textScaler: textScale.resolveTextScaler(media.textScaler),
            ),
            child: child ?? const SizedBox.shrink(),
          );
        },
        home: const AdaptiveShellScreen(),
      ),
    );
  }

  Future<(AppDatabase, Store, User, User)> createEmptyStoreWithUsers() async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repo = AuthRepository(db);
    final store = await repo.completeFirstTimeSetup(
      storeName: 'Warung Baru',
      ownerName: 'Budi',
      masterPin: '1234',
      recoveryQuestion: 'Nama hewan peliharaan?',
      recoveryAnswer: 'Kucing',
      initialCashierName: 'Rina',
      initialCashierPin: '5678',
    );
    final users = await db.authDao.getUsersForStore(store.storeId);
    final master = users.firstWhere((u) => u.role == UserRole.master);
    final cashier = users.firstWhere((u) => u.role == UserRole.kasir);
    return (db, store, master, cashier);
  }

  group('Panduan Interaktif Pengguna Baru (Onboarding Tour)', () {
    testWidgets(
      'Master login pertama pada toko kosong: sambutan otomatis -> 10 langkah adaptif -> simpan flag -> tidak muncul lagi',
      (tester) async {
        tester.view.physicalSize = const Size(400, 840);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final (db, store, master, _) = await createEmptyStoreWithUsers();
        addTearDown(db.close);

        final container = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        container
            .read(sessionProvider.notifier)
            .setAuthenticatedSession(store: store, user: master);

        await tester.pumpWidget(buildShellApp(container: container));
        await tester.pumpAndSettle();

        // Sambutan muncul otomatis pada login pertama Master
        expect(find.byKey(const Key('tour_welcome_card')), findsOneWidget);
        expect(find.text('Selamat datang di Warung Baru'), findsOneWidget);
        expect(find.text('10 langkah interaktif lintas 4 tab'), findsOneWidget);

        // Mulai panduan -> Langkah 1
        await tester.tap(find.byKey(const Key('tour_welcome_start_button')));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 1 dari 10'), findsOneWidget);
        expect(find.text('Cari dan scan barang cepat'), findsOneWidget);

        // Ketuk area sorotan secara langsung (interaktif aman) -> Langkah 2 adaptif toko kosong
        await tester.tap(find.byKey(const Key('tour_spotlight_target_tap')));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 2 dari 10'), findsOneWidget);
        expect(find.text('Tambah barang dagangan pertama'), findsOneWidget);

        // Langkah 3 (Ganti Shift)
        await tester.tap(find.byKey(const Key('tour_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 3 dari 10'), findsOneWidget);
        expect(find.text('Ganti shift kasir dengan aman'), findsOneWidget);

        // Uji tombol Kembali -> kembali ke Langkah 2
        await tester.tap(find.byKey(const Key('tour_prev_button')));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 2 dari 10'), findsOneWidget);

        // Lanjut ke 3 -> 4 (Tab Barang)
        await tester.tap(find.byKey(const Key('tour_next_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('tour_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 4 dari 10'), findsOneWidget);
        expect(find.text('Buka menu Barang'), findsOneWidget);
        expect(container.read(navigationTabProvider), AppTab.kasir);

        // Ketuk target Tab Barang -> benar-benar berpindah ke Tab Barang (Langkah 5)
        await tester.tap(find.byKey(const Key('tour_spotlight_target_tap')));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 5 dari 10'), findsOneWidget);
        expect(container.read(navigationTabProvider), AppTab.barang);
        expect(find.text('Tambah barang satuan'), findsOneWidget);

        // Langkah 6 (Import Excel)
        await tester.tap(find.byKey(const Key('tour_spotlight_target_tap')));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 6 dari 10'), findsOneWidget);
        expect(find.text('Import banyak barang sekaligus'), findsOneWidget);

        // Langkah 7 (Tab Transaksi)
        await tester.tap(find.byKey(const Key('tour_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 7 dari 10'), findsOneWidget);
        expect(find.text('Buka menu Transaksi'), findsOneWidget);

        // Ketuk target Tab Transaksi -> pindah nyata ke Transaksi (Langkah 8)
        await tester.tap(find.byKey(const Key('tour_spotlight_target_tap')));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 8 dari 10'), findsOneWidget);
        expect(container.read(navigationTabProvider), AppTab.transaksi);
        expect(find.text('Riwayat transaksi dan buku kasbon'), findsOneWidget);

        // Langkah 9 (Tab Profil)
        await tester.tap(find.byKey(const Key('tour_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 9 dari 10'), findsOneWidget);
        expect(find.text('Buka pengaturan Pemilik'), findsOneWidget);

        // Ketuk target Tab Profil -> pindah nyata ke Profil (Langkah 10)
        await tester.tap(find.byKey(const Key('tour_spotlight_target_tap')));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 10 dari 10'), findsOneWidget);
        expect(container.read(navigationTabProvider), AppTab.profil);
        expect(find.text('Pusat pengaturan dan laporan toko'), findsOneWidget);
        expect(find.text('Selesai'), findsOneWidget);

        // Selesai -> overlay tertutup & flag tersimpan di local_settings
        await tester.tap(find.byKey(const Key('tour_next_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('tour_tooltip_card')), findsNothing);
        expect(
          await db.authDao.getSetting(LocalSettingKeys.onboardingTourSeenMaster),
          'true',
        );

        // Ganti shift & login ulang Master -> sambutan TIDAK muncul lagi
        container.read(sessionProvider.notifier).switchShift();
        await tester.pump();
        container
            .read(sessionProvider.notifier)
            .setAuthenticatedSession(store: store, user: master);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('tour_welcome_card')), findsNothing);
        expect(find.byKey(const Key('tour_tooltip_card')), findsNothing);
      },
    );

    testWidgets(
      'Master pada Toko Ayuk (ada produk): Lewati simpan flag, putar ulang dari Tab Profil langsung ke Langkah 1',
      (tester) async {
        tester.view.physicalSize = const Size(400, 840);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final store = await (db.select(
          db.stores,
        )..where((t) => t.storeId.equals(seed.storeId))).getSingle();
        final master = (await db.authDao.getUserById(seed.masterUserId))!;

        final container = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        container
            .read(sessionProvider.notifier)
            .setAuthenticatedSession(store: store, user: master);

        await tester.pumpWidget(buildShellApp(container: container));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('tour_welcome_card')), findsOneWidget);
        await tester.tap(find.byKey(const Key('tour_welcome_skip_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('tour_welcome_card')), findsNothing);
        expect(
          await db.authDao.getSetting(LocalSettingKeys.onboardingTourSeenMaster),
          'true',
        );

        // Buka Tab Profil & ketuk menu Panduan aplikasi
        container.read(navigationTabProvider.notifier).selectTab(AppTab.profil);
        await tester.pumpAndSettle();

        final tutorialMenu = find.byKey(const Key('menu_app_tutorial'));
        await tester.scrollUntilVisible(
          tutorialMenu,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(tutorialMenu);
        await tester.pumpAndSettle();

        // Langsung mulai Langkah 1 di Kasir tanpa kartu sambutan ulang
        expect(find.byKey(const Key('tour_welcome_card')), findsNothing);
        expect(container.read(navigationTabProvider), AppTab.kasir);
        expect(find.text('Langkah 1 dari 10'), findsOneWidget);

        // Langkah 2 menampilkan copy toko berisi produk
        await tester.tap(find.byKey(const Key('tour_next_button')));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 2 dari 10'), findsOneWidget);
        expect(find.text('Ketuk barang untuk mulai jualan'), findsOneWidget);
      },
    );

    testWidgets(
      'RBAC Kasir login pertama: flag terpisah, tepat 8 langkah, tidak pernah buka Tab Profil',
      (tester) async {
        tester.view.physicalSize = const Size(400, 840);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final (db, store, _, cashier) = await createEmptyStoreWithUsers();
        addTearDown(db.close);

        // Meskipun Master sudah pernah melihat tur, Kasir tetap melihat panduan miliknya
        await db.authDao.setSetting(
          LocalSettingKeys.onboardingTourSeenMaster,
          'true',
        );

        final container = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        container
            .read(sessionProvider.notifier)
            .setAuthenticatedSession(store: store, user: cashier);

        await tester.pumpWidget(buildShellApp(container: container));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('tour_welcome_card')), findsOneWidget);
        expect(find.text('8 langkah interaktif lintas 3 tab'), findsOneWidget);

        await tester.tap(find.byKey(const Key('tour_welcome_start_button')));
        await tester.pumpAndSettle();

        for (var step = 1; step <= 8; step++) {
          expect(find.text('Langkah $step dari 8'), findsOneWidget);
          expect(
            container.read(navigationTabProvider),
            isNot(AppTab.profil),
          );
          if (step == 8) {
            expect(find.text('Selesai'), findsOneWidget);
            expect(container.read(navigationTabProvider), AppTab.transaksi);
          }
          await tester.tap(find.byKey(const Key('tour_next_button')));
          await tester.pumpAndSettle();
        }

        expect(find.byKey(const Key('tour_tooltip_card')), findsNothing);
        expect(
          await db.authDao.getSetting(LocalSettingKeys.onboardingTourSeenKasir),
          'true',
        );
      },
    );

    test(
      'Reset data toko lokal menghapus status selesai panduan Master & Kasir',
      () async {
        final (db, _, master, _) = await createEmptyStoreWithUsers();
        addTearDown(db.close);

        await db.authDao.setSetting(
          LocalSettingKeys.onboardingTourSeenMaster,
          'true',
        );
        await db.authDao.setSetting(
          LocalSettingKeys.onboardingTourSeenKasir,
          'true',
        );

        final backup = LocalBackupService(db);
        await backup.resetLocalStore(
          actorUserId: master.userId,
          actorRole: master.role,
          masterPin: '1234',
        );

        expect(
          await db.authDao.getSetting(LocalSettingKeys.onboardingTourSeenMaster),
          isNull,
        );
        expect(
          await db.authDao.getSetting(LocalSettingKeys.onboardingTourSeenKasir),
          isNull,
        );
      },
    );

    testWidgets(
      'Anti-overflow: HP sempit 360x640 dengan Ukuran Teks Besar (1.12x) di seluruh 10 langkah',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final store = await (db.select(
          db.stores,
        )..where((t) => t.storeId.equals(seed.storeId))).getSingle();
        final master = (await db.authDao.getUserById(seed.masterUserId))!;

        final container = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        container
            .read(sessionProvider.notifier)
            .setAuthenticatedSession(store: store, user: master);
        await container
            .read(uiTextScaleProvider.notifier)
            .setPreference(UiTextScalePreference.large);

        await tester.pumpWidget(
          buildShellApp(
            container: container,
            textScale: UiTextScalePreference.large,
            padding: const EdgeInsets.only(top: 24, bottom: 24),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('tour_welcome_start_button')));
        await tester.pumpAndSettle();

        for (var step = 1; step <= 10; step++) {
          expect(find.text('Langkah $step dari 10'), findsOneWidget);
          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflow pada langkah $step di 360x640 teks Besar',
          );
          await tester.tap(find.byKey(const Key('tour_next_button')));
          await tester.pumpAndSettle();
        }
      },
    );

    testWidgets(
      'Tablet Split View (1024x768 NavigationRail) menjalankan 10 langkah dan animasi aktif tanpa error',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 768);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final seed = await TokoAyukSeeder.seedIfEmpty(db);
        final store = await (db.select(
          db.stores,
        )..where((t) => t.storeId.equals(seed.storeId))).getSingle();
        final master = (await db.authDao.getUserById(seed.masterUserId))!;

        final container = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);

        container
            .read(sessionProvider.notifier)
            .setAuthenticatedSession(store: store, user: master);

        await tester.pumpWidget(
          buildShellApp(
            container: container,
            disableAnimations: false,
            padding: const EdgeInsets.only(top: 24),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.byKey(const Key('adaptive_navigation_rail')), findsOneWidget);
        expect(find.byKey(const Key('tour_welcome_card')), findsOneWidget);

        await tester.tap(find.byKey(const Key('tour_welcome_start_button')));
        await tester.pump(const Duration(milliseconds: 200));

        for (var step = 1; step <= 10; step++) {
          expect(find.text('Langkah $step dari 10'), findsOneWidget);
          expect(
            tester.takeException(),
            isNull,
            reason: 'Error pada langkah $step di Tablet 1024x768',
          );
          await tester.tap(find.byKey(const Key('tour_next_button')));
          await tester.pump(const Duration(milliseconds: 250));
          await tester.pump(const Duration(milliseconds: 250));
        }

        expect(find.byKey(const Key('tour_tooltip_card')), findsNothing);
      },
    );
  });
}
