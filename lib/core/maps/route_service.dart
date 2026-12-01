import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';

/// One leg drawn on the job map.
class RouteLeg {
  final List<LatLng> points;
  final int? meters;
  final int? seconds;

  /// False when the road route was unavailable and this is a straight line.
  final bool onRoads;

  const RouteLeg(this.points, {this.meters, this.seconds, this.onRoads = true});

  factory RouteLeg.straight(LatLng from, LatLng to) => RouteLeg(
    [from, to],
    meters: _haversine(from, to).round(),
    onRoads: false,
  );
}

/// Road routes from the Google Routes API, cached in memory. Any failure
/// (no network, API not enabled on the key, quota) falls back to a straight
/// line, so the map always shows something.
class RouteService {
  RouteService._();
  static final instance = RouteService._();

  static final _endpoint = Uri.parse(
    'https://routes.googleapis.com/directions/v2:computeRoutes',
  );

  final _cache = <String, RouteLeg>{};
  bool _disabled = false;

  /// [motorbike] avoids tolls and highways like the Food delivery-fee routes.
  Future<RouteLeg> route(
    LatLng from,
    LatLng to, {
    bool motorbike = false,
  }) async {
    final key =
        '${_round(from)}|${_round(to)}|${motorbike ? 'm' : 'c'}'; // ~10 m grid
    final cached = _cache[key];
    if (cached != null) return cached;
    if (_disabled || AppConfig.mapsApiKey.isEmpty) {
      return RouteLeg.straight(from, to);
    }
    try {
      final response = await http
          .post(
            _endpoint,
            headers: {
              'Content-Type': 'application/json',
              'X-Goog-Api-Key': AppConfig.mapsApiKey,
              'X-Goog-FieldMask': 'routes.polyline.encodedPolyline,routes.distanceMeters,routes.duration',
              if (!kIsWeb && Platform.isAndroid)
                'X-Android-Package': AppConfig.appPackageId,
              if (!kIsWeb && Platform.isIOS)
                'X-Ios-Bundle-Identifier': AppConfig.appPackageId,
            },
            body: jsonEncode({
              'origin': _waypoint(from),
              'destination': _waypoint(to),
              'travelMode': 'DRIVE',
              'routingPreference': 'TRAFFIC_UNAWARE',
              if (motorbike)
                'routeModifiers': {'avoidTolls': true, 'avoidHighways': true},
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 403 || response.statusCode == 400) {
        // Key not allowed / API not enabled: stop asking this session.
        _disabled = true;
        debugPrint('Routes API unavailable (${response.statusCode}).');
        return RouteLeg.straight(from, to);
      }
      if (response.statusCode != 200) return RouteLeg.straight(from, to);
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final routes = body['routes'] as List?;
      if (routes == null || routes.isEmpty) return RouteLeg.straight(from, to);
      final r = routes.first as Map<String, dynamic>;
      final encoded = (r['polyline'] as Map?)?['encodedPolyline'] as String?;
      if (encoded == null || encoded.isEmpty) {
        return RouteLeg.straight(from, to);
      }
      final leg = RouteLeg(
        decodePolyline(encoded),
        meters: (r['distanceMeters'] as num?)?.round(),
        seconds: int.tryParse(
          '${r['duration'] ?? ''}'.replaceAll(RegExp(r'[^0-9]'), ''),
        ),
      );
      _cache[key] = leg;
      return leg;
    } catch (e) {
      debugPrint('Route request failed: $e');
      return RouteLeg.straight(from, to);
    }
  }

  static Map<String, dynamic> _waypoint(LatLng p) => {
    'location': {
      'latLng': {'latitude': p.latitude, 'longitude': p.longitude},
    },
  };

  static String _round(LatLng p) =>
      '${p.latitude.toStringAsFixed(4)},${p.longitude.toStringAsFixed(4)}';
}

/// Google encoded-polyline decoder.
List<LatLng> decodePolyline(String encoded) {
  final points = <LatLng>[];
  var index = 0, lat = 0, lng = 0;
  while (index < encoded.length) {
    for (var i = 0; i < 2; i++) {
      var shift = 0, result = 0, b = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20 && index < encoded.length);
      final delta = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      if (i == 0) {
        lat += delta;
      } else {
        lng += delta;
      }
    }
    points.add(LatLng(lat / 1e5, lng / 1e5));
  }
  return points;
}

double distanceMeters(LatLng a, LatLng b) => _haversine(a, b);

double _haversine(LatLng a, LatLng b) {
  const r = 6371008.8;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(b.latitude - a.latitude);
  final dLng = rad(b.longitude - a.longitude);
  final h =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(rad(a.latitude)) *
          math.cos(rad(b.latitude)) *
          math.pow(math.sin(dLng / 2), 2);
  return 2 * r * math.asin(math.sqrt(h.clamp(0, 1)));
}

/// What is left of a route from the rider's live position.
class RouteProgress {
  /// Rider → nearest point on the route → … → destination.
  final List<LatLng> points;

  /// Remaining distance along [points].
  final double meters;

  /// How far the rider is from the route (large = took another road).
  final double offRouteMeters;

  const RouteProgress(this.points, this.meters, this.offRouteMeters);
}

/// Trims [route] to the part still ahead of [rider]: finds the closest
/// segment, starts the line at the rider and drops what was already passed.
RouteProgress progressAlong(List<LatLng> route, LatLng rider) {
  if (route.isEmpty) return RouteProgress([rider], 0, 0);
  if (route.length == 1) {
    final d = distanceMeters(rider, route.first);
    return RouteProgress([rider, route.first], d, d);
  }
  // Local flat projection (metres) centred on the rider; fine at city scale.
  final cosLat = math.cos(rider.latitude * math.pi / 180);
  ({double x, double y}) xy(LatLng p) => (
    x: (p.longitude - rider.longitude) * 111320 * cosLat,
    y: (p.latitude - rider.latitude) * 110540,
  );

  var bestIndex = 0;
  var bestDistance = double.infinity;
  for (var i = 0; i < route.length - 1; i++) {
    final a = xy(route[i]);
    final b = xy(route[i + 1]);
    final dx = b.x - a.x, dy = b.y - a.y;
    final len2 = dx * dx + dy * dy;
    final t = len2 == 0 ? 0.0 : (-(a.x * dx + a.y * dy) / len2).clamp(0.0, 1.0);
    final qx = a.x + t * dx, qy = a.y + t * dy;
    final d = math.sqrt(qx * qx + qy * qy);
    if (d < bestDistance) {
      bestDistance = d;
      bestIndex = i;
    }
  }

  final ahead = route.sublist(bestIndex + 1);
  var meters = distanceMeters(rider, ahead.first);
  for (var i = 0; i < ahead.length - 1; i++) {
    meters += distanceMeters(ahead[i], ahead[i + 1]);
  }
  return RouteProgress([rider, ...ahead], meters, bestDistance);
}
