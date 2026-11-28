import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_services.dart';
import '../../../core/network/api_client.dart';
import '../../../core/storage/pending_store.dart';
import '../../auth/service/auth_provider.dart';
import '../../home/service/sync_provider.dart';
import '../model/trip.dart';
import 'transport_service.dart';

final transportServiceProvider = Provider<TransportService>(
  (ref) => ref.watch(appServicesProvider).transport,
);

/// Shared transport error routing (guide §11).
void handleTransportError(Ref ref, ApiException e) {
  if (e.isUnauthenticated) {
    unawaited(ref.read(authProvider.notifier).handleUnauthenticated());
  } else if (e.isPermissionDenied &&
      e.message.toLowerCase().contains('access')) {
    // "Transport access is disabled / changed" — Food is unaffected.
    ref.read(authProvider.notifier).transportAccessLost();
  }
}

@immutable
class TripListState {
  final List<Trip> trips;
  final String? cursor;
  final bool loadingMore;
  const TripListState(this.trips, this.cursor, {this.loadingMore = false});
  bool get hasMore => cursor != null;
}

/// Paged trips for one filter. Pages are merged by booking ID and sorted by
/// schedule; empty filtered pages keep paging while a cursor remains.
final tripsProvider =
    AsyncNotifierProvider.family<TripListNotifier, TripListState, TripFilter>(
      TripListNotifier.new,
    );

class TripListNotifier extends AsyncNotifier<TripListState> {
  TripListNotifier(this.filter);
  final TripFilter filter;

  TransportService get _service => ref.read(transportServiceProvider);

  /// Auto-pages until this many trips are visible (or pages run out).
  static const _targetVisible = 10;
  static const _maxAutoPages = 6;

  @override
  Future<TripListState> build() async {
    ref.watch(riderUidProvider);
    ref.watch(refreshTickProvider);
    final enabled = ref.watch(
      sessionProvider.select((s) => s?.hasTransport ?? false),
    );
    if (!enabled) return const TripListState([], null);
    return _load(const [], null);
  }

  Future<TripListState> _load(List<Trip> existing, String? cursor) async {
    final byId = {for (final t in existing) t.id: t};
    var next = cursor;
    var pages = 0;
    try {
      do {
        final page = await _service.jobs(filter: filter, cursor: next);
        for (final t in page.trips) {
          byId[t.id] = t;
        }
        next = page.nextCursor;
        pages++;
      } while (next != null &&
          byId.length - existing.length < _targetVisible &&
          pages < _maxAutoPages);
      ref.read(syncStatusProvider.notifier).transportOk();
    } on ApiException catch (e) {
      ref.read(syncStatusProvider.notifier).transportFailed(e.message);
      handleTransportError(ref, e);
      rethrow;
    }
    return TripListState(_sorted(byId.values), next);
  }

  List<Trip> _sorted(Iterable<Trip> trips) {
    final list = trips.toList();
    final history = filter == TripFilter.history;
    list.sort((a, b) {
      final ta = a.scheduledAt?.millisecondsSinceEpoch ?? 0;
      final tb = b.scheduledAt?.millisecondsSinceEpoch ?? 0;
      return history ? tb.compareTo(ta) : ta.compareTo(tb);
    });
    return list;
  }

  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || !current.hasMore || current.loadingMore) return;
    state = AsyncData(
      TripListState(current.trips, current.cursor, loadingMore: true),
    );
    try {
      state = AsyncData(await _load(current.trips, current.cursor));
    } on ApiException {
      state = AsyncData(TripListState(current.trips, current.cursor));
    }
  }

  Future<void> refresh() async {
    try {
      state = AsyncData(await _load(const [], null));
    } on ApiException catch (e) {
      if (!state.hasValue) state = AsyncError(e, StackTrace.current);
    }
  }

  /// Replace a trip with a confirmed server result.
  void upsert(Trip trip) {
    final current = state.value;
    if (current == null) return;
    final list = [for (final t in current.trips) t.id == trip.id ? trip : t];
    state = AsyncData(TripListState(list, current.cursor));
  }
}

/// Fresh `jobDetails` for one booking — the source of truth for controls.
final tripDetailProvider = AsyncNotifierProvider.autoDispose
    .family<TripDetailNotifier, Trip, String>(TripDetailNotifier.new);

class TripDetailNotifier extends AsyncNotifier<Trip> {
  TripDetailNotifier(this.bookingId);
  final String bookingId;

  @override
  Future<Trip> build() async {
    ref.watch(riderUidProvider);
    try {
      final trip = await ref
          .read(transportServiceProvider)
          .jobDetails(bookingId);
      ref.read(syncStatusProvider.notifier).transportOk();
      return trip;
    } on ApiException catch (e) {
      handleTransportError(ref, e);
      rethrow;
    }
  }

  Future<void> refresh() async {
    try {
      final trip = await ref
          .read(transportServiceProvider)
          .jobDetails(bookingId);
      state = AsyncData(trip);
      ref.read(syncStatusProvider.notifier).transportOk();
    } on ApiException catch (e) {
      handleTransportError(ref, e);
      state = AsyncError(e, StackTrace.current);
    }
  }

