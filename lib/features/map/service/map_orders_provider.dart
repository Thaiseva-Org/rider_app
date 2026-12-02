import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../core/maps/job_route_map.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../auth/service/auth_provider.dart';
import '../../food_delivery/model/food_job.dart';
import '../../food_delivery/service/food_jobs_provider.dart';
import '../../transport/model/trip.dart';
import '../../transport/service/transport_provider.dart';

/// One accepted order on the Map tab: its numbered pickup (P1, P2 …) and
/// drop-off (D1, D2 …) and the colour that ties the two together.
class MapOrder {
  final int number;
  final Color color;
  final FoodJob? food;
  final Trip? trip;
  final LatLng? pickup;
  final LatLng? drop;
  final String pickupTitle;
  final String pickupAddress;
  final String dropTitle;
  final String dropAddress;

  /// Food received / passenger on board: only the drop-off is left.
  final bool pickedUp;

  const MapOrder({
    required this.number,
    required this.color,
    this.food,
    this.trip,
    required this.pickup,
    required this.drop,
    required this.pickupTitle,
    required this.pickupAddress,
    required this.dropTitle,
    required this.dropAddress,
    required this.pickedUp,
  });

  String get id => food?.id ?? trip!.id;
  String get shortId => food?.shortId ?? trip!.shortId;
  String get pickupTag => 'P$number';
  String get dropTag => 'D$number';
  bool get hasLocation => pickup != null || drop != null;

  ({String label, Tone tone}) get badge {
    final f = food;
    if (f != null) {
      final b = f.statusBadge;
      return (label: b.label, tone: b.tone);
    }
    return trip!.badge;
  }
}

/// Order colours, in the order orders are numbered.
const mapOrderColors = [
  AppColors.navy700,
  AppColors.orange600,
  AppColors.success600,
  AppColors.violet600,
  AppColors.danger600,
  Color(0xFF0891B2), // teal
  Color(0xFFDB2777), // pink
  AppColors.warning700,
];

/// Every order the rider has accepted and not finished — Food deliveries
/// first (oldest acknowledgement first), then Taxi & Van trips.
final mapOrdersProvider = Provider<List<MapOrder>>((ref) {
  final hasTransport = ref.watch(
    sessionProvider.select((s) => s?.hasTransport ?? false),
  );
  final food = [...ref.watch(activeFoodJobsProvider)]
    ..sort((a, b) {
      final byTime = Formatters.millis(a.acknowledgedAt)
          .compareTo(Formatters.millis(b.acknowledgedAt));
      return byTime != 0 ? byTime : a.id.compareTo(b.id);
    });
  final trips = hasTransport
      ? ref
            .watch(activeTripsProvider)
            .where((t) => !t.needsAcknowledge)
            .toList()
      : const <Trip>[];

  final orders = <MapOrder>[];
  Color nextColor() => mapOrderColors[orders.length % mapOrderColors.length];

  for (final j in food) {
    orders.add(
      MapOrder(
        number: orders.length + 1,
        color: nextColor(),
        food: j,
        pickup: latLngFrom(j.pickupLocation),
        drop: latLngFrom(j.destination),
        pickupTitle: j.restaurant,
        pickupAddress: j.pickupAddress,
        dropTitle: j.customer,
        dropAddress: j.deliveryAddress,
        pickedUp:
            j.stage == FoodStage.pickedUp ||
            j.stage == FoodStage.outForDelivery,
      ),
    );
  }
  for (final t in trips) {
    orders.add(
      MapOrder(
        number: orders.length + 1,
        color: nextColor(),
        trip: t,
        pickup: latLngFrom(t.pickupRaw),
        drop: latLngFrom(t.destinationRaw),
        pickupTitle: t.customerName,
        pickupAddress: t.pickup,
        dropTitle: 'Drop-off',
        dropAddress: t.destination,
        pickedUp: t.stage == TripStage.tripStarted,
      ),
    );
  }
  return orders;
});
