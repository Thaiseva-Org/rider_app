import 'dart:convert';
import 'dart:typed_data';

import '../../../core/network/api_client.dart';
import '../../../core/utils/formatters.dart';
import '../model/food_job.dart';

/// `foodRiderPortal` (asia-southeast1) — Food delivery actions.
///
/// The rider ID always comes from the signed-in login; never sent.
class FoodService {
  final RiderApi _api;
  FoodService({RiderApi? api}) : _api = api ?? RiderApi.instance;

  Callable get _food => _api.food;

  List<FoodJob>? _cache;
  DateTime? _cachedAt;

  /// Jobs fetched in the last few seconds (e.g. by the login access probe).
  List<FoodJob>? get freshCache =>
      _cachedAt != null &&
          DateTime.now().difference(_cachedAt!) < const Duration(seconds: 20)
      ? _cache
      : null;

  void clearCache() {
    _cache = null;
    _cachedAt = null;
  }

  /// Latest 100 assigned orders, newest first.
  Future<List<FoodJob>> fetchJobs() async {
    final data = await _food.call('jobs');
    final jobs = [for (final j in data.maps('jobs')) FoodJob.fromMap(j)];
    _cache = jobs;
    _cachedAt = DateTime.now();
    return jobs;
  }

  Future<String> setAvailability(bool available) async {
    final data = await _food.call('availability', {
      'value': available ? 'available' : 'offline',
    });
    return data.str('availability');
  }

  /// `accepted` (Acknowledge Assignment), `picked_up` (Food Received),
  /// `out_for_delivery`. Re-sending the current stage returns
  /// `alreadyApplied`, so retries are safe.
  Future<void> setStage(String orderId, String stage) =>
      _food.call('status', {'orderId': orderId, 'stage': stage});

  /// Records COD collection once; must equal the order amount exactly.
  Future<void> collectCod(String orderId, num amount) =>
      _food.call('collectCod', {'orderId': orderId, 'amount': amount});

  /// Uploads a delivery-proof photo for [orderId] and returns its private path.
  Future<String> uploadProof(String orderId, Uint8List bytes) async {
    final data = await _food.call('uploadImage', {
      'base64': base64Encode(bytes),
      'orderId': orderId,
    });
    return data.str('path');
  }

  Future<void> attachProof(String orderId, String path) =>
      _food.call('attachProof', {'orderId': orderId, 'path': path});

  /// Marks the order delivered. [idempotencyKey] must be stable across retries.
  Future<void> complete(String orderId, String idempotencyKey) => _food.call(
    'complete',
    {'orderId': orderId, 'idempotencyKey': idempotencyKey},
  );

  /// Five-minute signed URL for a private chat or proof photo path.
  Future<({String url, int expiresAt})> imageUrl(String path) async {
    final data = await _food.call('imageUrl', {'path': path});
    return (url: data.str('url'), expiresAt: data.integer('expiresAt'));
  }

  Future<void> registerDevice(String token) =>
      _food.call('registerDevice', {'token': token});
  Future<void> unregisterDevice(String token) =>
      _food.call('unregisterDevice', {'token': token});
}