  void set(Trip trip) => state = AsyncData(trip);
}

/// Active trips for Home (first page set of the `active` filter).
final activeTripsProvider = Provider<List<Trip>>((ref) {
  return ref.watch(tripsProvider(TripFilter.active)).value?.trips ?? const [];
});

final newTripAssignmentsProvider = Provider<List<Trip>>(
  (ref) =>
      ref.watch(activeTripsProvider).where((t) => t.needsAcknowledge).toList(),
);

// ─── Trip mutations ─────────────────────────────────────────────

@immutable
class TripActionState {
  final String? busy;
  final String? error;

  /// A sent-but-unconfirmed action restored from storage.
  final Map<String, dynamic>? pending;

  const TripActionState({this.busy, this.error, this.pending});
}

final tripActionProvider = NotifierProvider.autoDispose
    .family<TripActionController, TripActionState, String>(
      TripActionController.new,
    );

class TripActionController extends Notifier<TripActionState> {
  TripActionController(this.bookingId);
  final String bookingId;

  String get _uid => ref.read(riderUidProvider);
  String get _prefix => 'trip:$bookingId:';

  @override
  TripActionState build() {
    ref.watch(riderUidProvider);
    unawaited(_restore());
    return const TripActionState();
  }

  Future<void> _restore() async {
    final all = await PendingStore.withPrefix(_uid, _prefix);
    if (!ref.mounted || all.isEmpty) return;
    state = TripActionState(pending: all.values.first);
  }

  /// Drops queued actions made against an older assignment version — they
  /// must never be replayed after reassignment (guide §2.4).
  Future<void> reconcile(Trip trip) async {
    final p = state.pending;
    if (p == null) return;
    if (p['assignmentVersion'] != trip.assignmentVersion || !trip.isActive) {
      await PendingStore.removePrefix(_uid, _prefix);
      if (ref.mounted) {
        state = TripActionState(busy: state.busy, error: state.error);
      }
    }
  }

  Future<bool> _mutate(
    String label,
    Trip trip,
    Map<String, dynamic> fields,
  ) async {
    if (state.busy != null) return false;
    final uid = _uid;
    final action = fields['action'] as String;
    final intent =
        '$_prefix'
        'v${trip.assignmentVersion}:$action:${fields['stage'] ?? ''}';
    state = TripActionState(busy: label);

    var payload = await PendingStore.get(uid, intent);
    // Same intent, different content (e.g. new issue text) is a new action.
    final sameContent =
        payload != null &&
        payload['reason'] == fields['reason'] &&
        payload['amount'] == fields['amount'];
    if (!sameContent) {
      payload = {
        ...fields,
        'bookingId': bookingId,
        'assignmentVersion': trip.assignmentVersion,
        'requestId': RiderApi.newId(action),
      };
      await PendingStore.put(uid, intent, payload);
    }

    try {
      final result = await ref.read(transportServiceProvider).mutate(payload);
      await PendingStore.remove(uid, intent);
      if (!ref.mounted) return true;
      ref.read(tripDetailProvider(bookingId).notifier).set(result.job);
      for (final f in TripFilter.values) {
        if (ref.read(tripsProvider(f).exists)) {
          ref.read(tripsProvider(f).notifier).upsert(result.job);
        }
      }
      // List membership (active → history) may change; refresh in background.
      ref.read(refreshTickProvider.notifier).bump();
      state = const TripActionState();
      return true;
    } on ApiException catch (e) {
      if (!e.isTransient) await PendingStore.remove(uid, intent);
      if (!ref.mounted) return false;
      handleTransportError(ref, e);
      state = TripActionState(
        error: e.message,
        pending: e.isTransient ? payload : null,
      );
      if (e.isStale || e.isPermissionDenied || e.isConflict) {
        // Refresh canonical state; the rider chooses again (no auto-replay).
        unawaited(ref.read(tripDetailProvider(bookingId).notifier).refresh());
      }
      return false;
    }
  }

  Future<bool> advance(Trip trip) {
    final next = trip.nextAction;
    if (next == null) return Future.value(false);
    return _mutate(next.action, trip, {
      'action': next.action,
      'stage': ?next.stage,
    });
  }

  Future<bool> reportIssue(Trip trip, String reason) => _mutate(
    'reportIssue',
    trip,
    {'action': 'reportIssue', 'reason': reason.trim()},
  );

  /// Always the exact current `remainingBalance` from a fresh `jobDetails`.
  Future<bool> collectCash(Trip trip) => _mutate('collectCash', trip, {
    'action': 'collectCash',
    'amount': trip.remainingBalance,
  });

  /// Retry the restored pending action with its original request ID.
  Future<bool> retryPending(Trip trip) async {
    final p = state.pending;
    if (p == null) return false;
    await reconcile(trip);
    if (state.pending == null) return false;
    final fields = Map<String, dynamic>.from(p)
      ..removeWhere((k, _) => k.startsWith('_'));
    return _mutate(fields['action'] as String, trip, fields);
  }

  void clearError() => state = TripActionState(pending: state.pending);
}
