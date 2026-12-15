import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/local/daos/auth_dao.dart';
import '../../data/local/database_provider.dart';

/// Preferensi ukuran teks aplikasi yang tersimpan lokal di perangkat (`local_settings`).
enum UiTextScalePreference {
  normal(storageValue: 'normal', label: 'Normal', scaleFactor: 1.0),
  large(storageValue: 'large', label: 'Besar', scaleFactor: 1.12);

  const UiTextScalePreference({
    required this.storageValue,
    required this.label,
    required this.scaleFactor,
  });

  final String storageValue;
  final String label;
  final double scaleFactor;

  static UiTextScalePreference fromStorage(String? raw) {
    if (raw == large.storageValue) return large;
    return normal;
  }

  /// Menghitung [TextScaler] efektif yang menggabungkan skala sistem Android
  /// dengan preferensi aplikasi sambil menjaga batas aman anti-overflow.
  TextScaler resolveTextScaler(TextScaler platformScaler) {
    final platformFactor = platformScaler.scale(14.0) / 14.0;
    final combined = platformFactor * scaleFactor;
    final minFactor = this == large ? scaleFactor : 0.90;
    final maxFactor = this == large ? 1.30 : 1.25;
    return TextScaler.linear(combined.clamp(minFactor, maxFactor));
  }
}

/// Riverpod 3.x [Notifier] pengelola preferensi ukuran teks lokal perangkat.
class UiTextScaleNotifier extends Notifier<UiTextScalePreference> {
  bool _loaded = false;

  @override
  UiTextScalePreference build() {
    ref.watch(authDaoProvider);
    _loaded = false;
    Future<void>.microtask(_loadFromStorage);
    return UiTextScalePreference.normal;
  }

  Future<void> _loadFromStorage() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = await ref
          .read(authDaoProvider)
          .getSetting(LocalSettingKeys.uiTextScale);
      final parsed = UiTextScalePreference.fromStorage(raw);
      if (ref.mounted && state != parsed) {
        state = parsed;
      }
    } catch (_) {
      // Fallback aman ke Normal bila DB sedang ditutup saat tearDown test.
    }
  }

  /// Mengubah preferensi ukuran teks dan menyimpannya ke `local_settings`.
  Future<void> setPreference(UiTextScalePreference preference) async {
    _loaded = true;
    state = preference;
    await ref
        .read(authDaoProvider)
        .setSetting(LocalSettingKeys.uiTextScale, preference.storageValue);
  }
}

final uiTextScaleProvider =
    NotifierProvider<UiTextScaleNotifier, UiTextScalePreference>(
      UiTextScaleNotifier.new,
    );
