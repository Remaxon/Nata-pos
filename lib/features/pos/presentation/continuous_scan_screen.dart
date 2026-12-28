import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/scanner_sound.dart';
import '../../../data/local/database_provider.dart';
import '../../auth/providers/session_provider.dart';
import '../domain/barcode_debouncer.dart';
import '../providers/cart_provider.dart';
import 'widgets/checkout_sheet.dart';
import 'widgets/payment_success_sheet.dart';
import 'widgets/quick_add_product_sheet.dart';

/// Layar 09 — Mode Scan Barcode Berkelanjutan (**FR-05 / TC-02**):
/// - Kamera memindai terus-menerus tanpa menutup layar setelah scan berhasil.
/// - Debounce 2 detik untuk barcode sama (0 detik untuk barcode berbeda) + bunyi "tit" & haptic.
/// - Panel bawah menampilkan detail item + qty `+/-` dengan `SafeArea(top: false)`.
/// - Jika barcode belum terdaftar -> tampil kartu **"Tambah Produk Ini"**.
class ContinuousScanScreen extends ConsumerStatefulWidget {
  const ContinuousScanScreen({super.key, this.enableCamera = true});

  /// Dapat dimatikan saat widget testing tanpa kamera fisik.
  final bool enableCamera;

  @override
  ConsumerState<ContinuousScanScreen> createState() =>
      _ContinuousScanScreenState();
}

class _ContinuousScanScreenState extends ConsumerState<ContinuousScanScreen> {
  MobileScannerController? _scannerController;
  late final BarcodeDebouncer _debouncer;
  bool _torchOn = false;
  String? _lastScannedFeedback;
  bool _lastFeedbackIsError = false;
  String? _unknownBarcode;

  @override
  void initState() {
    super.initState();
    _debouncer = BarcodeDebouncer(clock: ref.read(clockProvider));
    if (widget.enableCamera) {
      _scannerController = MobileScannerController(
        detectionSpeed: DetectionSpeed.unrestricted,
        autoZoom: true,
      );
    }
  }

  @override
  void dispose() {
    _scannerController?.dispose();
    super.dispose();
  }

  Future<void> _handleBarcode(String rawCode) async {
    if (!_debouncer.shouldAccept(rawCode)) return;
    final code = rawCode.trim();
    final storeId = ref.read(sessionProvider).storeId;
    if (storeId == null) return;

    final productDao = ref.read(productDaoProvider);
    final found = await productDao.findByBarcode(storeId, code);
    if (!mounted) return;

    if (found == null) {
      HapticFeedback.lightImpact();
      setState(() {
        _unknownBarcode = code;
        _lastScannedFeedback = 'Barcode $code belum terdaftar.';
        _lastFeedbackIsError = true;
      });
      return;
    }

    final productWithUnits = await productDao.getProductWithUnits(
      found.productId,
    );
    if (!mounted || productWithUnits == null) return;

    final baseUnit = productWithUnits.baseUnitEntry;
    if (baseUnit == null) return;

    final result = ref
        .read(cartProvider.notifier)
        .addItem(product: productWithUnits.product, unit: baseUnit, qty: 1);

    if (result.isSuccess) {
      unawaited(ScannerSound.playSuccessBeep());
      HapticFeedback.mediumImpact();
      setState(() {
        _unknownBarcode = null;
        _lastScannedFeedback =
            '+1 ${productWithUnits.product.name} (${baseUnit.unitName})';
        _lastFeedbackIsError = false;
      });
    } else {
      HapticFeedback.heavyImpact();
      setState(() {
        _unknownBarcode = null;
        _lastScannedFeedback = result.errorMessage;
        _lastFeedbackIsError = true;
      });
    }
  }

  Future<void> _handleAddUnknownProduct() async {
    final code = _unknownBarcode;
    if (code == null) return;
    final created = await showQuickAddProductSheet(
      context: context,
      ref: ref,
      initialBarcode: code,
    );
    if (!mounted || created == null) return;
    final baseUnit = created.baseUnitEntry;
    if (baseUnit != null) {
      ref
          .read(cartProvider.notifier)
          .addItem(product: created.product, unit: baseUnit, qty: 1);
      setState(() {
        _unknownBarcode = null;
        _lastScannedFeedback =
            'Produk baru ditambahkan: ${created.product.name}';
        _lastFeedbackIsError = false;
      });
    }
  }

