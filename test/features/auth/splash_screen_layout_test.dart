import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nata_pos/core/theme/app_theme.dart';
import 'package:nata_pos/data/local/app_database.dart';
import 'package:nata_pos/data/local/database_provider.dart';
import 'package:nata_pos/features/auth/presentation/splash_screen.dart';

void main() {
  for (final size in const [Size(411, 891), Size(360, 640), Size(800, 1280)]) {
    testWidgets(
      'Splash: seluruh konten center horizontal di ${size.width}x${size.height}',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [appDatabaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const SplashScreen(),
            ),
          ),
        );
        await tester.pump();

        final centerX = size.width / 2;
        for (final text in const [
          'NATA',
          'Kasir Pintar & Manajemen Stok UMKM',
          'Memeriksa sesi perangkat...',
          'Versi 1.0 · Offline-First POS',
        ]) {
          final rect = tester.getRect(find.text(text));
          expect(rect.center.dx, closeTo(centerX, 1.0), reason: text);
        }
        expect(
          tester.getRect(find.byType(LinearProgressIndicator)).center.dx,
          closeTo(centerX, 1.0),
        );
        expect(tester.takeException(), isNull);

        // Habiskan timer pengecekan sesi (650ms) selagi provider masih hidup.
        await tester.pump(const Duration(seconds: 2));
      },
    );
  }
}
