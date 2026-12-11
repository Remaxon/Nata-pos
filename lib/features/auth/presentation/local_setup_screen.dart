import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../data/auth_repository.dart';
import '../providers/session_provider.dart';

/// Layar First-Time Setup Lokal (Plan Free — 1 Perangkat Offline).
///
/// Mengumpulkan Nama Toko, Nama Pemilik (Master), PIN Master 4 digit, serta
/// pertanyaan & jawaban pemulihan lokal (disimpan sebagai salted SHA-256).
class LocalSetupScreen extends ConsumerStatefulWidget {
  const LocalSetupScreen({super.key});

  @override
  ConsumerState<LocalSetupScreen> createState() => _LocalSetupScreenState();
}

class _LocalSetupScreenState extends ConsumerState<LocalSetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _storeNameController = TextEditingController();
  final _ownerNameController = TextEditingController(text: 'Pemilik Toko');
  final _pinController = TextEditingController();
  final _confirmPinController = TextEditingController();
  final _recoveryAnswerController = TextEditingController();
  final _cashierNameController = TextEditingController();
  final _cashierPinController = TextEditingController();

  String _selectedQuestion = kDefaultRecoveryQuestions.first;
  bool _obscurePin = true;
  bool _addInitialCashier = false;
  bool _submitting = false;
  String? _errorMessage;

  @override
  void dispose() {
    _storeNameController.dispose();
    _ownerNameController.dispose();
    _pinController.dispose();
    _confirmPinController.dispose();
    _recoveryAnswerController.dispose();
    _cashierNameController.dispose();
    _cashierPinController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _submitting) return;
    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    try {
      await ref
          .read(sessionProvider.notifier)
          .completeSetup(
            storeName: _storeNameController.text,
            ownerName: _ownerNameController.text,
            masterPin: _pinController.text,
            recoveryQuestion: _selectedQuestion,
            recoveryAnswer: _recoveryAnswerController.text,
            planType: PlanType.free,
            initialCashierName: _addInitialCashier
                ? _cashierNameController.text
                : null,
            initialCashierPin: _addInitialCashier
                ? _cashierPinController.text
                : null,
          );
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceFirst(
            'Invalid argument(s): ',
            '',
          );
        });
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: NataColors.background,
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Kembali',
          icon: const Icon(LucideIcons.arrowLeft),
          onPressed: () =>
              ref.read(sessionProvider.notifier).goToPackageSelection(),
        ),
        title: const Text('Setup Toko (Plan Free)'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: NataColors.primarySoft,
                        border: Border.all(color: NataColors.primaryBorder),
                        borderRadius: BorderRadius.circular(NataRadius.card),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            LucideIcons.shieldCheck,
                            color: NataColors.primaryDark,
                            size: 22,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Mode Offline 1 Perangkat: seluruh data tersimpan lokal di SQLite HP ini tanpa perlu akun Cloud.',
                              style: NataTextStyles.caption.copyWith(
                                color: NataColors.primaryDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (_errorMessage != null) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: NataColors.dangerBg,
                          borderRadius: BorderRadius.circular(NataRadius.input),
                        ),
                        child: Text(
                          _errorMessage!,
                          style: NataTextStyles.caption.copyWith(
                            color: NataColors.danger,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Identitas Toko & PIN Master',
                              style: NataTextStyles.title,
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              key: const Key('setup_store_name_field'),
                              controller: _storeNameController,
                              textCapitalization: TextCapitalization.words,
                              decoration: const InputDecoration(
                                labelText: 'Nama Toko *',
                                hintText: 'Contoh: Toko Ayuk Sembako',
                              ),
                              validator: (v) {
                                if (v == null || v.trim().length < 2) {
                                  return 'Nama toko wajib diisi (min. 2 karakter)';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              key: const Key('setup_owner_name_field'),
                              controller: _ownerNameController,
                              textCapitalization: TextCapitalization.words,
                              decoration: const InputDecoration(
                                labelText: 'Nama Pemilik (Master) *',
                                hintText: 'Contoh: Ayuk',
                              ),
                              validator: (v) {
                                if (v == null || v.trim().length < 2) {
                                  return 'Nama pemilik wajib diisi';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              key: const Key('setup_master_pin_field'),
                              controller: _pinController,
                              obscureText: _obscurePin,
                              keyboardType: TextInputType.number,
                              maxLength: NataConstants.pinLength,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: InputDecoration(
                                labelText: 'Buat PIN Master (4 Digit) *',
                                hintText: '4 digit angka',
                                counterText: '',
                                suffixIcon: IconButton(
                                  tooltip: _obscurePin
                                      ? 'Tampilkan PIN'
                                      : 'Sembunyikan PIN',
                                  icon: Icon(
                                    _obscurePin
                                        ? LucideIcons.eye
                                        : LucideIcons.eyeOff,
                                    size: 20,
                                    color: NataColors.textMuted,
                                  ),
                                  onPressed: () => setState(
                                    () => _obscurePin = !_obscurePin,
                                  ),
                                ),
                              ),
                              validator: (v) {
                                if (v == null ||
                                    !AuthRepository.isValidPinFormat(v)) {
                                  return 'PIN Master wajib tepat 4 digit angka';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              key: const Key('setup_confirm_pin_field'),
                              controller: _confirmPinController,
                              obscureText: _obscurePin,
                              keyboardType: TextInputType.number,
                              maxLength: NataConstants.pinLength,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Konfirmasi PIN Master *',
                                hintText: 'Ulangi 4 digit PIN',
                                counterText: '',
                              ),
                              validator: (v) {
                                if (v != _pinController.text) {
                                  return 'Konfirmasi PIN tidak cocok';
                                }
                                return null;
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Pertanyaan Pemulihan Lokal',
                              style: NataTextStyles.title,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Dipakai jika Master lupa PIN saat mode offline.',
                              style: NataTextStyles.caption,
                            ),
                            const SizedBox(height: 12),
                            DropdownButtonFormField<String>(
                              key: const Key('setup_recovery_question_field'),
                              initialValue: _selectedQuestion,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Pilih Pertanyaan Pemulihan *',
                              ),
                              items: kDefaultRecoveryQuestions
                                  .map(
                                    (q) => DropdownMenuItem<String>(
                                      value: q,
                                      child: Text(
                                        q,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (value) {
                                if (value != null) {
                                  setState(() => _selectedQuestion = value);
                                }
                              },
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              key: const Key('setup_recovery_answer_field'),
                              controller: _recoveryAnswerController,
                              decoration: const InputDecoration(
                                labelText: 'Jawaban Pemulihan *',
                                hintText: 'Contoh: Jl. Merdeka',
                              ),
                              validator: (v) {
                                if (v == null || v.trim().length < 2) {
                                  return 'Jawaban pemulihan minimal 2 karakter';
                                }
                                return null;
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                'Sekalian buat 1 akun Kasir?',
                                style: NataTextStyles.title,
                              ),
                              subtitle: Text(
                                'Bisa juga ditambahkan nanti di Tab Profil Master.',
                                style: NataTextStyles.caption,
                              ),
                              value: _addInitialCashier,
                              activeThumbColor: NataColors.primary,
                              onChanged: (value) =>
                                  setState(() => _addInitialCashier = value),
                            ),
                            if (_addInitialCashier) ...[
                              const SizedBox(height: 10),
                              TextFormField(
                                controller: _cashierNameController,
                                textCapitalization: TextCapitalization.words,
                                decoration: const InputDecoration(
                                  labelText: 'Nama Kasir *',
                                  hintText: 'Contoh: Siti Rahayu',
                                ),
                                validator: (v) {
                                  if (!_addInitialCashier) return null;
                                  if (v == null || v.trim().length < 2) {
                                    return 'Nama kasir wajib diisi';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _cashierPinController,
                                obscureText: _obscurePin,
                                keyboardType: TextInputType.number,
                                maxLength: NataConstants.pinLength,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                                decoration: const InputDecoration(
                                  labelText: 'PIN Kasir (4 Digit) *',
                                  counterText: '',
                                ),
                                validator: (v) {
                                  if (!_addInitialCashier) return null;
                                  if (v == null ||
                                      !AuthRepository.isValidPinFormat(v)) {
                                    return 'PIN Kasir wajib tepat 4 digit angka';
                                  }
                                  return null;
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      key: const Key('setup_submit_button'),
                      onPressed: _submitting ? null : _submit,
                      child: Text(
                        _submitting
                            ? 'Menyimpan Pengaturan Toko...'
                            : 'Simpan & Masuk ke Login PIN',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
