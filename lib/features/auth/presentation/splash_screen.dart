import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../providers/session_provider.dart';

/// Layar 01 — Splash Screen (Biru Solid #1D63ED, ZERO Gradient) + cek sesi
/// `stores.plan_type` & `device_id`.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  @override
  void initState() {
    super.initState();
    Future<void>.microtask(() {
      if (!mounted) return;
      ref.read(sessionProvider.notifier).checkInitialSession();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: NataColors.primary,
      body: SafeArea(
        // SizedBox.expand memaksa Column mengisi lebar & tinggi penuh sehingga
        // seluruh konten benar-benar berada di tengah layar (bukan di pinggir).
        child: SizedBox.expand(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: Column(
              mainAxisSize: MainAxisSize.max,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Spacer(),
                // Lingkaran konsentris datar (tanpa gradien, sesuai Layar 01)
                Container(
                  width: 224,
                  height: 224,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: NataColors.primaryBorder.withValues(alpha: 0.45),
                      width: 1.5,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Container(
                    width: 164,
                    height: 164,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: NataColors.primaryBorder.withValues(alpha: 0.65),
                        width: 1.5,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            color: NataColors.primaryDark,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: NataColors.primaryBorder,
                              width: 1.5,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            'N',
                            style: NataTextStyles.displayTotal.copyWith(
                              fontSize: 34,
                              color: NataColors.surface,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'NATA',
                          style: NataTextStyles.displayTotal.copyWith(
                            fontSize: 28,
                            letterSpacing: 1.5,
                            color: NataColors.surface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Kasir Pintar & Manajemen Stok UMKM',
                  textAlign: TextAlign.center,
                  style: NataTextStyles.body.copyWith(
                    color: NataColors.surface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                SizedBox(
                  width: 140,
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
                  style: NataTextStyles.caption.copyWith(
                    color: NataColors.surface,
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Versi 1.0 · Offline-First POS',
                  style: NataTextStyles.caption.copyWith(
                    color: NataColors.primarySoft,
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
