import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import 'core/constants/app_constants.dart';
import 'core/providers/ui_preferences_provider.dart';
import 'core/services/app_error_logger.dart';
import 'core/theme/app_theme.dart';
import 'data/local/database_provider.dart';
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
  // 100% offline: gunakan font lokal yang di-bundle di assets/google_fonts/
  // agar google_fonts tidak pernah melakukan request HTTP saat runtime.
  GoogleFonts.config.allowRuntimeFetching = false;
  await AppErrorLogger.instance.initialize();
  AppErrorLogger.instance.installGlobalHandlers();
  AppErrorLogger.instance.recordBreadcrumb('Aplikasi dimulai');
  SystemChrome.setSystemUIOverlayStyle(NataColors.statusBarLight);
  if (NataFeatureFlags.enableProCloud) {
    await SupabaseConfig.initializeIfConfigured();
  }
  runApp(const ProviderScope(child: NataApp()));
}

class NataApp extends ConsumerWidget {
  const NataApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textScalePref = ref.watch(uiTextScaleProvider);

    return MaterialApp(
      title: NataConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      navigatorObservers: [NataErrorBreadcrumbObserver()],
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: textScalePref.resolveTextScaler(media.textScaler),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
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
    final offlineOnly = ref.watch(offlineOnlyProvider);

    return switch (stage) {
      AuthFlowStage.splash => const SplashScreen(),
      AuthFlowStage.packageSelection => const PackageSelectionScreen(),
      AuthFlowStage.localSetup => const LocalSetupScreen(),
      AuthFlowStage.cloudSetup =>
        offlineOnly ? const PackageSelectionScreen() : const CloudAccountScreen(),
      AuthFlowStage.pinLogin => const PinLoginScreen(),
      AuthFlowStage.authenticated => const AdaptiveShellScreen(),
    };
  }
}
