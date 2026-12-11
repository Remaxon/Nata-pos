import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Widget logo resmi aplikasi NATA POS yang konsisten dengan ikon launcher
/// Android & Google Play Store.
class NataAppLogo extends StatelessWidget {
  const NataAppLogo({
    super.key,
    this.size = 48,
    this.borderRadius = 14,
    this.showBorder = false,
  });

  static const String assetPath = 'assets/branding/nata_app_logo.png';

  final double size;
  final double borderRadius;
  final bool showBorder;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: NataColors.primaryDark,
        borderRadius: BorderRadius.circular(borderRadius),
        border: showBorder
            ? Border.all(color: NataColors.primaryBorder, width: 1.5)
            : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.asset(
        assetPath,
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => Center(
          child: Text(
            'N',
            style: NataTextStyles.headline.copyWith(
              fontSize: size * 0.46,
              color: NataColors.surface,
            ),
          ),
        ),
      ),
    );
  }
}
