import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/database_provider.dart';
import '../data/auth_repository.dart';
import '../providers/session_provider.dart';

/// Layar 05 — Login 2 Role (Master & pemilih akun Kasir) dengan PIN 4 digit
/// salted hash + lockout 30 detik setelah 5x salah + pemulihan PIN lokal.
class PinLoginScreen extends ConsumerStatefulWidget {
  const PinLoginScreen({super.key});

  @override
  ConsumerState<PinLoginScreen> createState() => _PinLoginScreenState();
}

class _PinLoginScreenState extends ConsumerState<PinLoginScreen> {
  String _selectedRole = UserRole.master;
  String? _selectedUserId;
  String _enteredPin = '';
  bool _verifying = false;
  String? _errorMessage;
  int _lockoutRemainingSeconds = 0;
  Timer? _lockoutTimer;

  @override
  void dispose() {
    _lockoutTimer?.cancel();
    super.dispose();
  }

  void _syncLockoutForUser(User? user) {
    _lockoutTimer?.cancel();
    if (user == null) {
      _lockoutRemainingSeconds = 0;
      return;
    }
    final remaining =
        ref.read(authRepositoryProvider).getRemainingLockoutSeconds(user);
    _lockoutRemainingSeconds = remaining;
    if (remaining > 0) {
      _errorMessage =
          'Terlalu banyak percobaan salah. Coba lagi dalam $remaining detik.';
      _startLockoutCountdown(user);
    }
  }

