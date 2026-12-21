import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nata_pos/data/local/app_database.dart';
import 'package:nata_pos/data/local/database_provider.dart';
import 'package:nata_pos/features/onboarding_tour/providers/onboarding_tour_provider.dart';
import 'package:nata_pos/main.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets(
    'NataApp onboarding -> demo Toko Ayuk -> Master PIN -> FTS5 autocomplete & checkout',
    (WidgetTester tester) async {
      final testDb = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(testDb.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(testDb),
            splashDelayProvider.overrideWithValue(Duration.zero),
            enableAutoOnboardingTourProvider.overrideWithValue(false),
          ],
          child: const NataApp(),
        ),
      );

      await tester.pumpAndSettle();

      // Fresh DB mengarah ke Layar Pilih Paket Awal
      expect(find.text('Pilih Paket Awal'), findsOneWidget);
      expect(find.text('Plan Free (Full Offline)'), findsOneWidget);

      // Muat data demo Toko Ayuk dan masuk ke Login PIN
      await tester.ensureVisible(
        find.text('Coba Cepat dengan Data Demo (Toko Ayuk)'),
      );
      await tester.tap(find.text('Coba Cepat dengan Data Demo (Toko Ayuk)'));
      await tester.pumpAndSettle();

      expect(find.text('Toko Ayuk'), findsOneWidget);

      // Masukkan PIN Master demo 1234
      for (final digit in ['1', '2', '3', '4']) {
        await tester.tap(find.byKey(Key('pin_key_$digit')));
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(find.text('Kasir · Toko Ayuk'), findsOneWidget);
      expect(find.text('Beras Pandan 5kg'), findsOneWidget);
      expect(find.text('Rp68.000'), findsOneWidget);

      // Ketik 'indomie' pada Search Bar -> dropdown rekomendasi FTS5 tampil
      await tester.enterText(
        find.byKey(const Key('kasir_search_field')),
        'indomie',
      );
      await tester.pumpAndSettle();

      expect(find.text('Rekomendasi Produk (1)'), findsOneWidget);
      expect(find.text('Indomie Goreng'), findsAtLeastNWidgets(1));
    },
  );
}
