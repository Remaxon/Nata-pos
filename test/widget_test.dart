import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nata_pos/data/local/app_database.dart';
import 'package:nata_pos/data/local/database_provider.dart';
import 'package:nata_pos/main.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('NataApp boots with Toko Ayuk seed and filters via FTS5',
      (WidgetTester tester) async {
    final testDb = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(testDb.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(testDb),
        ],
        child: const NataApp(),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Toko Ayuk · NATA POS'), findsOneWidget);
    expect(find.text('Beras Pandan 5kg'), findsOneWidget);
    expect(find.text('Rp68.000'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'indomie');
    await tester.pumpAndSettle();

    expect(find.text('Indomie Goreng'), findsOneWidget);
    expect(find.text('Beras Pandan 5kg'), findsNothing);
  });
}