  Future<void> _confirmClearCart() async {
    final cart = ref.read(cartProvider);
    if (cart.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kosongkan Keranjang?'),
        content: Text(
          'Hapus ${cart.totalQty} item dari keranjang belanja saat ini?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Kosongkan'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      ref.read(cartProvider.notifier).clearCart();
    }
  }

  Future<void> _proceedToCheckout() async {
    final receipt = await showCheckoutSheet(context: context);
    if (!mounted || receipt == null) return;
    await showPaymentSuccessSheet(context: context, receipt: receipt);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);

    return Scaffold(
      backgroundColor: NataColors.textPrimary,
      body: Column(
        children: [
          // Area Kamera Live (atas)
          Expanded(
            flex: 5,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final layoutSize = constraints.biggest;
                final boxWidth = math.min(260.0, layoutSize.width * 0.85);
                final boxHeight = math.min(170.0, layoutSize.height * 0.72);
                final scanWindow = Rect.fromCenter(
                  center: layoutSize.center(Offset.zero),
                  width: boxWidth,
                  height: boxHeight,
                );

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    if (widget.enableCamera && _scannerController != null)
                      MobileScanner(
                        controller: _scannerController,
                        scanWindow: scanWindow,
                        scanWindowUpdateThreshold: 4.0,
                        tapToFocus: true,
                        onDetect: (capture) {
                          for (final barcode in capture.barcodes) {
                            final raw = barcode.rawValue;
                            if (raw != null && raw.trim().isNotEmpty) {
                              _handleBarcode(raw);
                              break;
                            }
                          }
                        },
                        errorBuilder: (context, error) {
                          return Container(
                            color: NataColors.textPrimary,
                            padding: const EdgeInsets.all(24),
                            alignment: Alignment.center,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  LucideIcons.cameraOff,
                                  size: 40,
                                  color: NataColors.surface,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'Kamera tidak dapat diakses',
                                  style: NataTextStyles.title.copyWith(
                                    color: NataColors.surface,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Izinkan akses Kamera di Pengaturan Aplikasi atau gunakan Search Bar di layar Kasir.',
                                  textAlign: TextAlign.center,
                                  style: NataTextStyles.caption.copyWith(
                                    color: NataColors.primarySoft,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      )
                    else
                      Container(
                        color: NataColors.textPrimary,
                        alignment: Alignment.center,
                        child: Text(
                          'Pratinjau Kamera Scanner',
                          style: NataTextStyles.body.copyWith(
                            color: NataColors.primarySoft,
                          ),
                        ),
                      ),

                    // Frame Bidik Barcode (selaras tepat dengan scanWindow)
                    Center(
                      child: Container(
                        width: boxWidth,
                        height: boxHeight,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: NataColors.primary,
                            width: 2.5,
                          ),
                        ),
                      ),
                    ),

                    // Top Bar Kamera: Kembali, Pill Scan Aktif, Flash/Torch
                    SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              IconButton(
                                tooltip: 'Kembali ke Kasir',
                                style: IconButton.styleFrom(
                                  backgroundColor: NataColors.textPrimary,
                                  foregroundColor: NataColors.surface,
                                ),
                                icon: const Icon(
                                  LucideIcons.arrowLeft,
                                  size: 20,
                                ),
                                onPressed: () => Navigator.of(context).pop(),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: NataColors.primary,
                                  borderRadius: BorderRadius.circular(
                                    NataRadius.pill,
                                  ),
                                ),
                                child: Text(
                                  'Scan Aktif',
                                  style: NataTextStyles.caption.copyWith(
                                    color: NataColors.surface,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: _torchOn
                                    ? 'Matikan Senter'
                                    : 'Nyalakan Senter',
                                style: IconButton.styleFrom(
                                  backgroundColor: _torchOn
                                      ? NataColors.primary
                                      : NataColors.textPrimary,
                                  foregroundColor: NataColors.surface,
                                ),
                                icon: Icon(
                                  _torchOn
                                      ? LucideIcons.zapOff
                                      : LucideIcons.zap,
                                  size: 20,
                                ),
                                onPressed: () async {
                                  try {
                                    await _scannerController?.toggleTorch();
                                    if (mounted) {
                                      setState(() => _torchOn = !_torchOn);
                                    }
                                  } catch (_) {
                                    if (mounted) {
                                      setState(() {
                                        _lastScannedFeedback =
                                            'Senter tidak tersedia di perangkat ini.';
                                        _lastFeedbackIsError = true;
                                      });
                                    }
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    // Petunjuk & Feedback Scan di bagian bawah area kamera
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 12,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_unknownBarcode != null)
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: NataColors.surface,
                                borderRadius: BorderRadius.circular(
                                  NataRadius.button,
                                ),
                                border: Border.all(color: NataColors.warning),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Barcode $_unknownBarcode belum terdaftar',
                                      style: NataTextStyles.caption.copyWith(
                                        color: NataColors.warning,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  FilledButton(
                                    key: const Key(
                                      'add_unknown_barcode_button',
                                    ),
                                    onPressed: _handleAddUnknownProduct,
                                    child: const Text('Tambah Produk Ini'),
                                  ),
                                ],
                              ),
                            )
                          else if (_lastScannedFeedback != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: _lastFeedbackIsError
                                    ? NataColors.dangerBg
                                    : NataColors.successBg,
                                borderRadius: BorderRadius.circular(
                                  NataRadius.pill,
                                ),
                              ),
                              child: Text(
                                _lastScannedFeedback!,
                                textAlign: TextAlign.center,
                                style: NataTextStyles.caption.copyWith(
                                  color: _lastFeedbackIsError
                                      ? NataColors.danger
                                      : NataColors.success,
                                ),
                              ),
                            )
                          else
                            Text(
                              'Arahkan kamera ke barcode produk (jeda 2 dtk anti-ganda)',
                              textAlign: TextAlign.center,
                              style: NataTextStyles.caption.copyWith(
                                color: NataColors.surface,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),

          // Panel Bawah Keranjang & Qty +/- (tanpa keluar kamera, Edge-to-Edge SafeArea)
          Expanded(
            flex: 5,
            child: Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                color: NataColors.surface,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Keranjang (${cart.totalQty})',
                              style: NataTextStyles.headline,
                            ),
                          ),
                          if (cart.isNotEmpty)
                            TextButton(
                              onPressed: _confirmClearCart,
                              child: const Text('Kosongkan'),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: cart.isEmpty
                            ? Center(
                                child: Text(
                                  'Scan barcode produk untuk langsung menambah ke keranjang.',
                                  textAlign: TextAlign.center,
                                  style: NataTextStyles.caption,
                                ),
                              )
                            : ListView.separated(
                                itemCount: cart.items.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 8),
                                itemBuilder: (context, index) {
                                  final item = cart.items[index];
                                  return Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: NataColors.background,
                                      borderRadius: BorderRadius.circular(
                                        NataRadius.button,
                                      ),
                                      border: Border.all(
                                        color: NataColors.border,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '${item.product.name} · ${item.unit.unitName}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: NataTextStyles.title
                                                    .copyWith(fontSize: 14),
                                              ),
                                              Text(
                                                formatRupiah(item.lineSubtotal),
                                                style: NataTextStyles.price,
                                              ),
                                            ],
                                          ),
                                        ),
                                        IconButton(
                                          onPressed: () => ref
                                              .read(cartProvider.notifier)
                                              .updateItemQty(
                                                item.key,
                                                item.qty - 1,
                                              ),
                                          icon: const Icon(
                                            LucideIcons.minus,
                                            size: 18,
                                          ),
                                        ),
                                        Text(
                                          '${item.qty}',
                                          style: NataTextStyles.title.copyWith(
                                            fontFeatures:
                                                NataTextStyles.tabularFigures,
                                          ),
                                        ),
                                        IconButton(
                                          onPressed: () {
                                            final res = ref
                                                .read(cartProvider.notifier)
                                                .updateItemQty(
                                                  item.key,
                                                  item.qty + 1,
                                                );
                                            if (!res.isSuccess && mounted) {
                                              setState(() {
                                                _lastScannedFeedback =
                                                    res.errorMessage;
                                                _lastFeedbackIsError = true;
                                              });
                                            }
                                          },
                                          icon: const Icon(
                                            LucideIcons.plus,
                                            size: 18,
                                            color: NataColors.primary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: cart.isEmpty ? null : _proceedToCheckout,
                        child: Text(
                          cart.isEmpty
                              ? 'Lanjutkan ke Pembayaran'
                              : 'Lanjutkan ke Pembayaran · ${formatRupiah(cart.totalAmount)}',
                        ),
                      ),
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
}
