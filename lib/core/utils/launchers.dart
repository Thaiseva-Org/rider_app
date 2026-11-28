import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../widgets/feedback_views.dart';

/// Phone and maps hand-offs used across pickup, delivery and trip screens.
class Launchers {
  Launchers._();

  static Future<void> call(BuildContext context, String phone) async {
    final digits = phone.replaceAll(RegExp(r'[^\d+]'), '');
    if (digits.isEmpty) {
      showAppSnack(context, 'No phone number available.', error: true);
      return;
    }
    final ok = await launchUrl(Uri(scheme: 'tel', path: digits));
    if (!ok && context.mounted) {
      showAppSnack(context, 'Could not open the phone app.', error: true);
    }
  }

  /// Opens Google Maps directions. [lat]/[lng] win over the [address] text.
  static Future<void> navigate(
    BuildContext context, {
    String? address,
    double? lat,
    double? lng,
  }) async {
    final destination = (lat != null && lng != null)
        ? '$lat,$lng'
        : (address ?? '').trim();
    if (destination.isEmpty) {
      showAppSnack(
        context,
        'No address available for navigation.',
        error: true,
      );
      return;
    }
    final uri = Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': destination,
      'travelmode': 'driving',
    });
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      showAppSnack(context, 'Could not open maps.', error: true);
    }
  }

  static Future<void> email(String to, {String subject = ''}) => launchUrl(
    Uri(
      scheme: 'mailto',
      path: to,
      query: subject.isEmpty ? null : 'subject=${Uri.encodeComponent(subject)}',
    ),
  );
}

/// Reads `{lat,lng}` / `{latitude,longitude}` / `{_latitude,_longitude}`
/// from a location value, or null.
({double lat, double lng})? latLngOf(dynamic value) {
  if (value is! Map) return null;
  double? read(List<String> keys) {
    for (final k in keys) {
      final v = value[k];
      if (v is num) return v.toDouble();
      if (v is String) {
        final p = double.tryParse(v);
        if (p != null) return p;
      }
    }
    return null;
  }

  final lat = read(const ['lat', 'latitude', '_latitude']);
  final lng = read(const ['lng', 'lon', 'longitude', '_longitude']);
  if (lat == null || lng == null) {
    for (final nested in const ['coordinates', 'location', 'geo', 'latLng']) {
      final inner = latLngOf(value[nested]);
      if (inner != null) return inner;
    }
    return null;
  }
  return (lat: lat, lng: lng);
}
