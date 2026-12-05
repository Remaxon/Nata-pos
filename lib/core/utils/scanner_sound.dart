import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Helper audio feedback untuk pemindaian barcode NATA POS.
///
/// Memutar bunyi beep "tit" singkat melalui Android native `ToneGenerator`
/// (`AudioManager.STREAM_MUSIC`) agar tetap terdengar jelas meskipun suara
/// sentuhan sistem dimatikan, dengan fallback aman ke [SystemSound].
abstract final class ScannerSound {
  static const MethodChannel _channel = MethodChannel(
    'com.nata.nata_pos/scanner_sound',
  );

  /// Memutar bunyi beep "tit" singkat saat barcode berhasil terbaca/masuk.
  static Future<void> playSuccessBeep() async {
    var played = false;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final ok = await _channel.invokeMethod<bool>('playBeep');
        played = ok == true;
      } on MissingPluginException {
        played = false;
      } on PlatformException {
        played = false;
      }
    }
    if (!played) {
      try {
        await SystemSound.play(SystemSoundType.click);
      } catch (_) {
        // Abaikan jika platform/headless test tidak mendukung audio.
      }
    }
  }
}
