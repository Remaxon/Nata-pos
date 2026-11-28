import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';

/// State sesi aktif aplikasi POS (siap dilanjutkan ke Tahap 2 Login PIN).
class SessionState {
  const SessionState({
    this.storeId,
    this.activeUserId,
    this.activeUserName,
    this.activeRole = UserRole.master,
  });

  final String? storeId;
  final String? activeUserId;
  final String? activeUserName;
  final String activeRole;

  bool get isMaster => activeRole == UserRole.master;
  bool get isAuthenticated => activeUserId != null && storeId != null;

  SessionState copyWith({
    String? storeId,
    String? activeUserId,
    String? activeUserName,
    String? activeRole,
  }) {
    return SessionState(
      storeId: storeId ?? this.storeId,
      activeUserId: activeUserId ?? this.activeUserId,
      activeUserName: activeUserName ?? this.activeUserName,
      activeRole: activeRole ?? this.activeRole,
    );
  }
}

/// Riverpod 3.x [Notifier] untuk mengelola sesi pengguna aktif.
class SessionNotifier extends Notifier<SessionState> {
  @override
  SessionState build() => const SessionState();

  void setSession({
    required String storeId,
    required String userId,
    required String userName,
    required String role,
  }) {
    state = SessionState(
      storeId: storeId,
      activeUserId: userId,
      activeUserName: userName,
      activeRole: role,
    );
  }

  void clearSession() {
    state = const SessionState();
  }
}

final sessionProvider = NotifierProvider<SessionNotifier, SessionState>(
  SessionNotifier.new,
);
