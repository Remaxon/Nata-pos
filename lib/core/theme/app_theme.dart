import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_constants.dart';

export '../utils/currency_formatter.dart' show formatRupiah, parseRupiah;

/// Whitelist warna resmi NATA POS (Biru Solid, ZERO Gradient, WCAG AA/AAA).
/// Mengacu penuh pada `docs/DESIGN_SYSTEM.md`.
abstract final class NataColors {
  static const SystemUiOverlayStyle statusBarLight = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
  );
  static const Color primary = Color(0xFF1D63ED);
  static const Color primaryDark = Color(0xFF1E40AF);
  static const Color primarySoft = Color(0xFFEFF6FF);
  static const Color primaryBorder = Color(0xFFBFDBFE);

  static const Color background = Color(0xFFF8FAFC);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color border = Color(0xFFE2E8F0);

  static const Color textPrimary = Color(0xFF0F172A);
  static const Color textSecondary = Color(0xFF475569);
  static const Color textMuted = Color(0xFF64748B);

  static const Color success = Color(0xFF166534);
  static const Color successBg = Color(0xFFDCFCE7);

  static const Color warning = Color(0xFF92400E);
  static const Color warningBg = Color(0xFFFEF3C7);

  static const Color danger = Color(0xFF991B1B);
  static const Color dangerBg = Color(0xFFFEE2E2);
}

/// Konstanta radius komponen sesuai `docs/DESIGN_SYSTEM.md`.
abstract final class NataRadius {
  static const double card = 16.0;
  static const double bottomSheet = 16.0;
  static const double button = 12.0;
  static const double input = 10.0;
  static const double pill = 999.0;
}

/// Konstanta tipografi NATA POS berbasis `Plus Jakarta Sans` & angka tabular.
abstract final class NataTextStyles {
  static const List<FontFeature> tabularFigures = [
    FontFeature.tabularFigures(),
  ];

  static const List<String> _fallbackFonts = ['Inter', 'Roboto'];

  static TextStyle _base({
    required double fontSize,
    required FontWeight fontWeight,
    required Color color,
    double? height,
    List<FontFeature>? fontFeatures,
  }) {
    return TextStyle(
      fontFamily: 'PlusJakartaSans',
      fontFamilyFallback: _fallbackFonts,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
      fontFeatures: fontFeatures,
    );
  }

  /// Total Tagihan, Laba Bersih (`24sp`, `w800`, tabular).
  static TextStyle get displayTotal => _base(
        fontSize: 24,
        fontWeight: FontWeight.w800,
        color: NataColors.textPrimary,
        height: 1.2,
        fontFeatures: tabularFigures,
      );

  /// Judul AppBar & Bottom Sheet (`18sp`, `w700`).
  static TextStyle get headline => _base(
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: NataColors.textPrimary,
        height: 1.3,
      );

  /// Nama Produk, Nomor Struk (`15sp`, `w700`).
  static TextStyle get title => _base(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: NataColors.textPrimary,
        height: 1.35,
      );

  /// Harga Produk tebal (`15sp`, `w700`, `#0F172A`, tabular).
  static TextStyle get price => _base(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: NataColors.textPrimary,
        height: 1.3,
        fontFeatures: tabularFigures,
      );

  /// Teks form, deskripsi, item struk (`13.5sp`, `w500`).
  static TextStyle get body => _base(
        fontSize: 13.5,
        fontWeight: FontWeight.w500,
        color: NataColors.textPrimary,
        height: 1.45,
      );

  /// Teks sekunder / info stok / tanggal (`12sp` minimum, `w600`).
  static TextStyle get caption => _base(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: NataColors.textSecondary,
        height: 1.35,
      );

  /// Teks angka tabular ukuran body (subtotal baris, qty, nominal kecil).
  static TextStyle get bodyTabular => body.copyWith(
        fontFeatures: tabularFigures,
      );

