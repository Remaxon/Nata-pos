import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../data/local/daos/auth_dao.dart';
import '../../../data/local/database_provider.dart';
import '../../auth/domain/rbac_guard.dart';
import '../../auth/providers/session_provider.dart';
import '../../navigation/providers/navigation_provider.dart';
import '../domain/tour_models.dart';

/// Mengontrol apakah panduan otomatis tampil saat login pertama per role.
/// Default `true` untuk produksi; dapat di-override `false` pada test suite lama.
final enableAutoOnboardingTourProvider = Provider<bool>((ref) => true);

/// Menyimpan [GlobalKey] setiap target panduan tanpa tight coupling antar halaman.
class TourTargetRegistry {
  final Map<TourTargetId, GlobalKey> _keys = {
    for (final id in TourTargetId.values)
      id: GlobalKey(debugLabel: 'tour_${id.name}'),
  };

  GlobalKey keyFor(TourTargetId id) => _keys[id]!;

  GlobalKey? keyForTab(AppTab tab) {
    return switch (tab) {
      AppTab.barang => _keys[TourTargetId.navTabBarang],
      AppTab.transaksi => _keys[TourTargetId.navTabTransaksi],
      AppTab.profil => _keys[TourTargetId.navTabProfil],
      AppTab.kasir => null,
    };
  }
}

final tourTargetRegistryProvider = Provider<TourTargetRegistry>(
  (ref) => TourTargetRegistry(),
);

/// State aktif overlay panduan interaktif.
class OnboardingTourState {
  const OnboardingTourState({
    this.phase = OnboardingTourPhase.idle,
    this.currentIndex = 0,
    this.isMaster = false,
    this.isReplay = false,
  });

  final OnboardingTourPhase phase;
  final int currentIndex;
  final bool isMaster;
  final bool isReplay;

  bool get isVisible => phase != OnboardingTourPhase.idle;
  int get totalSteps => isMaster ? 10 : 8;
  bool get isLastStep => currentIndex >= totalSteps - 1;

  OnboardingTourState copyWith({
    OnboardingTourPhase? phase,
    int? currentIndex,
    bool? isMaster,
    bool? isReplay,
  }) {
    return OnboardingTourState(
      phase: phase ?? this.phase,
      currentIndex: currentIndex ?? this.currentIndex,
      isMaster: isMaster ?? this.isMaster,
      isReplay: isReplay ?? this.isReplay,
    );
  }
}

/// Riverpod 3.x [Notifier] pengelola alur panduan pengguna baru per role.
class OnboardingTourNotifier extends Notifier<OnboardingTourState> {
  String _settingKeyForRole(String role) {
    return role == UserRole.master
        ? LocalSettingKeys.onboardingTourSeenMaster
        : LocalSettingKeys.onboardingTourSeenKasir;
  }

  @override
  OnboardingTourState build() {
    final sessionInfo = ref.watch(
      sessionProvider.select(
        (s) => (s.isAuthenticated, s.activeUserId, s.activeRole, s.storeId),
      ),
    );
    final autoEnabled = ref.watch(enableAutoOnboardingTourProvider);
    ref.watch(authDaoProvider);

    final (isAuthenticated, activeUserId, activeRole, storeId) = sessionInfo;
    if (isAuthenticated && activeUserId != null && autoEnabled) {
      Future<void>.microtask(
        () => _checkFirstLoginForRole(
          userId: activeUserId,
          role: activeRole,
          storeId: storeId,
        ),
      );
    }

    return OnboardingTourState(
      phase: OnboardingTourPhase.idle,
      currentIndex: 0,
      isMaster: activeRole == UserRole.master,
      isReplay: false,
    );
  }

  Future<void> _checkFirstLoginForRole({
    required String userId,
    required String role,
    required String? storeId,
  }) async {
    final key = _settingKeyForRole(role);
    String? seen;
    try {
      seen = await ref.read(authDaoProvider).getSetting(key);
    } catch (_) {
      // Aman diabaikan bila database sedang ditutup saat teardown test.
      return;
    }

    if (!ref.mounted) return;
    final current = ref.read(sessionProvider);
    if (!current.isAuthenticated ||
        current.activeUserId != userId ||
        current.activeRole != role ||
        current.storeId != storeId) {
      return;
    }
    if (state.phase != OnboardingTourPhase.idle) return;

    if (seen != 'true') {
      state = state.copyWith(
        phase: OnboardingTourPhase.welcome,
        currentIndex: 0,
        isMaster: role == UserRole.master,
        isReplay: false,
      );
    }
  }

  /// Memulai tur dari langkah 1 di tab Kasir (bisa dipanggil dari sambutan atau Profil).
  void startTour({bool fromReplay = false}) {
    final session = ref.read(sessionProvider);
    if (!session.isAuthenticated) return;

    ref.read(navigationTabProvider.notifier).selectTab(AppTab.kasir);
    state = OnboardingTourState(
      phase: OnboardingTourPhase.active,
      currentIndex: 0,
      isMaster: session.isMaster,
      isReplay: fromReplay,
    );
  }

  /// Maju ke langkah berikutnya (memindahkan tab otomatis bila langkah mengharuskannya).
  Future<void> nextStep() async {
    if (state.phase != OnboardingTourPhase.active) return;

    final steps = buildOnboardingTourSteps(
      isMaster: state.isMaster,
      storeHasProducts: false,
    );
    if (state.currentIndex >= steps.length - 1) {
      await completeTour();
      return;
    }

    final currentStep = steps[state.currentIndex];
    final nextTab = currentStep.switchToTabOnAdvance;
    if (nextTab != null) {
      ref.read(navigationTabProvider.notifier).selectTab(nextTab);
    }
    state = state.copyWith(currentIndex: state.currentIndex + 1);
  }

  /// Mundur satu langkah sekaligus menyelaraskan tab aktif.
  void previousStep() {
    if (state.phase != OnboardingTourPhase.active || state.currentIndex <= 0) {
      return;
    }
    final steps = buildOnboardingTourSteps(
      isMaster: state.isMaster,
      storeHasProducts: false,
    );
    final prevIndex = state.currentIndex - 1;
    final prevTab = steps[prevIndex].requiredTab;
    ref.read(navigationTabProvider.notifier).selectTab(prevTab);
    state = state.copyWith(currentIndex: prevIndex);
  }

  /// Melewati panduan (dari kartu sambutan maupun di tengah langkah) dan menyimpan status selesai.
  Future<void> skipTour() async {
    await _persistSeenAndClose();
  }

  /// Menyelesaikan panduan pada langkah terakhir dan menyimpan status selesai.
  Future<void> completeTour() async {
    await _persistSeenAndClose();
  }

  Future<void> _persistSeenAndClose() async {
    final session = ref.read(sessionProvider);
    final role = session.isAuthenticated
        ? session.activeRole
        : (state.isMaster ? UserRole.master : UserRole.kasir);
    final key = _settingKeyForRole(role);

    state = state.copyWith(
      phase: OnboardingTourPhase.idle,
      currentIndex: 0,
      isReplay: false,
    );

    try {
      await ref.read(authDaoProvider).setSetting(key, 'true');
    } catch (_) {
      // Aman diabaikan bila database sedang ditutup saat teardown test.
    }
  }
}

final onboardingTourProvider =
    NotifierProvider<OnboardingTourNotifier, OnboardingTourState>(
      OnboardingTourNotifier.new,
    );
