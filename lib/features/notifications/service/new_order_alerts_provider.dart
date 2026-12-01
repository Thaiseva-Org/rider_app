import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/service/auth_provider.dart';
import '../../food_delivery/model/food_job.dart';
import '../../food_delivery/service/food_jobs_provider.dart';
import '../../transport/model/trip.dart';
import '../../transport/service/transport_provider.dart';

/// One new assignment that should ring and pop up: a Food order or a
/// Taxi/Van trip still waiting for the rider's acknowledgement.
class NewOrderAlert {
  final FoodJob? food;
  final Trip? trip;

  const NewOrderAlert.food(FoodJob this.food) : trip = null;
  const NewOrderAlert.trip(Trip this.trip) : food = null;

  String get key => food != null ? 'food:${food!.id}' : 'trip:${trip!.id}';
}

/// Alerts the rider closed with ✕. They stay on Home under "New
/// assignments" but stop ringing. Cleared when the signed-in rider changes.
final dismissedOrderAlertsProvider =
    NotifierProvider<DismissedOrderAlerts, Set<String>>(
      DismissedOrderAlerts.new,
    );

class DismissedOrderAlerts extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    ref.watch(riderUidProvider);
    return const {};
  }

  void dismiss(String key) => state = {...state, key};
}

/// New assignments that still need the pop-up, oldest first in each module.
final pendingOrderAlertsProvider = Provider<List<NewOrderAlert>>((ref) {
  final dismissed = ref.watch(dismissedOrderAlertsProvider);
  final hasTransport = ref.watch(
    sessionProvider.select((s) => s?.hasTransport ?? false),
  );
  final food = ref.watch(newFoodAssignmentsProvider);
  final trips = hasTransport
      ? ref.watch(newTripAssignmentsProvider)
      : const <Trip>[];
  return [
    for (final job in food.reversed) NewOrderAlert.food(job),
    for (final trip in trips) NewOrderAlert.trip(trip),
  ].where((a) => !dismissed.contains(a.key)).toList();
});