  /// Teks pratinjau struk thermal 58/80mm (`JetBrains Mono` / `monospace`).
  static TextStyle get receiptMono => const TextStyle(
        fontFamily: 'JetBrainsMono',
        fontFamilyFallback: ['monospace'],
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: NataColors.textPrimary,
        height: 1.4,
        fontFeatures: tabularFigures,
      );
}

/// Tema global NATA POS: Biru Solid `#1D63ED`, ZERO gradient, kontras WCAG AA+.
abstract final class AppTheme {
  static ThemeData light() {
    GoogleFonts.config.allowRuntimeFetching = false;
    const colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: NataColors.primary,
      onPrimary: NataColors.surface,
      primaryContainer: NataColors.primarySoft,
      onPrimaryContainer: NataColors.primaryDark,
      secondary: NataColors.primaryDark,
      onSecondary: NataColors.surface,
      secondaryContainer: NataColors.primarySoft,
      onSecondaryContainer: NataColors.primaryDark,
      tertiary: NataColors.success,
      onTertiary: NataColors.surface,
      tertiaryContainer: NataColors.successBg,
      onTertiaryContainer: NataColors.success,
      error: NataColors.danger,
      onError: NataColors.surface,
      errorContainer: NataColors.dangerBg,
      onErrorContainer: NataColors.danger,
      surface: NataColors.surface,
      onSurface: NataColors.textPrimary,
      onSurfaceVariant: NataColors.textSecondary,
      outline: NataColors.border,
      outlineVariant: NataColors.border,
      shadow: Colors.transparent,
      scrim: Color(0x730F172A),
      inverseSurface: NataColors.textPrimary,
      onInverseSurface: NataColors.surface,
      inversePrimary: NataColors.primaryBorder,
    );

    final textTheme = TextTheme(
      displaySmall: NataTextStyles.displayTotal,
      headlineSmall: NataTextStyles.headline,
      titleMedium: NataTextStyles.title,
      titleSmall: NataTextStyles.title.copyWith(fontSize: 14),
      bodyLarge: NataTextStyles.body,
      bodyMedium: NataTextStyles.body,
      bodySmall: NataTextStyles.caption,
      labelLarge: NataTextStyles.body.copyWith(fontWeight: FontWeight.w700),
      labelMedium: NataTextStyles.caption,
      labelSmall: NataTextStyles.caption,
    );

