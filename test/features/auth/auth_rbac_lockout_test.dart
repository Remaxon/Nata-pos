import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nata_pos/core/constants/app_constants.dart';
import 'package:nata_pos/data/local/app_database.dart';
import 'package:nata_pos/data/local/database_provider.dart';
import 'package:nata_pos/data/local/seed/toko_ayuk_seeder.dart';
import 'package:nata_pos/features/auth/data/auth_repository.dart';
import 'package:nata_pos/features/auth/domain/rbac_guard.dart';
import 'package:nata_pos/features/auth/providers/session_provider.dart';
import 'package:nata_pos/features/navigation/providers/navigation_provider.dart';
import 'package:nata_pos/features/onboarding_tour/providers/onboarding_tour_provider.dart';
import 'package:nata_pos/main.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('TC-01 — Session Check, Setup Lokal, & Pemulihan PIN', () {
    late AppDatabase db;
    late DateTime fakeNow;
    late AuthRepository repo;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      fakeNow = DateTime.utc(2026, 11, 29, 8, 0, 0);
      repo = AuthRepository(db, clock: () => fakeNow);
    });

    tearDown(() async {
      await db.close();
    });

    test('detects fresh device, completes Plan Free setup, and recovers PIN',
        () async {
      final initialCheck = await repo.checkDeviceSession();
      expect(initialCheck.hasStoreSetup, isFalse);
      expect(initialCheck.deviceId, startsWith('DEV-'));

      final store = await repo.completeFirstTimeSetup(
        storeName: 'Toko Berkah',
        ownerName: 'Ibu Sari',
        masterPin: '2580',
        recoveryQuestion: kDefaultRecoveryQuestions.first,
        recoveryAnswer: 'Jl. Slamet Riyadi',
        planType: PlanType.free,
      );

      final afterSetup = await repo.checkDeviceSession();
      expect(afterSetup.hasStoreSetup, isTrue);
      expect(afterSetup.planType, PlanType.free);
      expect(afterSetup.deviceId, initialCheck.deviceId);
      expect(afterSetup.store?.storeName, 'Toko Berkah');
      expect(afterSetup.hasActiveUsers, isTrue);

      final masters = await db.authDao.getUsersForStore(
        store.storeId,
        role: UserRole.master,
      );
      expect(masters, hasLength(1));
      final master = masters.single;
      expect(master.deviceId, initialCheck.deviceId);

      // Verifikasi login PIN valid
      final loginOk = await repo.verifyPinLogin(
        userId: master.userId,
        pin: '2580',
      );
      expect(loginOk.isSuccess, isTrue);
      expect(loginOk.user?.lastLoginAt, isNotNull);

      // Pemulihan PIN lokal: jawaban salah ditolak, jawaban benar (case-insensitive) berhasil
      final badRecovery = await repo.resetMasterPinWithRecovery(
        storeId: store.storeId,
        recoveryAnswer: 'salah',
        newPin: '9999',
      );
      expect(badRecovery, isFalse);

      final goodRecovery = await repo.resetMasterPinWithRecovery(
        storeId: store.storeId,
        recoveryAnswer: '  jl. slamet riyadi  ',
        newPin: '9999',
      );
      expect(goodRecovery, isTrue);

      final oldPinResult = await repo.verifyPinLogin(
        userId: master.userId,
        pin: '2580',
      );
      expect(oldPinResult.isSuccess, isFalse);

      final newPinResult = await repo.verifyPinLogin(
        userId: master.userId,
        pin: '9999',
      );
      expect(newPinResult.isSuccess, isTrue);
    });
  });

  group('TC-01 — Lockout PIN 30 Detik Setelah 5x Salah & User Nonaktif', () {
    late AppDatabase db;
    late DateTime fakeNow;
    late AuthRepository repo;
    late SeedResult seed;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      fakeNow = DateTime.utc(2026, 11, 29, 9, 0, 0);
      repo = AuthRepository(db, clock: () => fakeNow);
      seed = await TokoAyukSeeder.seedIfEmpty(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('locks input for 30s on 5th failed attempt and unlocks after expiry',
        () async {
      // Percobaan 1 s/d 4 gagal -> belum terkunci
      for (var attempt = 1; attempt <= 4; attempt++) {
        final res = await repo.verifyPinLogin(
          userId: seed.masterUserId,
          pin: '9999',
        );
        expect(res.isSuccess, isFalse);
        expect(res.failureReason, PinLoginFailureReason.wrongPin);
        expect(res.remainingAttempts, 5 - attempt);

        final row = (await db.authDao.getUserById(seed.masterUserId))!;
        expect(row.failedAttempts, attempt);
        expect(row.lockedUntil, isNull);
      }

      // Percobaan ke-5 gagal -> terkunci 30 detik
      final fifth = await repo.verifyPinLogin(
        userId: seed.masterUserId,
        pin: '9999',
      );
      expect(fifth.isSuccess, isFalse);
      expect(fifth.failureReason, PinLoginFailureReason.lockedOut);
      expect(fifth.remainingLockoutSeconds, 30);

      final lockedUser = (await db.authDao.getUserById(seed.masterUserId))!;
      expect(lockedUser.failedAttempts, 5);
      expect(
        DateTime.parse(lockedUser.lockedUntil!).toUtc(),
        fakeNow.add(const Duration(seconds: 30)),
      );

      // 10 detik kemudian: meski memasukkan PIN BENAR (1234), tetap diblokir
      fakeNow = fakeNow.add(const Duration(seconds: 10));
      final blockedDuringLockout = await repo.verifyPinLogin(
        userId: seed.masterUserId,
        pin: TokoAyukSeeder.defaultMasterPin,
      );
      expect(blockedDuringLockout.isSuccess, isFalse);
      expect(blockedDuringLockout.failureReason, PinLoginFailureReason.lockedOut);
      expect(blockedDuringLockout.remainingLockoutSeconds, 20);

      // Setelah lewat 30 detik (+21 detik lagi = 31 detik total): PIN benar berhasil & reset counter
      fakeNow = fakeNow.add(const Duration(seconds: 21));
      final unlockedLogin = await repo.verifyPinLogin(
        userId: seed.masterUserId,
        pin: TokoAyukSeeder.defaultMasterPin,
      );
      expect(unlockedLogin.isSuccess, isTrue);
      expect(unlockedLogin.user?.failedAttempts, 0);
      expect(unlockedLogin.user?.lockedUntil, isNull);
      expect(unlockedLogin.user?.lastLoginAt, isNotNull);
    });

    test('blocks login for deactivated cashier account', () async {
      await repo.setCashierStatus(
        actorRole: UserRole.master,
        cashierUserId: seed.cashierUserId,
        isActive: false,
      );

      final res = await repo.verifyPinLogin(
        userId: seed.cashierUserId,
        pin: TokoAyukSeeder.defaultCashierPin,
      );
      expect(res.isSuccess, isFalse);
      expect(res.failureReason, PinLoginFailureReason.userInactive);
    });
  });

  group('TC-01 — Proteksi RBAC di Guard, Repository, & Provider', () {
    late AppDatabase db;
    late AuthRepository repo;
    late SeedResult seed;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      repo = AuthRepository(db);
      seed = await TokoAyukSeeder.seedIfEmpty(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('enforces Master (4 tabs + full access) vs Kasir (3 tabs + blocked)',
        () async {
      expect(
        RbacGuard.allowedTabsForRole(UserRole.master),
        const [AppTab.kasir, AppTab.barang, AppTab.transaksi, AppTab.profil],
      );
      expect(
        RbacGuard.allowedTabsForRole(UserRole.kasir),
        const [AppTab.kasir, AppTab.barang, AppTab.transaksi],
      );
      expect(RbacGuard.canAccessProfile(UserRole.master), isTrue);
      expect(RbacGuard.canAccessProfile(UserRole.kasir), isFalse);
      expect(RbacGuard.canAccessProfitLossReport(UserRole.kasir), isFalse);
      expect(RbacGuard.canVoidTransaction(UserRole.kasir), isFalse);

      expect(
        () => RbacGuard.assertMasterAccess(
          UserRole.kasir,
          action: 'membuka laporan laba rugi',
        ),
        throwsA(isA<UnauthorizedRoleException>()),
      );

      // Repository layer juga memblokir Kasir membuat akun Kasir lain
      await expectLater(
        () => repo.createCashierAccount(
          actorRole: UserRole.kasir,
          storeId: seed.storeId,
          fullName: 'Kasir Ilegal',
          pin: '1111',
        ),
        throwsA(isA<UnauthorizedRoleException>()),
      );

      // Proteksi pada Riverpod 3.x NavigationTabNotifier
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
        ],
      );
      addTearDown(container.dispose);

      final store = await (db.select(db.stores)
            ..where((t) => t.storeId.equals(seed.storeId)))
          .getSingle();
      final master = (await db.authDao.getUserById(seed.masterUserId))!;
      final cashier = (await db.authDao.getUserById(seed.cashierUserId))!;

      // Sesi Master: boleh masuk Tab Profil
      container.read(sessionProvider.notifier).setAuthenticatedSession(
            store: store,
            user: master,
          );
      expect(container.read(allowedTabsProvider), hasLength(4));
      expect(
        container.read(navigationTabProvider.notifier).selectTab(AppTab.profil),
        isTrue,
      );
      expect(container.read(navigationTabProvider), AppTab.profil);

      // Ganti ke sesi Kasir: tab otomatis kembali ke Kasir & Tab Profil ditolak
      container.read(sessionProvider.notifier).setAuthenticatedSession(
            store: store,
            user: cashier,
          );
      expect(container.read(allowedTabsProvider), hasLength(3));
      expect(container.read(allowedTabsProvider), isNot(contains(AppTab.profil)));
      expect(container.read(navigationTabProvider), AppTab.kasir);
      expect(
        container.read(navigationTabProvider.notifier).selectTab(AppTab.profil),
        isFalse,
      );
      expect(container.read(navigationTabProvider), AppTab.kasir);
    });
  });

  group('TC-01 — Widget Test Navigasi Adaptif & Ganti Shift', () {
    testWidgets(
      'HP (<600dp): Master 4 Tab BottomNav vs Kasir 3 Tab + Ganti Shift',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(400, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        await TokoAyukSeeder.seedIfEmpty(db);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              splashDelayProvider.overrideWithValue(Duration.zero),
              enableAutoOnboardingTourProvider.overrideWithValue(false),
            ],
            child: const NataApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Login sebagai Master (PIN 1234)
        for (final digit in ['1', '2', '3', '4']) {
          await tester.tap(find.byKey(Key('pin_key_$digit')));
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('adaptive_bottom_nav')), findsOneWidget);
        expect(find.byKey(const Key('adaptive_navigation_rail')), findsNothing);
        expect(find.text('Profil'), findsOneWidget);
        expect(find.byKey(const Key('ganti_shift_button')), findsOneWidget);

        // Klik Ganti Shift di pojok kanan atas layar Kasir
        await tester.tap(find.byKey(const Key('ganti_shift_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('confirm_ganti_shift_button')));
        await tester.pumpAndSettle();

        // Kembali ke layar Login -> pindah ke Role Kasir & login PIN 0000
        await tester.tap(find.byKey(const Key('role_toggle_kasir')));
        await tester.pumpAndSettle();

        for (final digit in ['0', '0', '0', '0']) {
          await tester.tap(find.byKey(Key('pin_key_$digit')));
          await tester.pump();
        }
        await tester.pumpAndSettle();

        // Kasir hanya melihat 3 Tab (Tab Profil disembunyikan total)
        expect(find.byKey(const Key('adaptive_bottom_nav')), findsOneWidget);
        expect(find.text('Kasir'), findsWidgets);
        expect(find.text('Barang'), findsOneWidget);
        expect(find.text('Transaksi'), findsOneWidget);
        expect(find.text('Profil'), findsNothing);
      },
    );

    testWidgets(
      'Tablet (>=600dp): uses NavigationRail and hides Profil for Kasir',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(900, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        await TokoAyukSeeder.seedIfEmpty(db);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              splashDelayProvider.overrideWithValue(Duration.zero),
              enableAutoOnboardingTourProvider.overrideWithValue(false),
            ],
            child: const NataApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Login sebagai Kasir (PIN 0000)
        await tester.tap(find.byKey(const Key('role_toggle_kasir')));
        await tester.pumpAndSettle();
        for (final digit in ['0', '0', '0', '0']) {
          await tester.tap(find.byKey(Key('pin_key_$digit')));
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('adaptive_navigation_rail')), findsOneWidget);
        expect(find.byKey(const Key('adaptive_bottom_nav')), findsNothing);
        expect(find.text('Profil'), findsNothing);
      },
    );
  });
}
