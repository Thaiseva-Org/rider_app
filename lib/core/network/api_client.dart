import 'dart:async';
import 'dart:math';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

import '../config/app_config.dart';

/// Error surfaced to the UI from a callable. [code] is the Firebase Functions
/// error code (`permission-denied`, `failed-precondition`, …) so callers can
/// follow section 11 of the transport guide and the Food rider guide.
class ApiException implements Exception {
  final String message;
  final String? code;
  const ApiException(this.message, {this.code});

  bool get isUnauthenticated => code == 'unauthenticated';

  /// App Check rejected this device (callables answer `unauthenticated`).
  bool get isAppCheck => code == 'app-check';

  static ApiException appCheck() => ApiException(
    kReleaseMode
        ? 'This app couldn\'t be verified on this device. Install the official app from the Play Store / App Store, or contact operations.'
        : 'App Check rejected this device. Register the debug token printed in the log (Firebase Console → App Check → Manage debug tokens), then restart the app.',
    code: 'app-check',
  );
  bool get isPermissionDenied => code == 'permission-denied';
  bool get isStale => code == 'failed-precondition' || code == 'not-found';
  bool get isRateLimited => code == 'resource-exhausted';
  bool get isConflict => code == 'already-exists';

  /// Network/transient failure: the server may or may not have applied the
  /// action, so keep the pending request ID and retry unchanged.
  bool get isTransient =>
      code == null ||
      code == 'unavailable' ||
      code == 'deadline-exceeded' ||
      code == 'internal' ||
      code == 'unknown' ||
      code == 'aborted';

  @override
  String toString() => message;
}

/// One Firebase callable bound to its region.
///
/// Both backends answer `{ ok: true, data }`. The SDK already strips the wire
/// envelope, so this reads the SDK result's `data`, checks `ok`, then returns
/// the inner `data` (transport guide §2.2). Never wraps the payload in an
/// extra `data` key.
class Callable {
  final String region;
  final String name;
  final FirebaseFunctions? _injected;

  Callable(this.region, this.name, {FirebaseFunctions? functions})
    : _injected = functions;

  late final HttpsCallable _callable =
      (_injected ?? FirebaseFunctions.instanceFor(region: region))
          .httpsCallable(
            name,
            options: HttpsCallableOptions(timeout: const Duration(seconds: 45)),
          );

  Future<Map<String, dynamic>> call(
    String action, [
    Map<String, dynamic> fields = const {},
  ]) async {
    try {
      final result = await _callable.call<dynamic>({
        'action': action,
        ...fields,
      });
      final body = result.data;
      if (body is Map && body['ok'] == false) {
        final error = body['error'];
        throw ApiException(
          (error is Map ? error['message'] : null)?.toString() ??
              'Request failed',
          code: (error is Map ? error['code'] : null)?.toString(),
        );
      }
      final data = body is Map && body.containsKey('data')
          ? body['data']
          : body;
      return data is Map ? _deepMap(data) : <String, dynamic>{};
    } on FirebaseFunctionsException catch (e) {
      throw ApiException(_clean(e.message, e.code), code: e.code);
    } on TimeoutException {
      throw const ApiException(
        'The server took too long to respond. Your action is saved — retry when ready.',
        code: 'deadline-exceeded',
      );
    }
  }

  static Map<String, dynamic> _deepMap(Map raw) =>
      raw.map((k, v) => MapEntry(k.toString(), _deep(v)));

  static dynamic _deep(dynamic v) {
    if (v is Map) return _deepMap(v);
    if (v is List) return v.map(_deep).toList();
    return v;
  }

  static String _clean(String? message, String code) {
    final text = (message ?? '')
        .replaceFirst(RegExp(r'^Firebase:\s*', caseSensitive: false), '')
        .trim();
    if (text.isNotEmpty && text.toUpperCase() != code.toUpperCase()) {
      return text;
    }
    return switch (code) {
      'unavailable' || 'deadline-exceeded' =>
        'No connection to the server. Check your internet and retry.',
      'unauthenticated' => 'Your session expired. Please sign in again.',
      'permission-denied' => 'You no longer have access to this.',
      'resource-exhausted' => 'Too many requests. Please wait a minute.',
      _ => 'Something went wrong. Please try again.',
    };
  }
}

/// The three rider callables, one shared instance per app.
///
/// Food and transport live in different regions, so they keep separate
/// Functions clients (transport guide §2.1 step 5).
class RiderApi {
  final Callable food;
  final Callable transport;
  final Callable taxiChat;

  RiderApi({
    FirebaseFunctions? foodFunctions,
    FirebaseFunctions? transportFunctions,
  }) : food = Callable(
         AppConfig.foodRegion,
         AppConfig.foodRiderPortal,
         functions: foodFunctions,
       ),
       transport = Callable(
         AppConfig.transportRegion,
         AppConfig.transportRiderPortal,
         functions: transportFunctions,
       ),
       taxiChat = Callable(
         AppConfig.transportRegion,
         AppConfig.taxiRiderChat,
         functions: transportFunctions,
       );

  static final RiderApi instance = RiderApi();

  /// Stable request / message / idempotency identifier.
  /// Backends accept `[A-Za-z0-9_-]`, ≤100 (Food) and ≤128 (transport).
  static String newId(String prefix) {
    final random = Random.secure();
    final suffix = List.generate(
      16,
      (_) => random.nextInt(16).toRadixString(16),
    ).join();
    return '${prefix}_${DateTime.now().millisecondsSinceEpoch}_$suffix';
  }
}
