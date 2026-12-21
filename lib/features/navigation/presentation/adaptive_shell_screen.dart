import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/nata_app_logo.dart';
import '../../auth/domain/rbac_guard.dart';
import '../../auth/providers/session_provider.dart';
import '../../catalog/presentation/barang_tab_screen.dart';
import '../../onboarding_tour/presentation/onboarding_tour_overlay.dart';
import '../../onboarding_tour/providers/onboarding_tour_provider.dart';
import '../../pos/presentation/kasir_tab_screen.dart';
import '../../profile/presentation/profil_tab_screen.dart';
import '../../transactions/presentation/transaksi_tab_screen.dart';
import '../providers/navigation_provider.dart';

/// Shell Navigasi Adaptif NATA POS:
/// - `< 600dp` (HP Portrait): [BottomNavigationBar]
/// - `>= 600dp` (Tablet / Desktop): [NavigationRail] di sisi kiri
/// - RBAC: `MASTER` melihat 4 Tab (`Kasir`, `Barang`, `Transaksi`, `Profil`);
///   `KASIR` hanya melihat 3 Tab (Tab `Profil` disembunyikan total + proteksi).
class AdaptiveShellScreen extends ConsumerWidget {
  const AdaptiveShellScreen({super.key});

  static IconData _iconForTab(AppTab tab) {
    return switch (tab) {
      AppTab.kasir => LucideIcons.shoppingCart,
      AppTab.barang => LucideIcons.package,
      AppTab.transaksi => LucideIcons.receiptText,
      AppTab.profil => LucideIcons.userCog,
    };
  }

  static Widget _buildTabIcon(AppTab tab, TourTargetRegistry anchors) {
    final icon = Icon(_iconForTab(tab), size: 22);
    final anchorKey = anchors.keyForTab(tab);
    if (anchorKey == null) return icon;
    return KeyedSubtree(key: anchorKey, child: icon);
  }

  Widget _buildTabContent(AppTab tab, SessionState session) {
    // Proteksi ganda di level router/widget: Kasir tidak boleh merender Profil.
    if (tab == AppTab.profil && !session.canAccessProfile) {
      return const KasirTabScreen();
    }
    return switch (tab) {
      AppTab.kasir => const KasirTabScreen(),
      AppTab.barang => const BarangTabScreen(),
      AppTab.transaksi => const TransaksiTabScreen(),
      AppTab.profil => const ProfilTabScreen(),
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final allowedTabs = ref.watch(allowedTabsProvider);
    final activeTab = ref.watch(navigationTabProvider);
    final tourAnchors = ref.watch(tourTargetRegistryProvider);

    if (allowedTabs.isEmpty) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(color: NataColors.primary),
        ),
      );
    }

    final safeTab = allowedTabs.contains(activeTab)
        ? activeTab
        : allowedTabs.first;
    final selectedIndex = allowedTabs.indexOf(safeTab);
    final content = _buildTabContent(safeTab, session);
    final statusBarTop = MediaQuery.paddingOf(context).top;

    final shellScaffold = LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= NataConstants.tabletBreakpoint;

        if (isWide) {
          return Scaffold(
            backgroundColor: NataColors.background,
            body: Row(
              children: [
                NavigationRail(
                  key: const Key('adaptive_navigation_rail'),
                  selectedIndex: selectedIndex,
                  labelType: NavigationRailLabelType.all,
                  minWidth: 80,
                  leading: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: NataAppLogo(size: 44, borderRadius: 12),
                  ),
                  onDestinationSelected: (index) => ref
                      .read(navigationTabProvider.notifier)
                      .selectByVisibleIndex(index),
                  destinations: allowedTabs
                      .map(
                        (tab) => NavigationRailDestination(
                          icon: _buildTabIcon(tab, tourAnchors),
                          label: Text(tab.label),
                        ),
                      )
                      .toList(),
                ),
                const VerticalDivider(width: 1, thickness: 1),
                Expanded(child: content),
              ],
            ),
          );
        }

        return Scaffold(
          backgroundColor: NataColors.background,
          body: content,
          bottomNavigationBar: Container(
            decoration: const BoxDecoration(
              color: NataColors.surface,
              border: Border(
                top: BorderSide(color: NataColors.border, width: 1),
              ),
            ),
            child: BottomNavigationBar(
              key: const Key('adaptive_bottom_nav'),
              currentIndex: selectedIndex,
              onTap: (index) => ref
                  .read(navigationTabProvider.notifier)
                  .selectByVisibleIndex(index),
              items: allowedTabs
                  .map(
                    (tab) => BottomNavigationBarItem(
                      icon: _buildTabIcon(tab, tourAnchors),
                      label: tab.label,
                    ),
                  )
                  .toList(),
            ),
          ),
        );
      },
    );

    return OnboardingTourOverlay(
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: NataColors.statusBarLight,
        child: Column(
          children: [
            if (statusBarTop > 0)
              Container(
                key: const Key('adaptive_status_bar_fill'),
                width: double.infinity,
                height: statusBarTop,
                color: NataColors.primary,
              ),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: shellScaffold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
