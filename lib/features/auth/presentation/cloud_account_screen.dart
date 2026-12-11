import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/local/database_provider.dart';
import '../data/auth_repository.dart';
import '../providers/session_provider.dart';

/// Layar 03 & 04 — Daftar / Masuk Akun Toko (Plan Pro Cloud — `supabase_flutter`).
///
/// Mendukung Email/Password dan Google Sign-In melalui [CloudAuthService].
/// Apabila kredensial Supabase belum dipasang pada build lokal (`--dart-define`),
/// pendaftaran lokal Plan Pro tetap dapat dilanjutkan agar onboarding dapat diuji.
class CloudAccountScreen extends ConsumerStatefulWidget {
  const CloudAccountScreen({super.key});

  @override
  ConsumerState<CloudAccountScreen> createState() => _CloudAccountScreenState();
}

class _CloudAccountScreenState extends ConsumerState<CloudAccountScreen> {
  final _registerFormKey = GlobalKey<FormState>();
  final _loginFormKey = GlobalKey<FormState>();
  final _storeNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  final _pinController = TextEditingController();
  final _recoveryAnswerController = TextEditingController();

  bool _isRegisterTab = true;
  bool _obscurePassword = true;
  bool _submitting = false;
  String? _cloudError;
  String? _cloudInfo;

  @override
  void dispose() {
    _storeNameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _pinController.dispose();
    _recoveryAnswerController.dispose();
    super.dispose();
  }

  Future<void> _submitRegister() async {
    if (!_registerFormKey.currentState!.validate() || _submitting) return;
    setState(() {
      _submitting = true;
      _cloudError = null;
      _cloudInfo = null;
    });

    try {
      final offlineOnly = ref.read(offlineOnlyProvider);
      final cloudAuth = ref.read(cloudAuthServiceProvider);
      if (offlineOnly || !cloudAuth.isConfigured) {
        if (!mounted) return;
        setState(() {
          _submitting = false;
          _cloudError = 'Layanan Plan Pro Cloud belum tersedia pada versi ini. Silakan kembali dan gunakan Mode Free (Offline).';
        });
        return;
      }

      final authRes = await cloudAuth.signUpWithEmail(
        email: _emailController.text.trim(),
        password: _passwordController.text,
        storeName: _storeNameController.text.trim(),
      );
      if (!authRes.isSuccess) {
        if (!mounted) return;
        setState(() {
          _submitting = false;
          _cloudError = authRes.message;
        });
        return;
      }

      await ref
          .read(sessionProvider.notifier)
          .completeSetup(
            storeName: _storeNameController.text,
            ownerName: 'Master ${_storeNameController.text.trim()}',
            masterPin: _pinController.text,
            recoveryQuestion: kDefaultRecoveryQuestions.first,
            recoveryAnswer: _recoveryAnswerController.text,
            planType: PlanType.pro,
            cloudEmail: _emailController.text,
            phone: _phoneController.text,
          );
    } catch (e) {
      if (mounted) {
        setState(() => _cloudError = 'Gagal mendaftarkan akun Pro: $e');
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _submitEmailLogin() async {
    if (!_loginFormKey.currentState!.validate() || _submitting) return;
    setState(() {
      _submitting = true;
      _cloudError = null;
      _cloudInfo = null;
    });

    try {
      final cloudAuth = ref.read(cloudAuthServiceProvider);
      final res = await cloudAuth.signInWithEmail(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );
      if (!mounted) return;
      if (!res.isSuccess) {
        setState(() {
          _submitting = false;
          _cloudError = res.message;
        });
        return;
      }

      setState(() {
        _submitting = false;
        _cloudInfo =
            'Berhasil masuk sebagai ${res.email}. Lanjutkan ke tab Daftar untuk membuat PIN lokal perangkat ini atau sinkronkan dari Profil.';
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _cloudError = 'Login Cloud gagal: $e';
        });
      }
    }
  }

  Future<void> _submitGoogleSignIn() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _cloudError = null;
      _cloudInfo = null;
    });

