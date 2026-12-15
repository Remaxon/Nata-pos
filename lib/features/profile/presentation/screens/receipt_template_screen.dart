import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../data/local/database_provider.dart';
import '../../../auth/domain/rbac_guard.dart';
import '../../../auth/providers/session_provider.dart';
import '../../providers/profile_providers.dart';
import '../../services/bluetooth_device_service.dart';

/// Layar 22 — Pengaturan Template Struk Thermal (58mm 32 kolom / 80mm 48 kolom,
/// header, footer, toggle logo, & Live Preview monospace), Eksklusif Role Master.
class ReceiptTemplateScreen extends ConsumerStatefulWidget {
  const ReceiptTemplateScreen({super.key});

  @override
  ConsumerState<ReceiptTemplateScreen> createState() =>
      _ReceiptTemplateScreenState();
}

class _ReceiptTemplateScreenState extends ConsumerState<ReceiptTemplateScreen> {
  final _headerController = TextEditingController();
  final _footerController = TextEditingController();

  int _paperSize = NataConstants.paperSize58mm;
  bool _showLogo = false;
  bool _initializedLogo = false;
  bool _saving = false;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    final store = ref.read(sessionProvider).store;
    if (store != null) {
      _paperSize = store.paperSize;
      _headerController.text = store.receiptHeader.isNotEmpty
          ? store.receiptHeader
          : store.storeName.toUpperCase();
      _footerController.text = store.receiptFooter;
    }
    _loadShowLogo();
  }

  Future<void> _loadShowLogo() async {
    final value = await ref
        .read(profileRepositoryProvider)
        .getShowLogoOnReceipt();
    if (!mounted || _initializedLogo) return;
    setState(() {
      _showLogo = value;
      _initializedLogo = true;
    });
  }

  @override
  void dispose() {
    _headerController.dispose();
    _footerController.dispose();
    super.dispose();
  }

  Future<void> _saveTemplate() async {
    if (_saving) return;
    final session = ref.read(sessionProvider);
    final storeId = session.storeId;
    if (storeId == null || !RbacGuard.canAccessProfile(session.activeRole)) {
      return;
    }

    setState(() {
      _saving = true;
      _errorMsg = null;
    });

    try {
      final updatedStore = await ref
          .read(profileRepositoryProvider)
          .updateReceiptTemplate(
            storeId: storeId,
            actorRole: session.activeRole,
            paperSize: _paperSize,
            receiptHeader: _headerController.text,
            receiptFooter: _footerController.text,
            showLogoOnReceipt: _showLogo,
          );

      ref.read(sessionProvider.notifier).updateActiveStore(updatedStore);
      ref.invalidate(receiptShowLogoProvider);

      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Template struk ${_paperSize}mm berhasil disimpan.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorMsg = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (!RbacGuard.canAccessProfile(session.activeRole)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Akses Ditolak')),
        body: const Center(child: Text('Halaman ini khusus Role Master.')),
      );
    }

    final store = session.store;
    final previewLines = BluetoothDeviceService.buildReceiptPreviewLines(
      storeName: store?.storeName ?? 'TOKO NATA',
      address: store?.address ?? '',
      header: _headerController.text,
      footer: _footerController.text,
      paperSize: _paperSize,
      showLogo: _showLogo,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Template Struk / Nota')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Ukuran Kertas Thermal: 58mm (32 kolom) vs 80mm (48 kolom)
            Text('Ukuran Kertas Thermal', style: NataTextStyles.title),
            const SizedBox(height: 8),
            SegmentedButton<int>(
              key: const Key('paper_size_segmented'),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment<int>(
                  value: NataConstants.paperSize58mm,
                  label: Text('58 mm (32 kolom)'),
                ),
                ButtonSegment<int>(
                  value: NataConstants.paperSize80mm,
                  label: Text('80 mm (48 kolom)'),
                ),
              ],
              selected: {_paperSize},
              onSelectionChanged: (sel) {
                setState(() => _paperSize = sel.first);
              },
            ),
            const SizedBox(height: 14),

            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      key: const Key('receipt_header_field'),
                      controller: _headerController,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Header Struk',
                        hintText: 'Contoh: TOKO AYUK · Sembako & Gas',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('receipt_footer_field'),
                      controller: _footerController,
                      onChanged: (_) => setState(() {}),
                      maxLines: 2,
                      minLines: 1,
                      decoration: const InputDecoration(
                        labelText: 'Footer Struk',
                        hintText: 'Contoh: Terima kasih telah berbelanja!',
                      ),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      key: const Key('receipt_show_logo_switch'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'Tampilkan Logo Toko',
                        style: NataTextStyles.body.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        'Menampilkan banner logo toko di bagian atas struk.',
                        style: NataTextStyles.caption,
                      ),
                      value: _showLogo,
                      activeThumbColor: NataColors.primary,
                      onChanged: (v) => setState(() {
                        _showLogo = v;
                        _initializedLogo = true;
                      }),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Live Preview Struk Thermal (JetBrains Mono)
            Row(
              children: [
                const Icon(
                  LucideIcons.receiptText,
                  size: 18,
                  color: NataColors.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Live Preview Struk (${_paperSize}mm)',
                    style: NataTextStyles.title,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              key: const Key('receipt_live_preview_card'),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: NataColors.surface,
                borderRadius: BorderRadius.circular(NataRadius.card),
                border: Border.all(color: NataColors.primaryBorder, width: 1.5),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Text(
                  previewLines.join('\n'),
                  textScaler: TextScaler.noScaling,
                  style: NataTextStyles.receiptMono.copyWith(
                    fontSize: _paperSize == NataConstants.paperSize80mm
                        ? 11
                        : 12,
                  ),
                ),
              ),
            ),

            if (_errorMsg != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: NataColors.dangerBg,
                  borderRadius: BorderRadius.circular(NataRadius.input),
                ),
                child: Text(
                  _errorMsg!,
                  style: NataTextStyles.caption.copyWith(
                    color: NataColors.danger,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('save_receipt_template_button'),
              onPressed: _saving ? null : _saveTemplate,
              icon: _saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: NataColors.surface,
                      ),
                    )
                  : const Icon(LucideIcons.save, size: 18),
              label: Text(_saving ? 'Menyimpan...' : 'Simpan Template'),
            ),
          ],
        ),
      ),
    );
  }
}
