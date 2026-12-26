import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/api_client.dart';
import '../../food_delivery/service/food_service.dart';
import '../../transport/model/trip.dart';
import '../../transport/service/transport_service.dart';
import '../model/rider_session.dart';

/// Firebase Auth sign-in plus the server-side access checks for each module.
///
/// Riders never self-register: the Food dashboard / Taxi & Van admin create
/// the login and share credentials privately.
class AuthService {
  final FirebaseAuth? _injectedAuth;
  late final FirebaseAuth _auth = _injectedAuth ?? FirebaseAuth.instance;
  final FoodService _food;
  final TransportService _transport;

  AuthService({
    FirebaseAuth? auth,
    required FoodService food,
    required TransportService transport,
  }) : _injectedAuth = auth,
       _food = food, // ignore: prefer_initializing_formals
       _transport = transport; // ignore: prefer_initializing_formals

  static const maxLoginAttempts = 5;
  static const lockout = Duration(minutes: 5);
  static const _attemptsKey = 'thaiseva.rider.login.attempts';
  static const _windowKey = 'thaiseva.rider.login.windowStart';
  static const _rememberKey = 'thaiseva.rider.login.remember';
  static const _savedEmailKey = 'thaiseva.rider.login.email';

  Stream<User?> authChanges() => _auth.authStateChanges();
  User? get currentUser => _auth.currentUser;

  /// Resolves which modules this login may use.
  ///
  /// * Food: `foodRole: foodRider` claim, confirmed by a `jobs` call (the
  ///   server rejects inactive riders with `permission-denied`).
  /// * Transport: `profile` on `transportRiderPortal`; `permission-denied`
  ///   means no or disabled transport link — Food stays unaffected.
  Future<RiderSession> loadSession(
    User user, {
    bool forceRefresh = false,
  }) async {
    // Always a valid ID token before probing, so a callable `unauthenticated`
    // can only mean App Check (or a disabled login, which fails right here).
    final token = await user.getIdTokenResult(true);
    final claims = token.claims ?? const {};
    final isFoodRider = claims['foodRole'] == 'foodRider';

    final results = await Future.wait([
      isFoodRider ? _probeFood() : Future.value(FoodAccess.none),
      _probeTransport(),
    ]);
    final food = results[0] as FoodAccess;
    final transport = results[1] as ({TransportProfile? profile, bool unknown});

    return RiderSession(
      uid: user.uid,
      email: user.email ?? '',
      displayName: user.displayName ?? transport.profile?.name ?? '',
      food: food,
      transport: transport.profile,
      transportUnknown: transport.unknown,
    );
  }

  Future<FoodAccess> _probeFood() async {
    try {
      await _food.fetchJobs(); // also warms the jobs cache for Home
      return FoodAccess.active;
    } on ApiException catch (e) {
      if (e.isPermissionDenied || e.code == 'not-found') {
        return FoodAccess.disabled;
      }
      // The ID token was just refreshed, so this is App Check.
      if (e.isUnauthenticated) throw ApiException.appCheck();
      // Network / transient: trust the claim; Home shows its own error state.
      debugPrint('Food access probe failed: ${e.code} ${e.message}');
      return FoodAccess.active;
    }
  }

  Future<({TransportProfile? profile, bool unknown})> _probeTransport() async {
    try {
      return (profile: await _transport.profile(), unknown: false);
    } on ApiException catch (e) {
      if (e.isPermissionDenied || e.code == 'not-found') {
        return (profile: null, unknown: false);
      }
      if (e.isUnauthenticated) throw ApiException.appCheck();
      debugPrint('Transport access probe failed: ${e.code} ${e.message}');
      return (profile: null, unknown: true);
    }
  }

  Future<User> signIn(String email, String password) async {
    await _assertNotLockedOut();
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      await _clearFailures();
      return credential.user!;
    } on FirebaseAuthException catch (e) {
      if (const {
        'invalid-credential',
        'wrong-password',
        'user-not-found',
        'invalid-email',
      }.contains(e.code)) {
        await _recordFailure();
      }
      throw ApiException(_messageFor(e), code: e.code);
    }
  }

  /// "Remember me": on (default) keeps the login across app restarts and
  /// pre-fills the email; off signs the rider out on the next cold start.
  Future<bool> rememberMe() async =>
      (await SharedPreferences.getInstance()).getBool(_rememberKey) ?? true;

  Future<String?> savedEmail() async =>
      (await SharedPreferences.getInstance()).getString(_savedEmailKey);

  Future<void> saveRememberMe({
    required bool remember,
    required String email,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_rememberKey, remember);
    if (remember) {
      await prefs.setString(_savedEmailKey, email.trim());
    } else {
      await prefs.remove(_savedEmailKey);
    }
  }

  Future<void> sendPasswordReset(String email) =>
      _auth.sendPasswordResetEmail(email: email.trim());

  Future<void> signOut() => _auth.signOut();

  /// True when the Firebase login itself is still valid (token refresh
  /// succeeds). A callable `unauthenticated` is then an App Check failure.
  Future<bool> loginStillValid() async {
    final user = _auth.currentUser;
    if (user == null) return false;
    try {
      await user.getIdToken(true);
      return true;
    } on FirebaseAuthException catch (e) {
      // Offline: assume valid rather than signing the rider out.
      return e.code == 'network-request-failed';
    }
  }

  Future<void> _assertNotLockedOut() async {
    final prefs = await SharedPreferences.getInstance();
    final attempts = prefs.getInt(_attemptsKey) ?? 0;
    final start = prefs.getInt(_windowKey) ?? 0;
    final elapsed = DateTime.now().millisecondsSinceEpoch - start;
    if (elapsed > lockout.inMilliseconds) {
      await _clearFailures();
      return;
    }
    if (attempts >= maxLoginAttempts) {
      final mins = ((lockout.inMilliseconds - elapsed) / 60000).ceil();
      throw ApiException(
        'Too many failed attempts. Try again in about $mins minute(s).',
        code: 'too-many-requests',
      );
    }
  }

  Future<void> _recordFailure() async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().millisecondsSinceEpoch;
    final start = prefs.getInt(_windowKey) ?? 0;
    if (now - start > lockout.inMilliseconds) {
      await prefs.setInt(_windowKey, now);
      await prefs.setInt(_attemptsKey, 1);
    } else {
      await prefs.setInt(_attemptsKey, (prefs.getInt(_attemptsKey) ?? 0) + 1);
    }
  }

  Future<void> _clearFailures() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_attemptsKey);
    await prefs.remove(_windowKey);
  }

  static String _messageFor(FirebaseAuthException e) => switch (e.code) {
    'invalid-credential' || 'wrong-password' => 'Incorrect email or password.',
    'user-not-found' => 'No rider account found with this email.',
    'invalid-email' => 'Enter a valid email address.',
    'user-disabled' =>
      'This rider account has been disabled. Contact Thaiseva operations.',
    'too-many-requests' => 'Too many attempts. Please wait and try again.',
    'network-request-failed' => 'No internet connection. Check your network.',
    _ => e.message ?? 'Sign-in failed. Please try again.',
  };
}
