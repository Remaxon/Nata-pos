import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Filter / Choice Chip standar NATA POS dengan kontras WCAG AAA eksplisit:
/// - Terpilih: latar Biru Solid `#1D63ED`, teks putih `#FFFFFF`
/// - Tidak terpilih: latar putih `#FFFFFF`, border `#E2E8F0`, teks slate gelap
///   `#334155` (rasio kontras ~10,3:1 terhadap putih).
///
/// Warna teks dipasang eksplisit langsung pada widget [Text] maupun `labelStyle`
/// agar tidak pernah terpengaruh fallback `secondaryLabelStyle` Material.
class NataFilterChip extends StatelessWidget {
  const NataFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  static const Color unselectedTextColor = Color(0xFF334155);

  final String label;
  final bool selected;
  final ValueChanged<bool> onSelected;

  @override
  Widget build(BuildContext context) {
    final textColor = selected ? Colors.white : unselectedTextColor;
    final textStyle = NataTextStyles.caption.copyWith(
      color: textColor,
      fontWeight: FontWeight.w600,
    );

    return ChoiceChip(
      label: Text(label, style: textStyle),
      labelStyle: textStyle,
      selected: selected,
      showCheckmark: false,
      backgroundColor: Colors.white,
      selectedColor: const Color(0xFF1D63ED),
      checkmarkColor: Colors.white,
      side: BorderSide(
        color: selected ? const Color(0xFF1D63ED) : NataColors.border,
        width: 1,
      ),
      shape: const StadiumBorder(),
      onSelected: onSelected,
    );
  }
}
