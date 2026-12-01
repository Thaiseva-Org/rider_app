import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

enum LocationIssue { serviceOff, denied, deniedForever }

/// The rider's live position for the job map, or why it is unavailable.
class RiderLocation {
  final LatLng? position;

  /// Direction of travel in degrees (0 = north), only while moving.
  final double? heading;
  final LocationIssue? issue;

  const RiderLocation.at(LatLng this.position, {this.heading}) : issue = null;
  const RiderLocation.unavailable(LocationIssue this.issue)
    : position = null,
      heading = null;
}

/// Frequent, navigation-grade updates while a job map is on screen.
LocationSettings _settings() {
  if (Platform.isAndroid) {
    return AndroidSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 5,
      intervalDuration: const Duration(seconds: 2),
    );
  }
  if (Platform.isIOS) {
    return AppleSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      activityType: ActivityType.automotiveNavigation,
      distanceFilter: 5,
      pauseLocationUpdatesAutomatically: false,
    );
  }
  return const LocationSettings(
    accuracy: LocationAccuracy.high,
    distanceFilter: 5,
  );
}

RiderLocation _fromPosition(Position p) => RiderLocation.at(
  LatLng(p.latitude, p.longitude),
  // GPS heading is noise when standing still.
  heading: p.speed > 1 && p.heading >= 0 ? p.heading : null,
);

/// Live position while a job map is on screen (stops when it closes).
/// Invalidate it after the rider turns location on or grants permission.
final riderLocationProvider = StreamProvider.autoDispose<RiderLocation>((
  ref,
) async* {
  if (!await Geolocator.isLocationServiceEnabled()) {
    yield const RiderLocation.unavailable(LocationIssue.serviceOff);
    return;
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.deniedForever) {
    yield const RiderLocation.unavailable(LocationIssue.deniedForever);
    return;
  }
  if (permission == LocationPermission.denied ||
      permission == LocationPermission.unableToDetermine) {
    yield const RiderLocation.unavailable(LocationIssue.denied);
    return;
  }

  final last = await Geolocator.getLastKnownPosition();
  if (last != null) yield _fromPosition(last);
  yield* Geolocator.getPositionStream(locationSettings: _settings())
      .map(_fromPosition);
});

/// Opens the system screen (or permission prompt) that fixes [issue].
Future<void> fixLocationIssue(LocationIssue issue) async {
  switch (issue) {
    case LocationIssue.serviceOff:
      await Geolocator.openLocationSettings();
    case LocationIssue.deniedForever:
      await Geolocator.openAppSettings();
    case LocationIssue.denied:
      await Geolocator.requestPermission();
  }
}
