import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Persists the identity + payload of every critical action before it is
/// sent, so a timeout, crash or app restart retries with the SAME request ID
/// and unchanged content (transport guide §9, Food rider guide "stable
/// messageId / idempotencyKey").
///
/// Entries are keyed by signed-in uid + an intent key such as
/// `food:complete:ORDER_ID` or `trip:BOOKING:v3:updateStage:arrived`.
class PendingStore {
  PendingStore._();

  static String _key(String uid) => 'thaiseva.rider.pending.$uid';

  static Future<Map<String, dynamic>> _all(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(uid));
    if (raw == null) return {};
    try {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return {};
    }
  }

  static Future<void> _save(String uid, Map<String, dynamic> all) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key(uid), jsonEncode(all));
  }

  static Future<Map<String, dynamic>?> get(String uid, String intent) async {
    final value = (await _all(uid))[intent];
    return value is Map ? Map<String, dynamic>.from(value) : null;
  }

  static Future<void> put(
    String uid,
    String intent,
    Map<String, dynamic> payload,
  ) async {
    final all = await _all(uid);
    all[intent] = {
      ...payload,
      '_savedAt': DateTime.now().millisecondsSinceEpoch,
    };
    await _save(uid, all);
  }

  static Future<void> remove(String uid, String intent) async {
    final all = await _all(uid);
    if (all.remove(intent) != null) await _save(uid, all);
  }

  /// Every pending entry whose intent starts with [prefix].
  static Future<Map<String, Map<String, dynamic>>> withPrefix(
    String uid,
    String prefix,
  ) async {
    final all = await _all(uid);
    return {
      for (final e in all.entries)
        if (e.key.startsWith(prefix) && e.value is Map)
          e.key: Map<String, dynamic>.from(e.value as Map),
    };
  }

  static Future<void> removePrefix(String uid, String prefix) async {
    final all = await _all(uid);
    final before = all.length;
    all.removeWhere((k, _) => k.startsWith(prefix));
    if (all.length != before) await _save(uid, all);
  }

  /// Returns the persisted payload for [intent], or stores and returns
  /// [create]'s result. Use this to obtain a stable request ID per intent.
  static Future<Map<String, dynamic>> getOrCreate(
    String uid,
    String intent,
    Map<String, dynamic> Function() create,
  ) async {
    final existing = await get(uid, intent);
    if (existing != null) return existing;
    final payload = create();
    await put(uid, intent, payload);
    return payload;
  }
}

/// Small typed key/value preferences scoped to the signed-in rider.
class RiderPrefs {
  RiderPrefs._();

  static Future<String?> getString(String uid, String key) async =>
      (await SharedPreferences.getInstance()).getString(
        'thaiseva.rider.$uid.$key',
      );

  static Future<void> setString(String uid, String key, String value) async =>
      (await SharedPreferences.getInstance()).setString(
        'thaiseva.rider.$uid.$key',
        value,
      );

  static Future<int> getInt(String uid, String key) async =>
      (await SharedPreferences.getInstance()).getInt(
        'thaiseva.rider.$uid.$key',
      ) ??
      0;

  static Future<void> setInt(String uid, String key, int value) async =>
      (await SharedPreferences.getInstance()).setInt(
        'thaiseva.rider.$uid.$key',
        value,
      );
}
