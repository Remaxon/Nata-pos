import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/constants/app_constants.dart';
import 'core/services/app_error_logger.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/presentation/cloud_account_screen.dart';
import 'features/auth/presentation/local_setup_screen.dart';
import 'features/auth/presentation/package_selection_screen.dart';
import 'features/auth/presentation/pin_login_screen.dart';
import 'features/auth/presentation/splash_screen.dart';
import 'features/auth/providers/session_provider.dart';
import 'features/cloud/config/supabase_config.dart';
import 'features/navigation/presentation/adaptive_shell_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppErrorLogger.instance.initialize();
  AppErrorLogger.instance.installGlobalHandlers();
  AppErrorLogger.instance.recordBreadcrumb('Aplikasi dimulai');
  SystemChrome.setSystemUIOverlayStyle(NataColors.statusBarLight);
  await SupabaseConfig.initializeIfConfigured();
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
      navigatorObservers: [NataErrorBreadcrumbObserver()],
      home: const AuthFlowGate(),
    );
  }
}

/// Gerbang alur utama NATA POS berdasarkan [sessionProvider] (Riverpod 3.x).
class AuthFlowGate extends ConsumerWidget {
  const AuthFlowGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stage = ref.watch(sessionProvider.select((s) => s.stage));

    return switch (stage) {
      AuthFlowStage.splash => const SplashScreen(),
      AuthFlowStage.packageSelection => const PackageSelectionScreen(),
      AuthFlowStage.localSetup => const LocalSetupScreen(),
      AuthFlowStage.cloudSetup => const CloudAccountScreen(),
      AuthFlowStage.pinLogin => const PinLoginScreen(),
      AuthFlowStage.authenticated => const AdaptiveShellScreen(),
    };
  }
}
