import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/scanner_sound.dart';

/// Scanner 1-kali tangkap untuk mengisi field Barcode pada Form Tambah/Edit Barang.
class BarcodeSingleScanScreen extends StatefulWidget {
  const BarcodeSingleScanScreen({super.key});

  @override
  State<BarcodeSingleScanScreen> createState() =>
      _BarcodeSingleScanScreenState();
}

class _BarcodeSingleScanScreenState extends State<BarcodeSingleScanScreen> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.unrestricted,
    autoZoom: true,
  );
  bool _torchOn = false;
  bool _captured = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_captured) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim();
      if (raw != null && raw.isNotEmpty) {
        _captured = true;
        unawaited(ScannerSound.playSuccessBeep());
        HapticFeedback.mediumImpact();
        Navigator.of(context).pop(raw);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: NataColors.textPrimary,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final layoutSize = constraints.biggest;
          final boxWidth = math.min(260.0, layoutSize.width * 0.85);
          final boxHeight = math.min(160.0, layoutSize.height * 0.55);
          final scanWindow = Rect.fromCenter(
            center: layoutSize.center(Offset.zero),
            width: boxWidth,
            height: boxHeight,
          );

          return Stack(
            fit: StackFit.expand,
            children: [
              MobileScanner(
                controller: _controller,
                scanWindow: scanWindow,
                scanWindowUpdateThreshold: 4.0,
                tapToFocus: true,
                onDetect: _onDetect,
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
                          'Izinkan akses Kamera di Pengaturan Aplikasi atau ketik kode barcode secara manual.',
                          textAlign: TextAlign.center,
                          style: NataTextStyles.caption.copyWith(
                            color: NataColors.primarySoft,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              Center(
                child: Container(
                  width: boxWidth,
                  height: boxHeight,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: NataColors.primary, width: 2.5),
                  ),
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          IconButton(
                            tooltip: 'Batal',
                            style: IconButton.styleFrom(
                              backgroundColor: NataColors.textPrimary,
                              foregroundColor: NataColors.surface,
                            ),
                            icon: const Icon(LucideIcons.arrowLeft, size: 20),
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: NataColors.primary,
                              borderRadius: BorderRadius.circular(
                                NataRadius.pill,
                              ),
                            ),
                            child: Text(
                              'Scan Barcode Produk',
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
                              _torchOn ? LucideIcons.zapOff : LucideIcons.zap,
                              size: 20,
                            ),
                            onPressed: () async {
                              try {
                                await _controller.toggleTorch();
                                if (mounted) {
                                  setState(() => _torchOn = !_torchOn);
                                }
                              } catch (_) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Senter tidak tersedia di perangkat ini.',
                                      ),
                                    ),
                                  );
                                }
                              }
                            },
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: NataColors.textPrimary,
                          borderRadius: BorderRadius.circular(NataRadius.pill),
                        ),
                        child: Text(
                          'Arahkan ke barcode untuk mengisi kode otomatis',
                          style: NataTextStyles.caption.copyWith(
                            color: NataColors.surface,
                          ),
                        ),
                      ),
                    ],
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
