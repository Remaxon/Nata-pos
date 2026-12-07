import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/services/local_media_storage_service.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../data/local/database_provider.dart';
import '../../../auth/domain/rbac_guard.dart';
import '../../../auth/providers/session_provider.dart';
import '../../data/profile_repository.dart';

/// Halaman Akun Toko & PIN Master (Eksklusif Role Master):
/// - Edit Nama Toko, Alamat, Telepon, Ambang Batas Stok Default
/// - Upload & Pratinjau Logo Toko lokal + Gambar QRIS Statis lokal offline
/// - Ubah PIN Master 4 digit (verifikasi PIN lama -> salted SHA-256 baru)
class StoreAccountScreen extends ConsumerStatefulWidget {
  const StoreAccountScreen({super.key});

  @override
  ConsumerState<StoreAccountScreen> createState() => _StoreAccountScreenState();
}

class _StoreAccountScreenState extends ConsumerState<StoreAccountScreen> {
  final _storeNameController = TextEditingController();
  final _addressController = TextEditingController();
  final _phoneController = TextEditingController();
  final _minStockController = TextEditingController();

  final _currentPinController = TextEditingController();
  final _newPinController = TextEditingController();
  final _confirmPinController = TextEditingController();

  String? _logoPath;
  String? _pendingLogoName;
  bool _clearLogo = false;
  String? _qrisPath;
  String? _pendingQrisName;
  bool _clearQris = false;

  bool _savingStore = false;
  bool _savingPin = false;
  String? _storeError;
  String? _pinError;

  @override
  void initState() {
    super.initState();
    final store = ref.read(sessionProvider).store;
    if (store != null) {
      _storeNameController.text = store.storeName;
      _addressController.text = store.address;
      _phoneController.text = store.phone;
      _minStockController.text = '${store.minStockDefault}';
      _logoPath = store.logoPath;
      _qrisPath = store.qrisImagePath;
    }
  }

  @override
  void dispose() {
    _storeNameController.dispose();
    _addressController.dispose();
    _phoneController.dispose();
    _minStockController.dispose();
    _currentPinController.dispose();
    _newPinController.dispose();
    _confirmPinController.dispose();
    super.dispose();
  }

