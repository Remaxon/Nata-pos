import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/database_provider.dart';
import '../data/auth_repository.dart';
import '../domain/rbac_guard.dart';

/// Tahap alur autentikasi & navigasi aplikasi NATA POS.
enum AuthFlowStage {
  splash,
  packageSelection,
  localSetup,
  cloudSetup,
  pinLogin,
  authenticated,
}

/// State sesi aktif aplikasi POS (fail-closed: default role bukan Master).
class SessionState {
  const SessionState({
    this.stage = AuthFlowStage.splash,
    this.deviceId,
    this.store,
    this.activeUser,
    this.statusMessage,
  });

  final AuthFlowStage stage;
  final String? deviceId;
  final Store? store;
  final User? activeUser;
  final String? statusMessage;

  String? get storeId => store?.storeId;
  String? get activeUserId => activeUser?.userId;
  String? get activeUserName => activeUser?.fullName;

  /// Role aktif pengguna; fail-closed ke `KASIR` bila belum terautentikasi.
  String get activeRole => activeUser?.role ?? UserRole.kasir;

  bool get isMaster => isAuthenticated && activeUser?.role == UserRole.master;

  bool get isAuthenticated =>
      stage == AuthFlowStage.authenticated &&
      activeUser != null &&
      store != null;

  bool get canAccessProfile =>
      isAuthenticated && RbacGuard.canAccessProfile(activeRole);

  SessionState copyWith({
    AuthFlowStage? stage,
    String? deviceId,
    Store? store,
    User? activeUser,
    bool clearActiveUser = false,
    String? statusMessage,
    bool clearStatusMessage = false,
  }) {
    return SessionState(
      stage: stage ?? this.stage,
      deviceId: deviceId ?? this.deviceId,
      store: store ?? this.store,
      activeUser: clearActiveUser ? null : (activeUser ?? this.activeUser),
      statusMessage: clearStatusMessage
          ? null
          : (statusMessage ?? this.statusMessage),
    );
  }
}

/// Riverpod 3.x [Notifier] untuk mengelola alur Splash, Setup, Login PIN, & Shift.
class SessionNotifier extends Notifier<SessionState> {
  @override
  SessionState build() => const SessionState();

  /// Memeriksa `stores.plan_type` dan `device_id` saat Splash Screen dibuka.
  Future<void> checkInitialSession() async {
    final repo = ref.read(authRepositoryProvider);
    final delay = ref.read(splashDelayProvider);

    final results = await Future.wait<Object?>([
      repo.checkDeviceSession(),
      if (delay > Duration.zero) Future<void>.delayed(delay),
    ]);
    final check = results.first! as DeviceSessionCheck;

    if (check.hasStoreSetup && check.store != null) {
      state = SessionState(
        stage: AuthFlowStage.pinLogin,
        deviceId: check.deviceId,
        store: check.store,
      );
    } else {
      state = SessionState(
        stage: AuthFlowStage.packageSelection,
        deviceId: check.deviceId,
      );
    }
  }

  void goToPackageSelection() {
    state = state.copyWith(
      stage: AuthFlowStage.packageSelection,
      clearActiveUser: true,
      clearStatusMessage: true,
    );
  }

  void goToLocalSetup() {
    state = state.copyWith(
      stage: AuthFlowStage.localSetup,
      clearActiveUser: true,
      clearStatusMessage: true,
    );
  }

  void goToCloudSetup() {
    if (ref.read(offlineOnlyProvider)) {
      return;
    }
    state = state.copyWith(
      stage: AuthFlowStage.cloudSetup,
      clearActiveUser: true,
      clearStatusMessage: true,
    );
  }

  /// Mengembalikan sesi ke layar awal setelah penghapusan/reset seluruh data toko.
  void resetToOnboarding({String? statusMessage}) {
    state = SessionState(
      stage: AuthFlowStage.packageSelection,
      deviceId: state.deviceId,
      statusMessage: statusMessage,
    );
  }

