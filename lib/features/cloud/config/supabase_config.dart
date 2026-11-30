import 'package:supabase_flutter/supabase_flutter.dart';

/// Konfigurasi koneksi Supabase Free untuk Plan Pro Cloud NATA POS.
///
/// Jalankan dengan `--dart-define`:
/// ```bash
/// flutter run \
///   --dart-define=SUPABASE_URL=https://xxxx.supabase.co \
///   --dart-define=SUPABASE_ANON_KEY=eyJhbGci...
/// ```
abstract final class SupabaseConfig {
  static const String url = String.fromEnvironment('SUPABASE_URL');
  static const String _publishableKeyEnv =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  static const String _anonKeyEnv =
      String.fromEnvironment('SUPABASE_ANON_KEY');
  static String get publishableKey =>
      _publishableKeyEnv.isNotEmpty ? _publishableKeyEnv : _anonKeyEnv;

  static const String redirectUrl = String.fromEnvironment(
    'SUPABASE_REDIRECT_URL',
    defaultValue: 'io.supabase.natapos://login-callback',
  );

  static bool get isConfigured => url.isNotEmpty && publishableKey.isNotEmpty;

  static bool _initialized = false;

  static bool get isInitialized => _initialized;

  /// Menginisialisasi `supabase_flutter` dengan aman apabila kredensial tersedia.
  /// Pada mode Plan Free offline tanpa kredensial, fungsi ini tidak melempar error.
  static Future<void> initializeIfConfigured() async {
    if (_initialized || !isConfigured) return;
    await Supabase.initialize(
      url: url,
      publishableKey: publishableKey,
    );
    _initialized = true;
  }
}
