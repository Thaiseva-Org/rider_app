import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../core/maps/route_service.dart';
import '../../transport/model/trip.dart';
import 'map_orders_provider.dart';

/// One stop on the rider's combined route.
class PlanStop {
  final MapOrder order;
  final bool isPickup;
  const PlanStop(this.order, {required this.isPickup});

  LatLng get point => isPickup ? order.pickup! : order.drop!;
  String get tag => isPickup ? order.pickupTag : order.dropTag;
  String get title => isPickup ? order.pickupTitle : order.dropTitle;
  String get address => isPickup ? order.pickupAddress : order.dropAddress;

  /// Identity for "did the plan change" checks.
  String get key => '${order.id}:${isPickup ? 'p' : 'd'}:$point';
}

/// Whether an order belongs on today's route. Taxi/Van trips join once the
/// driver is on the way — an acknowledged trip may be booked for later.
bool _routable(MapOrder o) {
  final t = o.trip;
  if (t == null) return true;
  return t.stage == TripStage.onTheWay ||
      t.stage == TripStage.arrived ||
      t.stage == TripStage.tripStarted;
}

/// The shortest order to visit every remaining stop of [orders], starting
/// at [start] (the rider), always collecting an order before delivering it.
/// Already-collected orders only need their drop-off.
List<PlanStop> planRoute(LatLng? start, List<MapOrder> orders) {
  final stops = <PlanStop>[];
  final after = <int?>[];
  for (final o in orders.where(_routable)) {
    int? pickupIndex;
    if (!o.pickedUp && o.pickup != null) {
      pickupIndex = stops.length;
      stops.add(PlanStop(o, isPickup: true));
      after.add(null);
    }
    if (o.drop != null) {
      stops.add(PlanStop(o, isPickup: false));
      after.add(pickupIndex);
    }
  }
  final order = planStopOrder(start, [for (final s in stops) s.point], after);
  return [for (final i in order) stops[i]];
}

/// Visiting order of [points] (indexes) that minimises the straight-line
/// distance from [start]. `after[i]`, when set, is a stop that must come
/// before stop `i`. Exact for up to [exactLimit] stops, greedy beyond.
List<int> planStopOrder(
  LatLng? start,
  List<LatLng> points,
  List<int?> after, {
  int exactLimit = 12,
}) {
  final n = points.length;
  if (n == 0) return const [];
  final d = [
    for (final a in points) [for (final b in points) distanceMeters(a, b)],
  ];
  final s = [
    for (final p in points) start == null ? 0.0 : distanceMeters(start, p),
  ];
  bool ready(int j, int visited) {
    final pre = after[j];
    return pre == null || visited & (1 << pre) != 0;
  }

  if (n > exactLimit) {
    // Nearest next stop that is allowed.
    final result = <int>[];
    var visited = 0;
    int? at;
    while (result.length < n) {
      var best = -1;
      var bestCost = double.infinity;
      for (var j = 0; j < n; j++) {
        if (visited & (1 << j) != 0 || !ready(j, visited)) continue;
        final cost = at == null ? s[j] : d[at][j];
        if (cost < bestCost) {
          bestCost = cost;
          best = j;
        }
      }
      if (best < 0) break;
      result.add(best);
      visited |= 1 << best;
      at = best;
    }
    return result;
  }

  // Held–Karp over visited sets, honouring the pickup-before-drop rule.
  final full = (1 << n) - 1;
  final cost = List.filled((1 << n) * n, double.infinity);
  final parent = List.filled((1 << n) * n, -1);
  for (var j = 0; j < n; j++) {
    if (after[j] == null) cost[(1 << j) * n + j] = s[j];
  }
  for (var mask = 1; mask <= full; mask++) {
    for (var last = 0; last < n; last++) {
      final c = cost[mask * n + last];
      if (c == double.infinity) continue;
      for (var j = 0; j < n; j++) {
        if (mask & (1 << j) != 0 || !ready(j, mask)) continue;
        final next = mask | (1 << j);
        final nc = c + d[last][j];
        if (nc < cost[next * n + j]) {
          cost[next * n + j] = nc;
          parent[next * n + j] = last;
        }
      }
    }
  }
  var last = -1;
  var best = double.infinity;
  for (var j = 0; j < n; j++) {
    if (cost[full * n + j] < best) {
      best = cost[full * n + j];
      last = j;
    }
  }
  if (last < 0) return List.generate(n, (i) => i);
  final result = <int>[];
  var mask = full;
  while (last >= 0) {
    result.add(last);
    final p = parent[mask * n + last];
    mask &= ~(1 << last);
    last = p;
  }
  return result.reversed.toList();
}