  Future<void> _pickImage({required bool isQris}) async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.image,
      );
      if (result.isEmpty || !mounted) return;
      final picked = result.single;
      final path = picked.path;
      if (path == null || path.trim().isEmpty) {
        return;
      }
      setState(() {
        if (isQris) {
          _qrisPath = path;
          _pendingQrisName = picked.name;
          _clearQris = false;
        } else {
          _logoPath = path;
          _pendingLogoName = picked.name;
          _clearLogo = false;
        }
        _storeError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _storeError = 'Gagal memilih gambar: $e');
    }
  }

  Future<void> _saveStoreProfile() async {
    if (_savingStore) return;
    final session = ref.read(sessionProvider);
    final storeId = session.storeId;
    if (storeId == null || !RbacGuard.canAccessProfile(session.activeRole)) {
      return;
    }

    final minStock = int.tryParse(_minStockController.text.trim());
    if (minStock == null || minStock < 0) {
      setState(() {
        _storeError = 'Ambang batas stok menipis harus angka >= 0.';
      });
      return;
    }

    setState(() {
      _savingStore = true;
      _storeError = null;
    });

    try {
      final previousStore = session.store;
      final mediaStorage = ref.read(localMediaStorageServiceProvider);

      String? persistedLogoPath = _logoPath;
      if (!_clearLogo && _logoPath != null && _logoPath!.trim().isNotEmpty) {
        final isChanged = _logoPath != previousStore?.logoPath;
        if (isChanged) {
          persistedLogoPath = await mediaStorage.persistStoreImage(
            storeId: storeId,
            kind: StoreImageKind.logo,
            sourcePath: _logoPath,
            originalFileName: _pendingLogoName,
          );
        }
      }

      String? persistedQrisPath = _qrisPath;
      if (!_clearQris && _qrisPath != null && _qrisPath!.trim().isNotEmpty) {
        final isChanged = _qrisPath != previousStore?.qrisImagePath;
        if (isChanged) {
          persistedQrisPath = await mediaStorage.persistStoreImage(
            storeId: storeId,
            kind: StoreImageKind.qris,
            sourcePath: _qrisPath,
            originalFileName: _pendingQrisName,
          );
        }
      }

      final updated =
          await ref.read(profileRepositoryProvider).updateStoreProfile(
                storeId: storeId,
                actorRole: session.activeRole,
                storeName: _storeNameController.text,
                address: _addressController.text,
                phone: _phoneController.text,
                logoPath: persistedLogoPath,
                clearLogo: _clearLogo,
                qrisImagePath: persistedQrisPath,
                clearQris: _clearQris,
                minStockDefault: minStock,
              );

      // Hapus salinan lama di direktori permanen jika sudah diganti/dihapus
      if (previousStore?.logoPath != updated.logoPath) {
        await mediaStorage.deleteManagedImageIfUnused(
          previousStore?.logoPath,
          keepPath: updated.logoPath,
        );
      }
      if (previousStore?.qrisImagePath != updated.qrisImagePath) {
        await mediaStorage.deleteManagedImageIfUnused(
          previousStore?.qrisImagePath,
          keepPath: updated.qrisImagePath,
        );
      }

      ref.read(sessionProvider.notifier).updateActiveStore(updated);

      if (!mounted) return;
      setState(() {
        _savingStore = false;
        _logoPath = updated.logoPath;
        _qrisPath = updated.qrisImagePath;
        _pendingLogoName = null;
        _pendingQrisName = null;
        _clearLogo = false;
        _clearQris = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profil toko berhasil diperbarui.')),
      );
    } on ProfileActionException catch (e) {
      if (!mounted) return;
      setState(() {
        _savingStore = false;
        _storeError = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _savingStore = false;
        _storeError = 'Gagal menyimpan profil toko: $e';
      });
    }
  }

  Future<void> _changeMasterPin() async {
    if (_savingPin) return;
    final session = ref.read(sessionProvider);
    final userId = session.activeUserId;
    if (userId == null || !RbacGuard.canAccessProfile(session.activeRole)) {
      return;
    }

    final currentPin = _currentPinController.text.trim();
    final newPin = _newPinController.text.trim();
    final confirmPin = _confirmPinController.text.trim();

    if (newPin != confirmPin) {
      setState(() {
        _pinError = 'Konfirmasi PIN baru tidak cocok.';
      });
      return;
    }

    setState(() {
      _savingPin = true;
      _pinError = null;
    });

    try {
      await ref.read(profileRepositoryProvider).changeMasterPin(
            actorUserId: userId,
            actorRole: session.activeRole,
            currentPin: currentPin,
            newPin: newPin,
          );
      if (!mounted) return;
      _currentPinController.clear();
      _newPinController.clear();
      _confirmPinController.clear();
      setState(() => _savingPin = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('PIN Master berhasil diperbarui.')),
      );
    } on ProfileActionException catch (e) {
      if (!mounted) return;
      setState(() {
        _savingPin = false;
        _pinError = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _savingPin = false;
        _pinError = 'Gagal memperbarui PIN Master: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (!RbacGuard.canAccessProfile(session.activeRole)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Akses Ditolak')),
        body: const Center(
          child: Text('Halaman ini khusus Role Master.'),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Akun Toko & PIN Master'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Kartu Identitas Toko
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Identitas & Pengaturan Toko',
                        style: NataTextStyles.title),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('store_name_field'),
                      controller: _storeNameController,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Nama Toko *',
                        hintText: 'Contoh: Toko Ayuk',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('store_address_field'),
                      controller: _addressController,
                      textCapitalization: TextCapitalization.sentences,
                      maxLines: 2,
                      minLines: 1,
                      decoration: const InputDecoration(
                        labelText: 'Alamat Toko',
                        hintText: 'Contoh: Jl. Raya Kalinyamatan No. 12',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('store_phone_field'),
                      controller: _phoneController,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Nomor Telepon / WhatsApp Toko',
                        hintText: 'Contoh: 0812-3456-7890',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('store_min_stock_field'),
                      controller: _minStockController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Ambang Stok Menipis Default',
                        hintText: 'Contoh: 5',
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Divider(),
                    const SizedBox(height: 14),

                    // Upload Logo Toko Lokal
                    _LocalImagePickerRow(
                      title: 'Logo Toko (Lokal)',
                      subtitle:
                          'Ditampilkan di Profil & struk thermal jika opsi logo aktif.',
                      imagePath: _clearLogo ? null : _logoPath,
                      placeholderIcon: LucideIcons.store,
                      pickButtonKey: const Key('pick_logo_button'),
                      pickLabel: 'Pilih Logo',
                      onPick: () => _pickImage(isQris: false),
                      onClear: () => setState(() {
                        _logoPath = null;
                        _pendingLogoName = null;
                        _clearLogo = true;
                      }),
                    ),
                    const SizedBox(height: 14),
                    const Divider(),
                    const SizedBox(height: 14),

                    // Upload QRIS Statis Lokal Offline
                    _LocalImagePickerRow(
                      title: 'Gambar QRIS Statis (Offline)',
                      subtitle:
                          'Ditampilkan langsung ke pembeli saat kasir memilih metode bayar QRIS.',
                      imagePath: _clearQris ? null : _qrisPath,
                      placeholderIcon: LucideIcons.qrCode,
                      pickButtonKey: const Key('pick_qris_button'),
                      pickLabel: 'Upload QRIS',
                      onPick: () => _pickImage(isQris: true),
                      onClear: () => setState(() {
                        _qrisPath = null;
                        _pendingQrisName = null;
                        _clearQris = true;
                      }),
                    ),

                    if (_storeError != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: NataColors.dangerBg,
                          borderRadius:
                              BorderRadius.circular(NataRadius.input),
                        ),
                        child: Text(
                          _storeError!,
                          softWrap: true,
                          style: NataTextStyles.caption.copyWith(
                            color: NataColors.danger,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      key: const Key('save_store_profile_button'),
                      onPressed: _savingStore ? null : _saveStoreProfile,
                      icon: _savingStore
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: NataColors.surface,
                              ),
                            )
                          : const Icon(LucideIcons.save, size: 18),
                      label: Text(
                        _savingStore ? 'Menyimpan...' : 'Simpan Profil Toko',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Kartu Ubah PIN Master
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          LucideIcons.keyRound,
                          size: 18,
                          color: NataColors.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Ubah PIN Master (4 Digit)',
                            style: NataTextStyles.title,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'PIN Master digunakan untuk login pemilik, Void transaksi, dan konfirmasi pemulihan backup.',
                      softWrap: true,
                      style: NataTextStyles.caption,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('current_master_pin_field'),
                      controller: _currentPinController,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      maxLength: NataConstants.pinLength,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'PIN Master Saat Ini *',
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      key: const Key('new_master_pin_field'),
                      controller: _newPinController,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      maxLength: NataConstants.pinLength,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'PIN Master Baru (4 Digit) *',
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      key: const Key('confirm_master_pin_field'),
                      controller: _confirmPinController,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      maxLength: NataConstants.pinLength,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Konfirmasi PIN Baru *',
                        counterText: '',
                      ),
                    ),
                    if (_pinError != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: NataColors.dangerBg,
                          borderRadius:
                              BorderRadius.circular(NataRadius.input),
                        ),
                        child: Text(
                          _pinError!,
                          softWrap: true,
                          style: NataTextStyles.caption.copyWith(
                            color: NataColors.danger,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    OutlinedButton.icon(
                      key: const Key('change_master_pin_button'),
                      onPressed: _savingPin ? null : _changeMasterPin,
                      icon: const Icon(LucideIcons.shieldCheck, size: 18),
                      label: Text(
                        _savingPin ? 'Memperbarui...' : 'Perbarui PIN Master',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LocalImagePickerRow extends StatelessWidget {
  const _LocalImagePickerRow({
    required this.title,
    required this.subtitle,
    required this.imagePath,
    required this.placeholderIcon,
    required this.pickButtonKey,
    required this.pickLabel,
    required this.onPick,
    required this.onClear,
  });

  final String title;
  final String subtitle;
  final String? imagePath;
  final IconData placeholderIcon;
  final Key pickButtonKey;
  final String pickLabel;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final hasFile =
        imagePath != null && imagePath!.isNotEmpty && File(imagePath!).existsSync();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: NataColors.primarySoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: NataColors.primaryBorder),
              ),
              clipBehavior: Clip.antiAlias,
              alignment: Alignment.center,
              child: hasFile
                  ? Image.file(
                      File(imagePath!),
                      width: 60,
                      height: 60,
                      fit: BoxFit.cover,
                    )
                  : Icon(placeholderIcon, color: NataColors.primary, size: 26),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: NataTextStyles.title),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    softWrap: true,
                    style: NataTextStyles.caption,
                  ),
                  if (imagePath != null && imagePath!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'File: ${imagePath!.split(Platform.pathSeparator).last}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NataTextStyles.caption.copyWith(
                        color: NataColors.success,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: pickButtonKey,
                onPressed: onPick,
                icon: const Icon(LucideIcons.imagePlus, size: 16),
                label: Text(pickLabel),
              ),
            ),
            if (imagePath != null && imagePath!.isNotEmpty) ...[
              const SizedBox(width: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: NataColors.danger,
                  side: const BorderSide(color: NataColors.danger),
                ),
                onPressed: onClear,
                child: const Text('Hapus'),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