  /// Menyelesaikan First-Time Setup lokal (Plan Free) atau registrasi Plan Pro.
  Future<void> completeSetup({
    required String storeName,
    required String ownerName,
    required String masterPin,
    required String recoveryQuestion,
    required String recoveryAnswer,
    String planType = PlanType.free,
    String? cloudEmail,
    String phone = '',
    String? initialCashierName,
    String? initialCashierPin,
  }) async {
    final repo = ref.read(authRepositoryProvider);
    final store = await repo.completeFirstTimeSetup(
      storeName: storeName,
      ownerName: ownerName,
      masterPin: masterPin,
      recoveryQuestion: recoveryQuestion,
      recoveryAnswer: recoveryAnswer,
      planType: planType,
      cloudEmail: cloudEmail,
      phone: phone,
      initialCashierName: initialCashierName,
      initialCashierPin: initialCashierPin,
    );
    final deviceId =
        state.deviceId ?? await ref.read(authDaoProvider).getOrCreateDeviceId();

    state = SessionState(
      stage: AuthFlowStage.pinLogin,
      deviceId: deviceId,
      store: store,
      statusMessage:
          'Toko "$storeName" berhasil disiapkan. Silakan masuk dengan PIN.',
    );
  }

  /// Opsi cepat memuat data demo **Toko Ayuk** untuk uji coba langsung di HP.
  Future<void> loadDemoTokoAyuk() async {
    final repo = ref.read(authRepositoryProvider);
    final store = await repo.seedDemoTokoAyuk();
    final deviceId =
        state.deviceId ?? await ref.read(authDaoProvider).getOrCreateDeviceId();

    state = SessionState(
      stage: AuthFlowStage.pinLogin,
      deviceId: deviceId,
      store: store,
      statusMessage:
          'Data demo Toko Ayuk dimuat (PIN Master: 1234 · PIN Kasir: 0000).',
    );
  }

  /// Memverifikasi login PIN 4 digit & membuka Shell Navigasi Adaptif bila valid.
  Future<PinLoginResult> loginWithPin({
    required String userId,
    required String pin,
  }) async {
    final repo = ref.read(authRepositoryProvider);
    final result = await repo.verifyPinLogin(userId: userId, pin: pin);

    if (result.isSuccess && result.user != null && result.store != null) {
      final deviceId =
          state.deviceId ??
          result.user!.deviceId ??
          await ref.read(authDaoProvider).getOrCreateDeviceId();
      state = SessionState(
        stage: AuthFlowStage.authenticated,
        deviceId: deviceId,
        store: result.store,
        activeUser: result.user,
      );
    }
    return result;
  }

  /// Ganti Shift: membersihkan sesi aktif dan kembali ke Layar Login 2 Role.
  void switchShift() {
    if (state.store == null) {
      goToPackageSelection();
      return;
    }
    state = state.copyWith(
      stage: AuthFlowStage.pinLogin,
      clearActiveUser: true,
      statusMessage: 'Shift ditutup. Silakan pilih akun & masukkan PIN.',
    );
  }

  /// Memperbarui data toko pada sesi aktif (mis. setelah edit Profil / Template Struk).
  void updateActiveStore(Store store) {
    state = state.copyWith(store: store);
  }

  /// Helper untuk mengatur sesi terautentikasi secara langsung (mis. unit test).
  void setAuthenticatedSession({
    required Store store,
    required User user,
    String? deviceId,
  }) {
    state = SessionState(
      stage: AuthFlowStage.authenticated,
      deviceId: deviceId ?? user.deviceId ?? 'DEV-TEST',
      store: store,
      activeUser: user,
    );
  }
}

final sessionProvider = NotifierProvider<SessionNotifier, SessionState>(
  SessionNotifier.new,
);

/// Riverpod 3.x [AsyncNotifier] untuk memuat daftar pengguna milik toko aktif.
class StoreUsersNotifier extends AsyncNotifier<List<User>> {
  @override
  Future<List<User>> build() async {
    final storeId = ref.watch(sessionProvider.select((s) => s.storeId));
    if (storeId == null) {
      return const <User>[];
    }
    return ref
        .watch(authDaoProvider)
        .getUsersForStore(storeId, onlyActive: false);
  }
}

final storeUsersProvider =
    AsyncNotifierProvider<StoreUsersNotifier, List<User>>(
      StoreUsersNotifier.new,
    );
