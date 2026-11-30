import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';

/// Hasil operasi autentikasi Cloud Supabase (Email/Password atau Google Sign-In).
class CloudAuthResult {
  const CloudAuthResult._({
    required this.isSuccess,
    this.userId,
    this.email,
    this.message = '',
    this.isOAuthPending = false,
  });

  factory CloudAuthResult.success({
    required String? userId,
    required String? email,
    String message = '',
  }) {
    return CloudAuthResult._(
      isSuccess: true,
      userId: userId,
      email: email,
      message: message,
    );
  }

  factory CloudAuthResult.oauthStarted({
    String message =
        'Halaman login Google dibuka. Selesaikan autentikasi lalu kembali ke aplikasi.',
  }) {
    return CloudAuthResult._(
      isSuccess: true,
      isOAuthPending: true,
      message: message,
    );
  }

  factory CloudAuthResult.failure(String message) {
    return CloudAuthResult._(
      isSuccess: false,
      message: message,
    );
  }

  final bool isSuccess;
  final String? userId;
  final String? email;
  final String message;
  final bool isOAuthPending;
}

/// Abstraksi autentikasi Cloud agar mudah diuji tanpa panggilan jaringan langsung.
abstract interface class CloudAuthAdapter {
  bool get isConfigured;
  String? get currentUserId;
  String? get currentUserEmail;

  Future<CloudAuthResult> signUpWithEmail({
    required String email,
    required String password,
    Map<String, dynamic>? metadata,
  });

  Future<CloudAuthResult> signInWithEmail({
    required String email,
    required String password,
  });

  Future<CloudAuthResult> signInWithGoogle();

  Future<void> signOut();
}

/// Implementasi default memakai `supabase_flutter` (Email/Password & Google OAuth).
class SupabaseCloudAuthAdapter implements CloudAuthAdapter {
  const SupabaseCloudAuthAdapter();

  SupabaseClient? get _client =>
      SupabaseConfig.isInitialized ? Supabase.instance.client : null;

  @override
  bool get isConfigured => SupabaseConfig.isInitialized;

  @override
  String? get currentUserId => _client?.auth.currentUser?.id;

  @override
  String? get currentUserEmail => _client?.auth.currentUser?.email;

  @override
  Future<CloudAuthResult> signUpWithEmail({
    required String email,
    required String password,
    Map<String, dynamic>? metadata,
  }) async {
    final client = _client;
    if (client == null) {
      return CloudAuthResult.failure(
        'Konfigurasi Supabase belum dipasang (jalankan dengan --dart-define=SUPABASE_URL & SUPABASE_ANON_KEY).',
      );
    }

    try {
      final response = await client.auth.signUp(
        email: email.trim(),
        password: password,
        data: metadata,
      );
      final user = response.user;
      if (user == null) {
        return CloudAuthResult.failure(
          'Pendaftaran Cloud belum mengembalikan sesi pengguna. Periksa email verifikasi Anda.',
        );
      }
      return CloudAuthResult.success(
        userId: user.id,
        email: user.email ?? email.trim(),
        message: 'Akun Cloud Supabase berhasil didaftarkan.',
      );
    } on AuthException catch (e) {
      return CloudAuthResult.failure('Auth Supabase gagal: ${e.message}');
    } catch (e) {
      return CloudAuthResult.failure('Gagal mendaftar ke Supabase Cloud: $e');
    }
  }

  @override
  Future<CloudAuthResult> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final client = _client;
    if (client == null) {
      return CloudAuthResult.failure(
        'Konfigurasi Supabase belum dipasang (jalankan dengan --dart-define=SUPABASE_URL & SUPABASE_ANON_KEY).',
      );
    }

    try {
      final response = await client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      final user = response.user;
      if (user == null) {
        return CloudAuthResult.failure('Email atau kata sandi tidak valid.');
      }
      return CloudAuthResult.success(
        userId: user.id,
        email: user.email ?? email.trim(),
        message: 'Berhasil masuk ke akun Cloud Supabase.',
      );
    } on AuthException catch (e) {
      return CloudAuthResult.failure('Login gagal: ${e.message}');
    } catch (e) {
      return CloudAuthResult.failure('Gagal terhubung ke Supabase Cloud: $e');
    }
  }

  @override
  Future<CloudAuthResult> signInWithGoogle() async {
    final client = _client;
    if (client == null) {
      return CloudAuthResult.failure(
        'Konfigurasi Supabase belum dipasang untuk Google Sign-In.',
      );
    }

    try {
      final launched = await client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: SupabaseConfig.redirectUrl,
      );
      if (!launched) {
        return CloudAuthResult.failure(
          'Tidak dapat membuka browser untuk Google Sign-In.',
        );
      }
      return CloudAuthResult.oauthStarted();
    } on AuthException catch (e) {
      return CloudAuthResult.failure('Google Sign-In gagal: ${e.message}');
    } catch (e) {
      return CloudAuthResult.failure('Gagal memulai Google Sign-In: $e');
    }
  }

  @override
  Future<void> signOut() async {
    final client = _client;
    if (client == null) return;
    await client.auth.signOut();
  }
}

/// Layanan autentikasi Cloud NATA POS (Email/Password & Google Sign-In).
class CloudAuthService {
  CloudAuthService({CloudAuthAdapter? adapter})
      : _adapter = adapter ?? const SupabaseCloudAuthAdapter();

  final CloudAuthAdapter _adapter;

  bool get isConfigured => _adapter.isConfigured;
  String? get currentUserId => _adapter.currentUserId;
  String? get currentUserEmail => _adapter.currentUserEmail;
  bool get isSignedIn => _adapter.currentUserId != null;

  Future<CloudAuthResult> signUpWithEmail({
    required String email,
    required String password,
    String? storeName,
  }) {
    if (!email.trim().contains('@')) {
      return Future.value(
        CloudAuthResult.failure('Masukkan alamat email yang valid.'),
      );
    }
    if (password.length < 6) {
      return Future.value(
        CloudAuthResult.failure('Kata sandi minimal 6 karakter.'),
      );
    }
    return _adapter.signUpWithEmail(
      email: email.trim(),
      password: password,
      metadata: storeName != null ? {'store_name': storeName.trim()} : null,
    );
  }

  Future<CloudAuthResult> signInWithEmail({
    required String email,
    required String password,
  }) {
    if (!email.trim().contains('@')) {
      return Future.value(
        CloudAuthResult.failure('Masukkan alamat email yang valid.'),
      );
    }
    if (password.isEmpty) {
      return Future.value(
        CloudAuthResult.failure('Kata sandi wajib diisi.'),
      );
    }
    return _adapter.signInWithEmail(
      email: email.trim(),
      password: password,
    );
  }

  Future<CloudAuthResult> signInWithGoogle() => _adapter.signInWithGoogle();

  Future<void> signOut() => _adapter.signOut();
}
