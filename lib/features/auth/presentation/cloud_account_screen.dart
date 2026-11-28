import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../data/auth_repository.dart';
import '../providers/session_provider.dart';

/// Layar 03 & 04 — Daftar / Masuk Akun Toko (Plan Pro Cloud).
///
/// Menyimpan `plan_type = 'PRO'` dan `cloud_account_email` secara lokal agar
/// alur onboarding penuh dapat dijalankan sekarang; sinkronisasi Supabase Cloud
/// aktif pada Tahap 5.
class CloudAccountScreen extends ConsumerStatefulWidget {
  const CloudAccountScreen({super.key});

  @override
  ConsumerState<CloudAccountScreen> createState() => _CloudAccountScreenState();
}

class _CloudAccountScreenState extends ConsumerState<CloudAccountScreen> {
  final _registerFormKey = GlobalKey<FormState>();
  final _storeNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  final _pinController = TextEditingController();
  final _recoveryAnswerController = TextEditingController();

  bool _isRegisterTab = true;
  bool _obscurePassword = true;
  bool _submitting = false;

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
    setState(() => _submitting = true);
    try {
      await ref.read(sessionProvider.notifier).completeSetup(
            storeName: _storeNameController.text,
            ownerName: 'Master ${_storeNameController.text.trim()}',
            masterPin: _pinController.text,
            recoveryQuestion: kDefaultRecoveryQuestions.first,
            recoveryAnswer: _recoveryAnswerController.text,
            planType: PlanType.pro,
            cloudEmail: _emailController.text,
            phone: _phoneController.text,
          );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _showCloudStage5Info() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Login Cloud lintas perangkat (Supabase Auth) akan diaktifkan penuh pada Tahap 5. Gunakan tab Daftar untuk menyiapkan toko Pro secara lokal.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
                                    ? 'Buat akun baru untuk sinkronisasi Cloud'
                                    : 'Masuk untuk memuat data & akun kasir',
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
                              onTap: () =>
                                  setState(() => _isRegisterTab = true),
                            ),
                          ),
                          Expanded(
                            child: _SegmentButton(
                              label: 'Masuk',
                              selected: !_isRegisterTab,
                              onTap: () =>
                                  setState(() => _isRegisterTab = false),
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
                  child: _isRegisterTab
                      ? _buildRegisterForm()
                      : _buildLoginCloudForm(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRegisterForm() {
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
            validator: (v) =>
                (v == null || v.trim().length < 2) ? 'Nama toko wajib diisi' : null,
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
              labelText: 'Jawaban Pemulihan (${kDefaultRecoveryQuestions.first}) *',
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
              'PIN Master dipakai untuk akses penuh toko. Sinkronisasi otomatis ke Supabase Cloud aktif penuh pada Tahap 5.',
              style: NataTextStyles.caption.copyWith(
                color: NataColors.primaryDark,
              ),
            ),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _submitting ? null : _submitRegister,
            child: Text(
              _submitting ? 'Menyiapkan Akun Toko...' : 'Daftar Akun Toko',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoginCloudForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        TextFormField(
          controller: _emailController,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'Email atau No. Telepon *',
            hintText: 'tokoayuk@gmail.com',
          ),
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _passwordController,
          obscureText: _obscurePassword,
          decoration: const InputDecoration(
            labelText: 'Kata Sandi *',
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _showCloudStage5Info,
          child: const Text('Masuk ke Toko'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _showCloudStage5Info,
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
            'Sinkronisasi Otomatis Cloud (Supabase Auth + Outbox Sync) akan terhubung penuh pada Tahap 5.',
            style: NataTextStyles.caption.copyWith(
              color: NataColors.primaryDark,
            ),
          ),
        ),
      ],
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
