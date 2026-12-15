import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Komponen Skeleton Loading Datar sesuai Design System NATA POS.
///
/// Mematuhi aturan **ZERO Gradien**: animasi memakai transisi warna solid
/// lembut (`#E2E8F0` <-> `#F1F5F9`) tanpa `LinearGradient` maupun bayangan.
class NataSkeletonPulse extends StatefulWidget {
  const NataSkeletonPulse({super.key, required this.builder});

  final Widget Function(BuildContext context, Color boneColor) builder;

  @override
  State<NataSkeletonPulse> createState() => _NataSkeletonPulseState();
}

class _NataSkeletonPulseState extends State<NataSkeletonPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<Color?> _colorAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    )..repeat(reverse: true);
    _colorAnimation = ColorTween(
      begin: NataColors.border,
      end: const Color(0xFFF1F5F9),
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _colorAnimation,
      builder: (context, _) {
        final color = _colorAnimation.value ?? NataColors.border;
        return widget.builder(context, color);
      },
    );
  }
}

/// Balok skeleton datar sudut membulat.
class NataSkeletonBox extends StatelessWidget {
  const NataSkeletonBox({
    super.key,
    required this.color,
    this.width,
    required this.height,
    this.borderRadius = 8,
  });

  final Color color;
  final double? width;
  final double height;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
    );
  }
}

/// Skeleton loading untuk Grid Produk Tab Kasir (2 atau 3 kolom).
class KasirGridSkeleton extends StatelessWidget {
  const KasirGridSkeleton({super.key, this.crossAxisCount = 2});

  final int crossAxisCount;

  @override
  Widget build(BuildContext context) {
    return NataSkeletonPulse(
      builder: (context, bone) {
        return GridView.builder(
          key: const Key('kasir_grid_skeleton'),
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            mainAxisExtent: 180,
          ),
          itemCount: crossAxisCount * 3,
          itemBuilder: (_, _) => Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NataSkeletonBox(
                    color: bone,
                    width: 64,
                    height: 20,
                    borderRadius: NataRadius.pill,
                  ),
                  const SizedBox(height: 12),
                  NataSkeletonBox(color: bone, width: double.infinity, height: 15),
                  const SizedBox(height: 6),
                  NataSkeletonBox(color: bone, width: 100, height: 15),
                  const SizedBox(height: 8),
                  NataSkeletonBox(color: bone, width: 78, height: 12),
                  const Spacer(),
                  Row(
                    children: [
                      Expanded(
                        child: NataSkeletonBox(color: bone, height: 16),
                      ),
                      const SizedBox(width: 12),
                      NataSkeletonBox(
                        color: bone,
                        width: 34,
                        height: 34,
                        borderRadius: 10,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Skeleton loading untuk daftar kartu produk Tab Barang.
class InventoryListSkeleton extends StatelessWidget {
  const InventoryListSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return NataSkeletonPulse(
      builder: (context, bone) {
        return ListView.separated(
          key: const Key('inventory_list_skeleton'),
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          itemCount: 5,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (_, _) => Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: NataSkeletonBox(color: bone, height: 16),
                      ),
                      const SizedBox(width: 16),
                      NataSkeletonBox(
                        color: bone,
                        width: 58,
                        height: 22,
                        borderRadius: NataRadius.pill,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  NataSkeletonBox(color: bone, width: 190, height: 12),
                  const SizedBox(height: 10),
                  NataSkeletonBox(color: bone, width: 110, height: 16),
                  const SizedBox(height: 12),
                  const Divider(),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: NataSkeletonBox(
                          color: bone,
                          height: 40,
                          borderRadius: NataRadius.button,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: NataSkeletonBox(
                          color: bone,
                          height: 40,
                          borderRadius: NataRadius.button,
                        ),
                      ),
                      const SizedBox(width: 8),
                      NataSkeletonBox(
                        color: bone,
                        width: 44,
                        height: 40,
                        borderRadius: NataRadius.button,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Skeleton loading untuk daftar Riwayat Transaksi & Buku Kasbon.
class TransactionListSkeleton extends StatelessWidget {
  const TransactionListSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return NataSkeletonPulse(
      builder: (context, bone) {
        return ListView.separated(
          key: const Key('transaction_list_skeleton'),
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          itemCount: 5,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (_, _) => Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: NataSkeletonBox(color: bone, height: 15),
                      ),
                      const SizedBox(width: 14),
                      NataSkeletonBox(
                        color: bone,
                        width: 68,
                        height: 22,
                        borderRadius: NataRadius.pill,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  NataSkeletonBox(color: bone, width: 160, height: 12),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      NataSkeletonBox(color: bone, width: 92, height: 16),
                      NataSkeletonBox(color: bone, width: 72, height: 14),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
