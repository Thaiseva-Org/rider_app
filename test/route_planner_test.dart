import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:thaiseva_rider/features/map/service/route_planner.dart';

/// Points along one street: x km east of the start.
LatLng _km(double x) => LatLng(13.75, 100.50 + x / 108.0);

void main() {
  test('collects an order on the way before delivering the first', () {
    // Order A: pickup 1 km, drop 4 km. Order B: pickup 2 km, drop 3 km.
    final points = [_km(1), _km(4), _km(2), _km(3)];
    final after = <int?>[null, 0, null, 2];
    expect(planStopOrder(_km(0), points, after), [0, 2, 3, 1]);
  });

  test('never visits a drop-off before its pickup', () {
    // The drop-off is closest to the rider, but its pickup is far away.
    final points = [_km(5), _km(0.5)];
    final after = <int?>[null, 0];
    expect(planStopOrder(_km(0), points, after), [0, 1]);
  });

  test('picked-up orders only need their drop-off', () {
    final points = [_km(3), _km(1)];
    final after = <int?>[null, null];
    expect(planStopOrder(_km(0), points, after), [1, 0]);
  });

  test('greedy fallback for many stops keeps pickup before drop', () {
    final points = <LatLng>[];
    final after = <int?>[];
    for (var i = 0; i < 8; i++) {
      points
        ..add(_km(i.toDouble()))
        ..add(_km(i + 0.5));
      after
        ..add(null)
        ..add(points.length - 2);
    }
    final order = planStopOrder(_km(0), points, after, exactLimit: 4);
    expect(order.toSet().length, points.length);
    for (var i = 0; i < points.length; i++) {
      final pre = after[i];
      if (pre != null) {
        expect(order.indexOf(pre) < order.indexOf(i), isTrue);
      }
    }
  });
}