  void _startLockoutCountdown(User user) {
    _lockoutTimer?.cancel();
    _lockoutTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final nextRemaining = _lockoutRemainingSeconds - 1;
      if (nextRemaining <= 0) {
        timer.cancel();
        setState(() {
          _lockoutRemainingSeconds = 0;
          _errorMessage = null;
        });
      } else {
        setState(() {
          _lockoutRemainingSeconds = nextRemaining;
          _errorMessage =
              'Terlalu banyak percobaan salah. Coba lagi dalam $nextRemaining detik.';
        });
      }
    });
  }

  void _selectRole(String role, List<User> allUsers) {
    if (_selectedRole == role) return;
    final candidates = allUsers
        .where((u) => u.isActive && u.role == role)
        .toList();
    final nextUser = candidates.isNotEmpty ? candidates.first : null;

    setState(() {
      _selectedRole = role;
      _selectedUserId = nextUser?.userId;
      _enteredPin = '';
      _errorMessage = null;
      _syncLockoutForUser(nextUser);
    });
  }

  void _selectAccount(User user) {
    setState(() {
      _selectedUserId = user.userId;
      _enteredPin = '';
      _errorMessage = null;
      _syncLockoutForUser(user);
    });
  }

  Future<void> _onDigitTap(String digit, User? activeUser) async {
    if (_verifying || activeUser == null || _lockoutRemainingSeconds > 0) {
      return;
    }
    if (_enteredPin.length >= NataConstants.pinLength) return;

    final nextPin = '$_enteredPin$digit';
    setState(() {
      _enteredPin = nextPin;
      _errorMessage = null;
    });

    if (nextPin.length == NataConstants.pinLength) {
      await _verifyPin(activeUser, nextPin);
    }
  }

  void _onBackspace() {
    if (_verifying || _enteredPin.isEmpty) return;
    setState(() {
      _enteredPin = _enteredPin.substring(0, _enteredPin.length - 1);
    });
  }

  void _onClear() {
    if (_verifying) return;
    setState(() {
      _enteredPin = '';
      if (_lockoutRemainingSeconds == 0) {
        _errorMessage = null;
      }
    });
  }

  Future<void> _verifyPin(User targetUser, String pin) async {
    setState(() => _verifying = true);
    try {
      final result = await ref.read(sessionProvider.notifier).loginWithPin(
            userId: targetUser.userId,
            pin: pin,
          );
      if (!mounted) return;
      if (!result.isSuccess) {
        setState(() {
          _enteredPin = '';
          _errorMessage = result.message;
          if (result.failureReason == PinLoginFailureReason.lockedOut) {
            _lockoutRemainingSeconds = result.remainingLockoutSeconds;
            _startLockoutCountdown(targetUser);
          }
        });
      }
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  Future<void> _openForgotPinSheet(Store store) async {
    if (_selectedRole == UserRole.kasir) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Lupa PIN Kasir?'),
          content: const Text(
            'Untuk keamanan toko, reset PIN akun Kasir hanya dapat dilakukan oleh pemilik toko (Master) melalui menu Profil.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Mengerti'),
            ),
          ],
        ),
      );
      return;
    }

    final repo = ref.read(authRepositoryProvider);
    final question = await repo.getRecoveryQuestion() ??
        kDefaultRecoveryQuestions.first;
    if (!mounted) return;

    final answerController = TextEditingController();
    final newPinController = TextEditingController();
    String? sheetError;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                20,
                20,
                MediaQuery.viewInsetsOf(ctx).bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Pemulihan PIN Master Lokal',
                    style: NataTextStyles.headline,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    question,
                    style: NataTextStyles.body.copyWith(
                      color: NataColors.primaryDark,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (sheetError != null) ...[
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: NataColors.dangerBg,
                        borderRadius: BorderRadius.circular(NataRadius.input),
                      ),
                      child: Text(
                        sheetError!,
                        style: NataTextStyles.caption.copyWith(
                          color: NataColors.danger,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    controller: answerController,
                    decoration: const InputDecoration(
                      labelText: 'Jawaban Pemulihan *',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: newPinController,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    maxLength: NataConstants.pinLength,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'PIN Master Baru (4 Digit) *',
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () async {
                      final newPin = newPinController.text.trim();
                      if (!AuthRepository.isValidPinFormat(newPin)) {
                        setSheetState(
                          () => sheetError = 'PIN baru wajib 4 digit angka.',
                        );
                        return;
                      }
                      final ok = await repo.resetMasterPinWithRecovery(
                        storeId: store.storeId,
                        recoveryAnswer: answerController.text,
                        newPin: newPin,
                      );
                      if (!ctx.mounted) return;
                      if (!ok) {
                        setSheetState(
                          () => sheetError = 'Jawaban pemulihan tidak cocok.',
                        );
                        return;
                      }
                      Navigator.of(ctx).pop();
                      ref.invalidate(storeUsersProvider);
                      setState(() {
                        _lockoutTimer?.cancel();
                        _lockoutRemainingSeconds = 0;
                        _enteredPin = '';
                        _errorMessage = null;
                      });
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'PIN Master berhasil diperbarui. Silakan login dengan PIN baru.',
                            ),
                          ),
                        );
                      }
                    },
                    child: const Text('Reset PIN Master'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    answerController.dispose();
    newPinController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final store = session.store;
    final usersAsync = ref.watch(storeUsersProvider);

    return Scaffold(
      backgroundColor: NataColors.surface,
      body: usersAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: NataColors.primary),
        ),
        error: (err, _) => Center(
          child: Text(
            'Gagal memuat akun: $err',
            style: NataTextStyles.body.copyWith(color: NataColors.danger),
          ),
        ),
        data: (allUsers) {
          final roleUsers = allUsers
              .where((u) => u.isActive && u.role == _selectedRole)
              .toList();

          User? currentTarget;
          if (roleUsers.isNotEmpty) {
            currentTarget = roleUsers.firstWhere(
              (u) => u.userId == _selectedUserId,
              orElse: () => roleUsers.first,
            );
            if (_selectedUserId != currentTarget.userId) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted || currentTarget == null) return;
                setState(() {
                  _selectedUserId = currentTarget!.userId;
                  _syncLockoutForUser(currentTarget);
                });
              });
            }
          }

          final isLocked = _lockoutRemainingSeconds > 0;
          final isPro = store?.planType == PlanType.pro;

          return Column(
            children: [
              // Header Biru Solid #1D63ED + Toggle Role Master / Kasir
              Container(
                width: double.infinity,
                decoration: const BoxDecoration(
                  color: NataColors.primary,
                  borderRadius: BorderRadius.vertical(
                    bottom: Radius.circular(24),
                  ),
                ),
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
                    child: Column(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: NataColors.primaryDark,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            'N',
                            style: NataTextStyles.headline.copyWith(
                              fontSize: 22,
                              color: NataColors.surface,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          store?.storeName ?? 'NATA POS',
                          style: NataTextStyles.headline.copyWith(
                            color: NataColors.surface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Masuk ke akun toko & kasir Anda',
                          style: NataTextStyles.caption.copyWith(
                            color: NataColors.primarySoft,
                          ),
                        ),
                        const SizedBox(height: 14),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: NataColors.primaryDark,
                              borderRadius:
                                  BorderRadius.circular(NataRadius.button),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: _RoleToggleTab(
                                    key: const Key('role_toggle_master'),
                                    label: 'Master',
                                    icon: LucideIcons.shieldCheck,
                                    selected: _selectedRole == UserRole.master,
                                    onTap: () =>
                                        _selectRole(UserRole.master, allUsers),
                                  ),
                                ),
                                Expanded(
                                  child: _RoleToggleTab(
                                    key: const Key('role_toggle_kasir'),
                                    label: 'Kasir',
                                    icon: LucideIcons.user,
                                    selected: _selectedRole == UserRole.kasir,
                                    onTap: () =>
                                        _selectRole(UserRole.kasir, allUsers),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (session.statusMessage != null &&
                              _errorMessage == null) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: NataColors.primarySoft,
                                border:
                                    Border.all(color: NataColors.primaryBorder),
                                borderRadius:
                                    BorderRadius.circular(NataRadius.input),
                              ),
                              child: Text(
                                session.statusMessage!,
                                textAlign: TextAlign.center,
                                style: NataTextStyles.caption.copyWith(
                                  color: NataColors.primaryDark,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],

                          // Pemilih Pintasan Akun (Master atau daftar Kasir aktif)
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _selectedRole == UserRole.master
                                      ? 'Akun Master'
                                      : 'Pilih Akun Kasir',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NataTextStyles.title.copyWith(
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${roleUsers.length} akun aktif',
                                style: NataTextStyles.caption.copyWith(
                                  color: NataColors.textMuted,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          if (roleUsers.isEmpty)
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: NataColors.warningBg,
                                borderRadius:
                                    BorderRadius.circular(NataRadius.button),
                              ),
                              child: Text(
                                'Belum ada akun Kasir aktif. Masuk sebagai Master untuk membuat akun Kasir di Tab Profil.',
                                style: NataTextStyles.caption.copyWith(
                                  color: NataColors.warning,
                                ),
                              ),
                            )
                          else
                            SizedBox(
                              height: 70,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: roleUsers.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: 10),
                                itemBuilder: (context, index) {
                                  final account = roleUsers[index];
                                  final selected =
                                      account.userId == currentTarget?.userId;
                                  return _AccountChipCard(
                                    user: account,
                                    selected: selected,
                                    onTap: () => _selectAccount(account),
                                  );
                                },
                              ),
                            ),
                          const SizedBox(height: 16),

                          // Judul & 4 Indikator Titik PIN
                          Text(
                            currentTarget != null
                                ? 'Masukkan PIN: ${currentTarget.fullName}'
                                : 'Pilih akun untuk memasukkan PIN',
                            textAlign: TextAlign.center,
                            style: NataTextStyles.title,
                          ),
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: List.generate(
                              NataConstants.pinLength,
                              (index) {
                                final filled = index < _enteredPin.length;
                                return Container(
                                  key: Key('pin_dot_$index'),
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  width: 16,
                                  height: 16,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: isLocked
                                        ? NataColors.dangerBg
                                        : (filled
                                            ? NataColors.primary
                                            : NataColors.surface),
                                    border: Border.all(
                                      color: isLocked
                                          ? NataColors.danger
                                          : (filled
                                              ? NataColors.primary
                                              : NataColors.textMuted),
                                      width: 1.8,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          const SizedBox(height: 12),

                          // Pesan Error / Countdown Lockout 30 detik
                          if (_errorMessage != null) ...[
                            Container(
                              key: const Key('pin_error_banner'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: NataColors.dangerBg,
                                borderRadius:
                                    BorderRadius.circular(NataRadius.input),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    isLocked
                                        ? LucideIcons.lock
                                        : LucideIcons.circleAlert,
                                    size: 18,
                                    color: NataColors.danger,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      _errorMessage!,
                                      style: NataTextStyles.caption.copyWith(
                                        color: NataColors.danger,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                          ] else
                            const SizedBox(height: 6),

                          // Keypad Numerik Besar (>= 54dp per tombol)
                          _PinKeypad(
                            enabled: !isLocked &&
                                !_verifying &&
                                currentTarget != null,
                            onDigit: (d) => _onDigitTap(d, currentTarget),
                            onClear: _onClear,
                            onBackspace: _onBackspace,
                          ),
                          const SizedBox(height: 12),
                          if (store != null)
                            Center(
                              child: TextButton(
                                key: const Key('forgot_pin_button'),
                                onPressed: () => _openForgotPinSheet(store),
                                child: const Text('Lupa PIN?'),
                              ),
                            ),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: NataColors.primarySoft,
                              border:
                                  Border.all(color: NataColors.primaryBorder),
                              borderRadius:
                                  BorderRadius.circular(NataRadius.pill),
                            ),
                            child: Text(
                              isPro
                                  ? 'Cloud (Plan Pro) · Multi-Perangkat'
                                  : 'Offline (Plan Free) · 1 Perangkat',
                              textAlign: TextAlign.center,
                              style: NataTextStyles.caption.copyWith(
                                color: NataColors.primaryDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _RoleToggleTab extends StatelessWidget {
  const _RoleToggleTab({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: onTap,
      child: Container(
        height: 44,
        decoration: BoxDecoration(
          color: selected ? NataColors.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color: selected ? NataColors.primary : NataColors.surface,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NataTextStyles.body.copyWith(
                  fontWeight: FontWeight.w700,
                  color: selected ? NataColors.textPrimary : NataColors.surface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountChipCard extends StatelessWidget {
  const _AccountChipCard({
    required this.user,
    required this.selected,
    required this.onTap,
  });

  final User user;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final initial =
        user.fullName.isNotEmpty ? user.fullName[0].toUpperCase() : 'U';

    return InkWell(
      key: Key('account_card_${user.userId}'),
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minWidth: 164),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? NataColors.primarySoft : NataColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? NataColors.primary : NataColors.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor:
                  selected ? NataColors.primary : NataColors.background,
              child: Text(
                initial,
                style: NataTextStyles.title.copyWith(
                  color: selected ? NataColors.surface : NataColors.textSecondary,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.fullName,
                  style: NataTextStyles.body.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  user.role == UserRole.master ? 'Master' : 'Kasir',
                  style: NataTextStyles.caption.copyWith(
                    color: selected
                        ? NataColors.primaryDark
                        : NataColors.textMuted,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PinKeypad extends StatelessWidget {
  const _PinKeypad({
    required this.enabled,
    required this.onDigit,
    required this.onClear,
    required this.onBackspace,
  });

  final bool enabled;
  final ValueChanged<String> onDigit;
  final VoidCallback onClear;
  final VoidCallback onBackspace;

  @override
  Widget build(BuildContext context) {
    const rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
    ];

    return Column(
      children: [
        for (final row in rows) ...[
          Row(
            children: [
              for (var i = 0; i < row.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(
                  child: _KeypadButton(
                    key: Key('pin_key_${row[i]}'),
                    enabled: enabled,
                    onTap: () => onDigit(row[i]),
                    child: Text(
                      row[i],
                      style: NataTextStyles.headline.copyWith(
                        fontSize: 22,
                        fontFeatures: NataTextStyles.tabularFigures,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
        ],
        Row(
          children: [
            Expanded(
              child: _KeypadButton(
                key: const Key('pin_key_clear'),
                enabled: enabled,
                onTap: onClear,
                child: Text(
                  'C',
                  style: NataTextStyles.headline.copyWith(
                    fontSize: 20,
                    color: NataColors.textSecondary,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _KeypadButton(
                key: const Key('pin_key_0'),
                enabled: enabled,
                onTap: () => onDigit('0'),
                child: Text(
                  '0',
                  style: NataTextStyles.headline.copyWith(
                    fontSize: 22,
                    fontFeatures: NataTextStyles.tabularFigures,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _KeypadButton(
                key: const Key('pin_key_backspace'),
                enabled: enabled,
                onTap: onBackspace,
                child: const Icon(
                  LucideIcons.delete,
                  size: 22,
                  color: NataColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _KeypadButton extends StatelessWidget {
  const _KeypadButton({
    super.key,
    required this.enabled,
    required this.onTap,
    required this.child,
  });

  final bool enabled;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: enabled ? NataColors.surface : NataColors.background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(NataRadius.button),
        side: const BorderSide(color: NataColors.border, width: 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(NataRadius.button),
        onTap: enabled ? onTap : null,
        child: SizedBox(
          height: 56,
          child: Center(
            child: Opacity(
              opacity: enabled ? 1.0 : 0.45,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
