import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nata_pos/core/providers/ui_preferences_provider.dart';
import 'package:nata_pos/core/theme/app_theme.dart';
import 'package:nata_pos/data/local/app_database.dart';
import 'package:nata_pos/data/local/daos/auth_dao.dart';
import 'package:nata_pos/data/local/database_provider.dart';
import 'package:nata_pos/data/local/seed/toko_ayuk_seeder.dart';
import 'package:nata_pos/features/auth/providers/session_provider.dart';
import 'package:nata_pos/features/catalog/presentation/barang_tab_screen.dart';
import 'package:nata_pos/features/catalog/presentation/product_form_screen.dart';
import 'package:nata_pos/features/pos/presentation/kasir_tab_screen.dart';
import 'package:nata_pos/features/profile/presentation/profil_tab_screen.dart';
import 'package:nata_pos/features/transactions/presentation/transaksi_tab_screen.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Pengaturan Ukuran Teks (Normal / Besar) & Uji Anti-Overflow 360x640', () {
    testWidgets(
      'Toggle Ukuran Teks di Profil tersimpan ke local_settings dan langsung mengubah uiTextScaleProvider',
      (tester) async {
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
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const ProfilTabScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(container.read(uiTextScaleProvider), UiTextScalePreference.normal);

        final segmented = find.byKey(const Key('profile_text_scale_segmented'));
        await tester.scrollUntilVisible(
          segmented,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Besar'));
        await tester.pumpAndSettle();

        expect(container.read(uiTextScaleProvider), UiTextScalePreference.large);
        final persisted = await db.authDao.getSetting(
          LocalSettingKeys.uiTextScale,
        );
        expect(persisted, 'large');
      },
    );

    testWidgets(
      'Layar utama (Kasir, Barang, Transaksi, Profil, Form Barang) bebas RenderFlex overflow pada 360x640 saat Ukuran Teks: Besar (1.12x)',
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

        final screens = <String, Widget>{
          'KasirTabScreen': const Scaffold(body: KasirTabScreen()),
          'BarangTabScreen': const Scaffold(body: BarangTabScreen()),
          'TransaksiTabScreen': const TransaksiTabScreen(),
          'ProfilTabScreen': const ProfilTabScreen(),
          'ProductFormScreen': const ProductFormScreen(),
        };

        for (final entry in screens.entries) {
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: AppTheme.light(),
                builder: (context, child) {
                  final media = MediaQuery.of(context);
                  return MediaQuery(
                    data: media.copyWith(
                      textScaler: UiTextScalePreference.large.resolveTextScaler(
                        media.textScaler,
                      ),
                    ),
                    child: child ?? const SizedBox.shrink(),
                  );
                },
                home: entry.value,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: '${entry.key} tidak boleh overflow pada 360x640 teks Besar',
          );
        }
      },
    );
  });
}
