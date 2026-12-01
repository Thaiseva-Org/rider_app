import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/storage/pending_store.dart';
import '../../auth/service/auth_provider.dart';
import '../../food_delivery/service/food_jobs_provider.dart';
import '../../transport/service/transport_provider.dart';

enum RiderStatus { offline, available, busy }

@immutable
class AvailabilityState {
  final bool available;
  final bool saving;
  final String? error;
  const AvailabilityState({
    this.available = false,
    this.saving = false,
    this.error,
  });
}

/// Available / Offline toggle. One switch updates both Food
/// (`foodRiderPortal availability`) and Taxi/Van
/// (`transportRiderPortal availability`) for the modules this login has.
///
/// The Food backend has no read-back for availability, so the last value the
/// server confirmed is remembered on the device.
final availabilityProvider =
    NotifierProvider<AvailabilityNotifier, AvailabilityState>(
      AvailabilityNotifier.new,
    );

class AvailabilityNotifier extends Notifier<AvailabilityState> {
  static const _key = 'availability';

  @override
  AvailabilityState build() {
    final uid = ref.watch(riderUidProvider);
    final session = ref.read(sessionProvider);
    final transportAvailable = session?.transport?.availability == 'available';
    unawaited(_restore(uid, transportAvailable));
    return AvailabilityState(available: transportAvailable);
  }

  Future<void> _restore(String uid, bool transportAvailable) async {
    if (uid.isEmpty) return;
    final stored = await RiderPrefs.getString(uid, _key);
    if (!ref.mounted) return;
    final session = ref.read(sessionProvider);
    // Transport reports its server value; Food falls back to the device copy.
    final available = session?.hasTransport == true && session?.hasFood != true
        ? transportAvailable
        : stored == 'available';
    state = AvailabilityState(available: available);
  }

  Future<void> set(bool available) async {
    if (state.saving) return;
    final previous = state.available;
    state = AvailabilityState(available: available, saving: true);
    final session = ref.read(sessionProvider);
    try {
      await Future.wait([
        if (session?.hasFood == true)
          ref.read(foodServiceProvider).setAvailability(available),
        if (session?.hasTransport == true)
          ref.read(transportServiceProvider).setAvailability(available),
      ]);
      await RiderPrefs.setString(
        ref.read(riderUidProvider),
        _key,
        available ? 'available' : 'offline',
      );
      if (ref.mounted) state = AvailabilityState(available: available);
    } on ApiException catch (e) {
      // Nothing appears successful until the server confirms.
      if (ref.mounted) {
        state = AvailabilityState(available: previous, error: e.message);
      }
    }
  }

  void clearError() => state = AvailabilityState(available: state.available);
}

/// Available + an acknowledged job in progress = Busy.
final riderStatusProvider = Provider<RiderStatus>((ref) {
  final available = ref.watch(availabilityProvider.select((s) => s.available));
  final activeFood = ref.watch(activeFoodJobsProvider).isNotEmpty;
  final activeTrip = ref
      .watch(activeTripsProvider)
      .any((t) => !t.needsAcknowledge);
  if (activeFood || activeTrip) return RiderStatus.busy;
  return available ? RiderStatus.available : RiderStatus.offline;
});
