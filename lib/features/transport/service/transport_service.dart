import '../../../core/network/api_client.dart';
import '../../../core/utils/formatters.dart';
import '../model/trip.dart';

enum TripFilter {
  active('active', 'Active'),
  upcoming('upcoming', 'Upcoming'),
  history('history', 'History'),
  all('all', 'All');

  final String wire;
  final String label;
  const TripFilter(this.wire, this.label);
}

class TripPage {
  final List<Trip> trips;
  final String? nextCursor;
  const TripPage(this.trips, this.nextCursor);
}

class TripMutationResult {
  final Trip job;
  final bool alreadyApplied;
  const TripMutationResult(this.job, this.alreadyApplied);
}

/// `transportRiderPortal` (asia-east2) — Taxi & Van driver actions.
class TransportService {
  final RiderApi _api;
  TransportService({RiderApi? api}) : _api = api ?? RiderApi.instance;

  Callable get _portal => _api.transport;

  Future<TransportProfile> profile() async =>
      TransportProfile.fromMap(await _portal.call('profile'));

  /// One page. A filtered page may be empty while still returning a cursor;
  /// callers keep paging until `nextCursor` is null (guide §5).
  Future<TripPage> jobs({
    required TripFilter filter,
    String? cursor,
    int limit = 30,
  }) async {
    final data = await _portal.call('jobs', {
      'filter': filter.wire,
      'limit': limit,
      'cursor': ?cursor,
    });
    return TripPage([
      for (final j in data.maps('jobs')) Trip.fromMap(j),
    ], data['nextCursor'] as String?);
  }

  Future<Trip> jobDetails(String bookingId) async {
    final data = await _portal.call('jobDetails', {'bookingId': bookingId});
    return Trip.fromMap(data.sub('job'));
  }

  Future<String> setAvailability(bool available) async {
    final data = await _portal.call('availability', {
      'value': available ? 'available' : 'offline',
    });
    return data.str('availability');
  }

  /// acknowledge / updateStage / reportIssue / collectCash / completeTrip.
  /// [payload] must be the persisted pending payload so retries reuse the
  /// same `requestId` and identical content.
  Future<TripMutationResult> mutate(Map<String, dynamic> payload) async {
    final fields = Map<String, dynamic>.from(payload)
      ..removeWhere((k, _) => k.startsWith('_') || k == 'action');
    final data = await _portal.call(payload['action'] as String, fields);
    return TripMutationResult(
      Trip.fromMap(data.sub('job')),
      data.flag('alreadyApplied'),
    );
  }

  Future<void> registerDevice(String token) =>
      _portal.call('registerDevice', {'token': token});
  Future<void> unregisterDevice(String token) =>
      _portal.call('unregisterDevice', {'token': token});
}