    final primaryButtonStyle = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(
        Size(NataConstants.minTouchTarget, NataConstants.minTouchTarget),
      ),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      ),
      elevation: const WidgetStatePropertyAll(0),
      shadowColor: const WidgetStatePropertyAll(Colors.transparent),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(NataRadius.button),
        ),
      ),
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return NataColors.border;
        }
        if (states.contains(WidgetState.pressed)) {
          return NataColors.primaryDark;
        }
        return NataColors.primary;
      }),
      foregroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return NataColors.textMuted;
        }
        return NataColors.surface;
      }),
      textStyle: WidgetStatePropertyAll(
        NataTextStyles.title.copyWith(
          fontSize: 14,
          color: NataColors.surface,
        ),
      ),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: NataColors.background,
      canvasColor: NataColors.surface,
      dividerColor: NataColors.border,
      shadowColor: Colors.transparent,
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: NataColors.primary,
        foregroundColor: NataColors.surface,
        systemOverlayStyle: NataColors.statusBarLight,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: NataTextStyles.headline.copyWith(
          color: NataColors.surface,
        ),
        iconTheme: const IconThemeData(color: NataColors.surface),
      ),
      cardTheme: CardThemeData(
        color: NataColors.surface,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(NataRadius.card),
          side: const BorderSide(color: NataColors.border, width: 1),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(style: primaryButtonStyle),
      elevatedButtonTheme: ElevatedButtonThemeData(style: primaryButtonStyle),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(
            NataConstants.minTouchTarget,
            NataConstants.minTouchTarget,
          ),
          foregroundColor: NataColors.primary,
          backgroundColor: NataColors.surface,
          side: const BorderSide(color: NataColors.primary, width: 1.2),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(NataRadius.button),
          ),
          textStyle: NataTextStyles.title.copyWith(
            fontSize: 14,
            color: NataColors.primary,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(
            NataConstants.minTouchTarget,
            NataConstants.minTouchTarget,
          ),
          foregroundColor: NataColors.primary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(NataRadius.button),
          ),
          textStyle: NataTextStyles.body.copyWith(
            fontWeight: FontWeight.w700,
            color: NataColors.primary,
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(
            NataConstants.minTouchTarget,
            NataConstants.minTouchTarget,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: NataColors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        hintStyle: NataTextStyles.body.copyWith(color: NataColors.textMuted),
        labelStyle: NataTextStyles.body.copyWith(
          color: NataColors.textSecondary,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(NataRadius.input),
          borderSide: const BorderSide(color: NataColors.border, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(NataRadius.input),
          borderSide: const BorderSide(color: NataColors.border, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(NataRadius.input),
          borderSide: const BorderSide(color: NataColors.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(NataRadius.input),
          borderSide: const BorderSide(color: NataColors.danger, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(NataRadius.input),
          borderSide: const BorderSide(color: NataColors.danger, width: 1.5),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(
            Size(NataConstants.minTouchTarget, NataConstants.minTouchTarget),
          ),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          ),
          elevation: const WidgetStatePropertyAll(0),
          side: const WidgetStatePropertyAll(
            BorderSide(color: NataColors.border, width: 1),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(NataRadius.button),
            ),
          ),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return NataColors.primary;
            }
            return NataColors.surface;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return NataColors.surface;
            }
            return NataColors.textSecondary;
          }),
          iconColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return NataColors.surface;
            }
            return NataColors.textSecondary;
          }),
          textStyle: WidgetStatePropertyAll(
            NataTextStyles.caption.copyWith(fontSize: 13),
          ),
        ),
      ),
      chipTheme: () {
        final chipLabelStyle = WidgetStateTextStyle.resolveWith((states) {
          return NataTextStyles.caption.copyWith(
            color: states.contains(WidgetState.selected)
                ? Colors.white
                : const Color(0xFF334155),
          );
        });
        return ChipThemeData(
          backgroundColor: Colors.white,
          selectedColor: const Color(0xFF1D63ED),
          secondarySelectedColor: const Color(0xFF1D63ED),
          disabledColor: NataColors.background,
          checkmarkColor: Colors.white,
          color: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return const Color(0xFF1D63ED);
            }
            if (states.contains(WidgetState.disabled)) {
              return NataColors.background;
            }
            return Colors.white;
          }),
          side: WidgetStateBorderSide.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return const BorderSide(color: Color(0xFF1D63ED), width: 1);
            }
            return const BorderSide(color: NataColors.border, width: 1);
          }),
          shape: const StadiumBorder(),
          labelStyle: chipLabelStyle,
          secondaryLabelStyle: chipLabelStyle,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          elevation: 0,
          pressElevation: 0,
        );
      }(),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: NataColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(NataRadius.bottomSheet),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: NataColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(NataRadius.card),
          side: const BorderSide(color: NataColors.border, width: 1),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: NataColors.border,
        thickness: 1,
        space: 1,
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: NataColors.surface,
        selectedItemColor: NataColors.primary,
        unselectedItemColor: NataColors.textMuted,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
        selectedLabelStyle: NataTextStyles.caption.copyWith(
          color: NataColors.primary,
        ),
        unselectedLabelStyle: NataTextStyles.caption.copyWith(
          color: NataColors.textMuted,
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: NataColors.surface,
        indicatorColor: NataColors.primarySoft,
        selectedIconTheme: const IconThemeData(color: NataColors.primary),
        unselectedIconTheme: const IconThemeData(color: NataColors.textMuted),
        selectedLabelTextStyle: NataTextStyles.caption.copyWith(
          color: NataColors.primaryDark,
        ),
        unselectedLabelTextStyle: NataTextStyles.caption.copyWith(
          color: NataColors.textMuted,
        ),
      ),
    );
  }
}