    try {
      final res = await ref.read(cloudAuthServiceProvider).signInWithGoogle();
      if (!mounted) return;
      setState(() {
        _submitting = false;
        if (res.isSuccess) {
          _cloudInfo = res.message;
        } else {
          _cloudError = res.message;
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _cloudError = 'Google Sign-In gagal: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isSupabaseReady = ref.read(cloudAuthServiceProvider).isConfigured;

    return Scaffold(
      backgroundColor: NataColors.background,
      body: Column(
        children: [
          Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              color: NataColors.primary,
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Kembali',
                          style: IconButton.styleFrom(
                            backgroundColor: NataColors.surface,
                            foregroundColor: NataColors.primary,
                          ),
                          icon: const Icon(LucideIcons.arrowLeft, size: 20),
                          onPressed: () => ref
                              .read(sessionProvider.notifier)
                              .goToPackageSelection(),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Akun Toko (Plan Pro)',
                                style: NataTextStyles.headline.copyWith(
                                  color: NataColors.surface,
                                ),
                              ),
                              Text(
                                _isRegisterTab
                                    ? 'Daftar akun Supabase Cloud & PIN Master'
                                    : 'Masuk dengan Email atau Google',
                                style: NataTextStyles.caption.copyWith(
                                  color: NataColors.primarySoft,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: NataColors.primaryDark,
                        borderRadius: BorderRadius.circular(NataRadius.button),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _SegmentButton(
                              label: 'Daftar',
                              selected: _isRegisterTab,
                              onTap: () => setState(() {
                                _isRegisterTab = true;
                                _cloudError = null;
                                _cloudInfo = null;
                              }),
                            ),
                          ),
                          Expanded(
                            child: _SegmentButton(
                              label: 'Masuk',
                              selected: !_isRegisterTab,
                              onTap: () => setState(() {
                                _isRegisterTab = false;
                                _cloudError = null;
                                _cloudInfo = null;
                              }),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_cloudError != null) ...[
                        Container(
                          key: const Key('cloud_auth_error_banner'),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: NataColors.dangerBg,
                            borderRadius: BorderRadius.circular(
                              NataRadius.button,
                            ),
                            border: Border.all(color: NataColors.danger),
                          ),
                          child: Text(
                            _cloudError!,
                            softWrap: true,
                            style: NataTextStyles.caption.copyWith(
                              color: NataColors.danger,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (_cloudInfo != null) ...[
                        Container(
                          key: const Key('cloud_auth_info_banner'),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: NataColors.successBg,
                            borderRadius: BorderRadius.circular(
                              NataRadius.button,
                            ),
                            border: Border.all(color: NataColors.success),
                          ),
                          child: Text(
                            _cloudInfo!,
                            softWrap: true,
                            style: NataTextStyles.caption.copyWith(
                              color: NataColors.success,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      _isRegisterTab
                          ? _buildRegisterForm(isSupabaseReady)
                          : _buildLoginCloudForm(isSupabaseReady),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRegisterForm(bool isSupabaseReady) {
    return Form(
      key: _registerFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _storeNameController,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Nama Toko *',
              hintText: 'Contoh: Toko Ayuk Sembako',
            ),
            validator: (v) => (v == null || v.trim().length < 2)
                ? 'Nama toko wajib diisi'
                : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'Email Pemilik *',
              hintText: 'tokoayuk@gmail.com',
            ),
            validator: (v) => (v == null || !v.contains('@'))
                ? 'Masukkan email yang valid'
                : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Nomor WhatsApp / Telepon *',
              hintText: '0812-3456-7890',
            ),
            validator: (v) => (v == null || v.trim().length < 8)
                ? 'Nomor telepon minimal 8 digit'
                : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            decoration: InputDecoration(
              labelText: 'Kata Sandi Cloud *',
              suffixIcon: IconButton(
                icon: Icon(
                  _obscurePassword ? LucideIcons.eye : LucideIcons.eyeOff,
                  size: 20,
                  color: NataColors.textMuted,
                ),
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
            validator: (v) => (v == null || v.length < 6)
                ? 'Kata sandi minimal 6 karakter'
                : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _pinController,
            keyboardType: TextInputType.number,
            maxLength: NataConstants.pinLength,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'Buat PIN Master (4 Digit) *',
              counterText: '',
            ),
            validator: (v) => (v == null || !AuthRepository.isValidPinFormat(v))
                ? 'PIN Master wajib tepat 4 digit angka'
                : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _recoveryAnswerController,
            decoration: InputDecoration(
              labelText:
                  'Jawaban Pemulihan (${kDefaultRecoveryQuestions.first}) *',
              hintText: 'Contoh: Jl. Merdeka',
            ),
            validator: (v) => (v == null || v.trim().length < 2)
                ? 'Jawaban pemulihan wajib diisi'
                : null,
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: NataColors.primarySoft,
              border: Border.all(color: NataColors.primaryBorder),
              borderRadius: BorderRadius.circular(NataRadius.button),
            ),
            child: Text(
              isSupabaseReady
                  ? 'Supabase Cloud aktif. Akun akan didaftarkan ke Supabase Auth & sinkronisasi outbox langsung berjalan.'
                  : 'Layanan Cloud Plan Pro belum aktif pada versi ini. Silakan gunakan Mode Free (Offline).',
              softWrap: true,
              style: NataTextStyles.caption.copyWith(
                color: NataColors.primaryDark,
              ),
            ),
          ),
          const SizedBox(height: 18),
          FilledButton(
            key: const Key('cloud_register_submit_button'),
            onPressed: _submitting ? null : _submitRegister,
            child: Text(
              _submitting ? 'Menyiapkan Akun Toko...' : 'Daftar Akun Toko Pro',
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('cloud_register_google_button'),
            onPressed: _submitting ? null : _submitGoogleSignIn,
            icon: const Icon(LucideIcons.globe, size: 18),
            label: const Text('Daftar dengan Google'),
          ),
        ],
      ),
    );
  }

  Widget _buildLoginCloudForm(bool isSupabaseReady) {
    return Form(
      key: _loginFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          TextFormField(
            key: const Key('cloud_login_email_field'),
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'Email Pemilik Toko *',
              hintText: 'tokoayuk@gmail.com',
            ),
            validator: (v) => (v == null || !v.contains('@'))
                ? 'Masukkan alamat email yang valid'
                : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const Key('cloud_login_password_field'),
            controller: _passwordController,
            obscureText: _obscurePassword,
            decoration: InputDecoration(
              labelText: 'Kata Sandi *',
              suffixIcon: IconButton(
                icon: Icon(
                  _obscurePassword ? LucideIcons.eye : LucideIcons.eyeOff,
                  size: 20,
                  color: NataColors.textMuted,
                ),
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
            validator: (v) =>
                (v == null || v.isEmpty) ? 'Kata sandi wajib diisi' : null,
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('cloud_login_submit_button'),
            onPressed: _submitting ? null : _submitEmailLogin,
            child: Text(_submitting ? 'Memproses...' : 'Masuk ke Toko Cloud'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const Key('cloud_google_signin_button'),
            onPressed: _submitting ? null : _submitGoogleSignIn,
            icon: const Icon(LucideIcons.globe, size: 18),
            label: const Text('Masuk dengan Google'),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: NataColors.primarySoft,
              border: Border.all(color: NataColors.primaryBorder),
              borderRadius: BorderRadius.circular(NataRadius.button),
            ),
            child: Text(
              isSupabaseReady
                  ? 'Terhubung ke Supabase Auth (Email/Password & Google OAuth). Sinkronisasi stok memakai RPC apply_stock_delta.'
                  : 'Layanan Cloud Plan Pro belum aktif pada versi ini. Silakan kembali dan gunakan Mode Free (Offline).',
              softWrap: true,
              style: NataTextStyles.caption.copyWith(
                color: NataColors.primaryDark,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: onTap,
      child: Container(
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? NataColors.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(
          label,
          style: NataTextStyles.body.copyWith(
            fontWeight: FontWeight.w700,
            color: selected ? NataColors.textPrimary : NataColors.surface,
          ),
        ),
      ),
    );
  }
}
