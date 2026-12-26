import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_services.dart';
import '../../../core/network/api_client.dart';
import '../model/rider_session.dart';
import 'auth_service.dart';

enum AuthStatus { loading, signedOut, signedIn, blocked }

@immutable
class AuthState {
  final AuthStatus status;
  final RiderSession? session;
  final String? error;
  final bool submitting;

  const AuthState({
    this.status = AuthStatus.loading,
    this.session,
    this.error,
    this.submitting = false,
  });

  AuthState copyWith({
    AuthStatus? status,
    RiderSession? Function()? session,
    String? Function()? error,
    bool? submitting,
  }) => AuthState(
    status: status ?? this.status,
    session: session != null ? session() : this.session,
    error: error != null ? error() : this.error,
    submitting: submitting ?? this.submitting,
  );
}

final authServiceProvider = Provider<AuthService>(
  (ref) => ref.watch(appServicesProvider).auth,
);

final authProvider = NotifierProvider<AuthNotifier, AuthState>(
  AuthNotifier.new,
);

/// Signed-in uid ('' when signed out). Account-scoped providers watch this so
/// they reset on account switch.
final riderUidProvider = Provider<String>(
  (ref) => ref.watch(authProvider.select((s) => s.session?.uid)) ?? '',
);

final sessionProvider = Provider<RiderSession?>(
  (ref) => ref.watch(authProvider.select((s) => s.session)),
);

class AuthNotifier extends Notifier<AuthState> {
  AuthService get _service => ref.read(authServiceProvider);

  @override
  AuthState build() {
    final sub = ref.watch(authServiceProvider).authChanges().listen(_onUser);
    ref.onDispose(sub.cancel);
    return const AuthState();
  }

  AuthState _resolved(RiderSession s) => AuthState(
    status: s.blocked ? AuthStatus.blocked : AuthStatus.signedIn,
    session: s,
  );

  /// The first auth event of this app launch carries the persisted login.
  bool _launchChecked = false;

  Future<void> _onUser(User? user) async {
    final launchEvent = !_launchChecked;
    _launchChecked = true;
    if (user == null) {
      // Keep a sign-in error visible (failed access check signs out too).
      state = AuthState(status: AuthStatus.signedOut, error: state.error);
      return;
    }
    // signIn() resolves this user itself.
    if (_signingIn) return;
    // "Remember me" was off: don't restore the previous login on a cold start.
    if (launchEvent && !await _service.rememberMe()) {
      await signOut();
      return;
    }
    if (state.session?.uid == user.uid && state.status != AuthStatus.loading) {
      return;
    }
    try {
      final session = await _service.loadSession(user);
      if (!ref.mounted) return;
      state = _resolved(session);
    } on ApiException catch (e) {
      if (!ref.mounted) return;
      if (e.isUnauthenticated) {
        await _service.signOut();
        return;
      }
      // App Check / network: keep the login and retry.
      _retryLater(user, e.message);
    } catch (e) {
      debugPrint('Session load failed: $e');
      if (!ref.mounted) return;
      _retryLater(user, 'Waiting for connection…');
    }
  }

  /// The Firebase session is still valid, so an offline start keeps the
  /// rider signed in and retries instead of dropping them to the login form.
  void _retryLater(User user, String message) {
    state = AuthState(status: AuthStatus.loading, error: message);
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 5), () {
      if (ref.mounted &&
          _service.currentUser?.uid == user.uid &&
          state.status == AuthStatus.loading) {
        _onUser(user);
      }
    });
  }

  Timer? _retry;

  Future<bool> signIn(
    String email,
    String password, {
    bool remember = true,
  }) async {
    if (email.trim().isEmpty || password.isEmpty) {
      state = state.copyWith(error: () => 'Enter your email and password.');
      return false;
    }
    state = state.copyWith(submitting: true, error: () => null);
    _signingIn = true;
    try {
      final user = await _service.signIn(email, password);
      // Fresh token: claims are set by admin provisioning.
      final session = await _service.loadSession(user, forceRefresh: true);
      await _service.saveRememberMe(remember: remember, email: email);
      state = _resolved(session);
      return true;
    } catch (e) {
      if (_service.currentUser != null) await _service.signOut();
      state = AuthState(status: AuthStatus.signedOut, error: e.toString());
      return false;
    } finally {
      _signingIn = false;
    }
  }

  bool _signingIn = false;

  /// Re-checks service access (app resume, `permission-denied`, blocked retry).
  Future<void> refreshAccess() async {
    final user = _service.currentUser;
    if (user == null) return;
    try {
      final session = await _service.loadSession(user, forceRefresh: true);
      if (ref.mounted) state = _resolved(session);
    } on ApiException catch (e) {
      if (e.isUnauthenticated) await handleUnauthenticated();
      if (e.isAppCheck) debugPrint(e.message);
    } catch (e) {
      debugPrint('Access refresh failed: $e');
    }
  }

  /// A callable answered `unauthenticated`. Sign out only if the Firebase
  /// login is really gone; otherwise it's App Check and the rider stays in.
  Future<void> handleUnauthenticated() async {
    if (_checkingLogin) return;
    _checkingLogin = true;
    try {
      if (!await _service.loginStillValid()) await signOut();
    } finally {
      _checkingLogin = false;
    }
  }

  bool _checkingLogin = false;

  /// A module answered `permission-denied`: mark it unavailable without
  /// touching the other module (transport guide §11).
  void foodAccessLost() {
    final s = state.session;
    if (s == null || s.food != FoodAccess.active) return;
    state = _resolved(s.copyWith(food: FoodAccess.disabled));
  }

  void transportAccessLost() {
    final s = state.session;
    if (s == null || s.transport == null) return;
    state = _resolved(s.copyWith(transport: () => null));
    unawaited(refreshAccess());
  }

  Future<String?> resetPassword(String email) async {
    if (email.trim().isEmpty) return 'Enter your email first.';
    try {
      await _service.sendPasswordReset(email);
      return null;
    } on FirebaseAuthException catch (e) {
      return e.message ?? 'Could not send the reset email.';
    }
  }

  void clearError() {
    if (state.error != null) state = state.copyWith(error: () => null);
  }

  Future<void> signOut() async {
    // Remove FCM tokens while the login can still authenticate (§2.4 step 8).
    await ref
        .read(appServicesProvider)
        .notifications
        .stopPush()
        .timeout(const Duration(seconds: 6), onTimeout: () {});
    await _service.signOut();
  }
}
