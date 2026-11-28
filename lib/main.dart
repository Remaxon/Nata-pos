import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/constants/app_constants.dart';
import 'core/theme/app_theme.dart';
import 'features/pos/presentation/foundation_home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: NataApp()));
}

class NataApp extends StatelessWidget {
  const NataApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: NataConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: const FoundationHomeScreen(),
    );
  }
}
