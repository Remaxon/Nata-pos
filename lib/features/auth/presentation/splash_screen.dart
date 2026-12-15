import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/nata_app_logo.dart';
import '../providers/session_provider.dart';

/// Layar 01 — Splash Screen (Biru Solid #1D63ED, ZERO Gradient) + cek sesi
/// `stores.plan_type` & `device_id`.
///
/// Transisi halus dari Android Native Launch Screen (yang juga menampilkan logo
/// NATA terpusat di atas `#1D63ED` solid) dengan animasi masuk fade + subtle scale.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entryController;
  late final Animation<double> _fadeAnim;
  late final Animation<double> _scaleAnim;

  @override
  void initState() {
    super.initState();
    _entryController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
    _fadeAnim = CurvedAnimation(
      parent: _entryController,
      curve: Curves.easeOutCubic,
    );
    _scaleAnim = Tween<double>(begin: 0.94, end: 1.0).animate(
      CurvedAnimation(parent: _entryController, curve: Curves.easeOutCubic),
    );
    _entryController.forward();

    Future<void>.microtask(() {
      if (!mounted) return;
      ref.read(sessionProvider.notifier).checkInitialSession();
    });
  }

  @override
  void dispose() {
    _entryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: NataColors.primary,
      body: SafeArea(
        // SizedBox.expand memastikan seluruh konten benar-benar terpusat horizontal
        // di seluruh ukuran layar HP maupun Tablet.
        child: SizedBox.expand(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: Column(
              mainAxisSize: MainAxisSize.max,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Spacer(),
                FadeTransition(
                  opacity: _fadeAnim,
                  child: ScaleTransition(
                    scale: _scaleAnim,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: NataColors.primaryDark,
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(
                              color: NataColors.primaryBorder.withValues(
                                alpha: 0.55,
                              ),
                              width: 1.5,
                            ),
                          ),
                          child: const NataAppLogo(
                            size: 84,
                            borderRadius: 20,
                            showBorder: false,
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          'NATA',
                          textAlign: TextAlign.center,
                          style: NataTextStyles.displayTotal.copyWith(
                            fontSize: 30,
                            letterSpacing: 2.0,
                            color: NataColors.surface,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Kasir Pintar & Manajemen Stok UMKM',
                          textAlign: TextAlign.center,
                          style: NataTextStyles.body.copyWith(
                            color: NataColors.primarySoft,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                SizedBox(
                  width: 148,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(NataRadius.pill),
                    child: const LinearProgressIndicator(
                      minHeight: 5,
                      backgroundColor: NataColors.primaryDark,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        NataColors.surface,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Memeriksa sesi perangkat...',
                  textAlign: TextAlign.center,
                  style: NataTextStyles.caption.copyWith(
                    color: NataColors.surface,
                  ),
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: NataColors.primaryDark,
                    borderRadius: BorderRadius.circular(NataRadius.pill),
                  ),
                  child: Text(
                    'Versi 1.0 · Offline-First POS',
                    textAlign: TextAlign.center,
                    style: NataTextStyles.caption.copyWith(
                      color: NataColors.primarySoft,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
