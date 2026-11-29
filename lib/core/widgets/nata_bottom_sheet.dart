import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Standar Edge-to-Edge Android 15/16 untuk seluruh modal bottom sheet NATA POS:
/// - `isScrollControlled: true` dan `useSafeArea: true`
/// - Konten dibungkus `SafeArea(top: false)` + `SingleChildScrollView`
/// - Padding bawah `MediaQuery.viewInsetsOf(ctx).bottom + 16` agar tombol aksi
///   tidak pernah tertutup 3-button nav bar, gesture bar, atau keyboard
///   (tetap rapi 0dp pada HP dengan tombol navigasi fisik).
Future<T?> showNataModalBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isDismissible = true,
  bool enableDrag = true,
  bool showDragHandle = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    backgroundColor: NataColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(NataRadius.bottomSheet),
      ),
    ),
    builder: (ctx) {
      final keyboardInset = MediaQuery.viewInsetsOf(ctx).bottom;
      return SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 12, 20, keyboardInset + 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showDragHandle) ...[
                Center(
                  child: Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(
                      color: NataColors.border,
                      borderRadius: BorderRadius.circular(NataRadius.pill),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              builder(ctx),
            ],
          ),
        ),
      );
    },
  );
}
