import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:thaiseva_rider/core/maps/job_route_map.dart';
import 'package:thaiseva_rider/core/maps/route_service.dart';

void main() {
  test('decodes a Google encoded polyline', () {
    // Example from Google's polyline algorithm documentation.
    final points = decodePolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@');
    expect(points, hasLength(3));
    expect(points[0].latitude, closeTo(38.5, 1e-5));
    expect(points[0].longitude, closeTo(-120.2, 1e-5));
    expect(points[2].latitude, closeTo(43.252, 1e-5));
    expect(points[2].longitude, closeTo(-126.453, 1e-5));
  });

  test('straight-line fallback measures the distance', () {
    final leg = RouteLeg.straight(
      const LatLng(13.7563, 100.5018),
      const LatLng(13.7563, 100.5118),
    );
    expect(leg.onRoads, isFalse);
    expect(leg.meters, inInclusiveRange(1070, 1090)); // ~1.08 km
  });

  group('progressAlong', () {
    // A straight road east, ~1.08 km per 0.01° of longitude in Bangkok.
    const route = [
      LatLng(13.7500, 100.5000),
      LatLng(13.7500, 100.5100),
      LatLng(13.7500, 100.5200),
    ];

    test('line starts at the rider and drops what was passed', () {
      final p = progressAlong(route, const LatLng(13.7500, 100.5150));
      expect(p.points.first, const LatLng(13.7500, 100.5150));
      expect(p.points, isNot(contains(route[0])));
      expect(p.points, isNot(contains(route[1])));
      expect(p.points.last, route.last);
      expect(p.meters, inInclusiveRange(520, 560)); // ~0.54 km left
      expect(p.offRouteMeters, lessThan(1));
    });

    test('remaining distance shrinks as the rider moves', () {
      final early = progressAlong(route, const LatLng(13.7500, 100.5020));
      final later = progressAlong(route, const LatLng(13.7500, 100.5120));
      expect(later.meters, lessThan(early.meters));
    });

    test('detects a rider who left the route', () {
      final p = progressAlong(route, const LatLng(13.7510, 100.5050));
      expect(p.offRouteMeters, inInclusiveRange(100, 120)); // ~110 m north
    });
  });

  test('reads backend and Firestore coordinate shapes', () {
    expect(latLngFrom({'lat': 13.7, 'lng': 100.5}), const LatLng(13.7, 100.5));
    expect(
      latLngFrom({'latitude': '13.7', 'longitude': '100.5'}),
      const LatLng(13.7, 100.5),
    );
    expect(latLngFrom('Sukhumvit 11'), isNull);
    expect(latLngFrom(null), isNull);
  });
}
