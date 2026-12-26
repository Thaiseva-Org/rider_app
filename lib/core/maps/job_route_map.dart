import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../theme/app_colors.dart';
import '../utils/launchers.dart';
import '../widgets/app_card.dart';
import 'rider_location.dart';
import 'route_service.dart';

/// [LatLng] from any `{lat,lng}` / `{latitude,longitude}` value, or null.
LatLng? latLngFrom(dynamic value) {
  final p = latLngOf(value);
  return p == null ? null : LatLng(p.lat, p.lng);
}

/// Which part of the job the rider is on.
enum RoutePhase {
  /// Heading to the restaurant / passenger pickup.
  toPickup,

  /// Picked up; heading to the customer / drop-off.
  toDrop,
}

/// Leg colours: rider → pickup is navy, pickup → drop-off is orange.
const _toPickupColor = AppColors.navy700;
const _toDropColor = AppColors.orange500;

/// Job map with the rider's live position and the route in two colours:
/// navy from the rider to the pickup, orange from the pickup to the drop-off.
/// After pickup only the orange leg remains, from the rider to the drop-off.
class JobRouteMap extends ConsumerStatefulWidget {
  final LatLng? pickup;
  final LatLng? drop;
  final RoutePhase phase;
  final String pickupTitle;
  final String dropTitle;

  /// Motorbike routing (avoid tolls / highways) for Food deliveries.
  final bool motorbike;

  /// Full-screen variant: fills its parent and has no expand button.
  final bool fullScreen;

  const JobRouteMap({
    super.key,
    required this.pickup,
    required this.drop,
    required this.phase,
    required this.pickupTitle,
    required this.dropTitle,
    this.motorbike = false,
    this.fullScreen = false,
  });

  @override
  ConsumerState<JobRouteMap> createState() => _JobRouteMapState();
}

class _JobRouteMapState extends ConsumerState<JobRouteMap> {
  /// Ask for a new road route when the rider is this far off the drawn one…
  static const _offRouteMeters = 60.0;

  /// …but no more often than this (Routes API is billed per request).
  static const _rerouteEvery = Duration(seconds: 20);

  /// After the rider touches the map, leave the camera alone this long.
  static const _userCameraHold = Duration(seconds: 10);

  static const _bangkok = LatLng(13.7563, 100.5018);

  GoogleMapController? _map;
  LatLng? _rider;
  double? _heading;
  BitmapDescriptor? _riderIcon;

  /// Road routes as fetched. The rider-origin one is trimmed live in
  /// [_live] so the line always starts at the rider and shrinks as they go.
  RouteLeg? _pickupLeg; // rider → pickup (before pickup)
  RouteLeg? _dropLeg; // pickup → drop, or rider → drop after pickup
  DateTime? _routedAt;
  bool _routing = false;
  int _generation = 0;

  bool _fitted = false;
  bool _follow = false;
  DateTime? _userTouchedAt;

  bool get _toPickup => widget.phase == RoutePhase.toPickup;

  @override
  void initState() {
    super.initState();
    unawaited(_loadRiderIcon());
    ref.listenManual(
      riderLocationProvider,
      (_, next) => _onRider(next.value),
      fireImmediately: true,
    );
    unawaited(_reroute());
  }

  @override
  void didUpdateWidget(JobRouteMap old) {
    super.didUpdateWidget(old);
    if (old.phase != widget.phase ||
        old.pickup != widget.pickup ||
        old.drop != widget.drop) {
      _fitted = false;
      _pickupLeg = null;
      _dropLeg = null;
      _restartRouting();
    }
  }

  /// Drops any in-flight route request and starts a fresh one.
  void _restartRouting() {
    _generation++;
    _routing = false;
    unawaited(_reroute());
  }

  @override
  void dispose() {
    _map?.dispose();
    super.dispose();
  }

  Future<void> _loadRiderIcon() async {
    final icon = await riderMarkerIcon();
    if (mounted) setState(() => _riderIcon = icon);
  }

  // ─── Live position ──────────────────────────────────────────

  void _onRider(RiderLocation? location) {
    final position = location?.position;
    if (position == null) return;
    final first = _rider == null;
    setState(() {
      _rider = position;
      if (location!.heading != null) _heading = location.heading;
    });

    if (first) {
      // First fix: route from here and frame rider + stops.
      _fitted = false;
      _fitAll();
      _restartRouting();
      return;
    }
    if (_follow) {
      unawaited(_map?.animateCamera(CameraUpdate.newLatLng(position)));
    } else {
      unawaited(_keepRiderInView(position));
    }
    if (_shouldReroute(position)) unawaited(_reroute());
  }

  /// Re-route only when the rider left the drawn road route.
  bool _shouldReroute(LatLng rider) {
    final leg = _toPickup ? _pickupLeg : _dropLeg;
    if (leg == null) return true;
    if (!leg.onRoads) return false; // straight lines are redrawn live
    final waited =
        _routedAt == null ||
        DateTime.now().difference(_routedAt!) >= _rerouteEvery;
    return waited &&
        progressAlong(leg.points, rider).offRouteMeters > _offRouteMeters;
  }

  /// Re-frames the route when the rider rides out of the visible map,
  /// unless they are panning the map themselves.
  Future<void> _keepRiderInView(LatLng rider) async {
    final map = _map;
    if (map == null) return;
    final touched = _userTouchedAt;
    if (touched != null &&
        DateTime.now().difference(touched) < _userCameraHold) {
      return;
    }
    try {
      final region = await map.getVisibleRegion();
      if (!mounted || region.contains(rider)) return;
      _fitted = false;
      _fitAll();
    } catch (_) {}
  }

  // ─── Routes ─────────────────────────────────────────────────

  Future<void> _reroute() async {
    if (_routing) return;
    final rider = _rider;
    final pickup = widget.pickup;
    final drop = widget.drop;
    final service = RouteService.instance;
    final bike = widget.motorbike;
    final generation = ++_generation;
    _routing = true;
    _routedAt = DateTime.now();
    try {
      final Future<RouteLeg?> pickupLeg;
      final Future<RouteLeg?> dropLeg;
      if (_toPickup) {
        pickupLeg = rider != null && pickup != null
            ? service.route(rider, pickup, motorbike: bike)
            : Future.value(null);
        dropLeg = _dropLeg != null
            ? Future.value(_dropLeg) // pickup → drop never changes
            : pickup != null && drop != null
            ? service.route(pickup, drop, motorbike: bike)
            : Future.value(null);
      } else {
        pickupLeg = Future.value(null);
        final from = rider ?? pickup;
        dropLeg = from != null && drop != null
            ? service.route(from, drop, motorbike: bike)
            : Future.value(null);
      }
      final legs = await Future.wait([pickupLeg, dropLeg]);
      if (!mounted || generation != _generation) return;
      setState(() {
        _pickupLeg = legs[0];
        _dropLeg = legs[1];
      });
      if (!_fitted) _fitAll();
    } finally {
      if (generation == _generation) _routing = false;
    }
  }

  /// The leg as it stands right now: rider-origin legs start at the live
  /// position and only show what is still ahead, with distance and time
  /// scaled to what remains.
  RouteLeg? _live(RouteLeg? leg, {required bool fromRider}) {
    final rider = _rider;
    if (leg == null || !fromRider || rider == null) return leg;
    if (!leg.onRoads) {
      return RouteLeg.straight(rider, leg.points.last);
    }
    final progress = progressAlong(leg.points, rider);
    final total = leg.meters;
    final seconds = leg.seconds;
    return RouteLeg(
      progress.points,
      meters: progress.meters.round(),
      seconds: seconds == null || total == null || total == 0
          ? null
          : (seconds * (progress.meters / total).clamp(0, 1)).round(),
    );
  }

  RouteLeg? get _livePickupLeg => _live(_pickupLeg, fromRider: true);

  RouteLeg? get _liveDropLeg =>
      _live(_dropLeg, fromRider: !_toPickup && _rider != null);

  // ─── Camera ─────────────────────────────────────────────────

  List<LatLng> get _allPoints => [
    ?_rider,
    ?widget.pickup,
    ?widget.drop,
    ...?_livePickupLeg?.points,
    ...?_liveDropLeg?.points,
  ];

  void _fitAll() {
    final map = _map;
    final points = _allPoints;
    if (map == null || points.isEmpty || _fitted) return;
    _fitted = true;
    if (points.length == 1) {
      unawaited(map.animateCamera(CameraUpdate.newLatLngZoom(points[0], 15)));
      return;
    }
    var south = points.first.latitude, north = south;
    var west = points.first.longitude, east = west;
    for (final p in points) {
      south = math.min(south, p.latitude);
      north = math.max(north, p.latitude);
      west = math.min(west, p.longitude);
      east = math.max(east, p.longitude);
    }
    // Avoid a zero-size box when all points coincide.
    if ((north - south).abs() < 0.0005 && (east - west).abs() < 0.0005) {
      unawaited(
        map.animateCamera(CameraUpdate.newLatLngZoom(points.first, 15)),
      );
      return;
    }
    unawaited(
      map.animateCamera(
        CameraUpdate.newLatLngBounds(
          LatLngBounds(
            southwest: LatLng(south, west),
            northeast: LatLng(north, east),
          ),
          56,
        ),
      ),
    );
  }

  void _recenter() {
    setState(() {
      _follow = false;
      _fitted = false;
      _userTouchedAt = null;
    });
    _fitAll();
  }

  void _toggleFollow() {
    final rider = _rider;
    setState(() => _follow = !_follow);
    if (_follow && rider != null) {
      unawaited(_map?.animateCamera(CameraUpdate.newLatLngZoom(rider, 16.5)));
    }
  }

  void _openFullScreen() => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('Route')),
        body: SafeArea(
          top: false,
          child: JobRouteMap(
            pickup: widget.pickup,
            drop: widget.drop,
            phase: widget.phase,
            pickupTitle: widget.pickupTitle,
            dropTitle: widget.dropTitle,
            motorbike: widget.motorbike,
            fullScreen: true,
          ),
        ),
      ),
    ),
  );

  /// Hands the job to Google Maps: through the pickup to the drop-off
  /// before pickup, straight to the drop-off after it.
  void _openInGoogleMaps() {
    ({double lat, double lng})? point(LatLng? p) =>
        p == null ? null : (lat: p.latitude, lng: p.longitude);
    unawaited(
      Launchers.route(
        context,
        pickup: _toPickup ? point(widget.pickup) : null,
        drop: point(widget.drop) ?? (_toPickup ? null : point(widget.pickup)),
      ),
    );
  }

  // ─── Map layers ─────────────────────────────────────────────

  Polyline _line(String id, RouteLeg leg, Color color, int z) => Polyline(
    polylineId: PolylineId(id),
    points: leg.points,
    color: color,
    width: 6,
    zIndex: z,
    startCap: Cap.roundCap,
    endCap: Cap.roundCap,
    jointType: JointType.round,
  );

  Set<Polyline> _polylines(RouteLeg? pickupLeg, RouteLeg? dropLeg) => {
    if (_toPickup && pickupLeg != null)
      _line('to_pickup', pickupLeg, _toPickupColor, 2),
    if (dropLeg != null) _line('to_drop', dropLeg, _toDropColor, 1),
  };

  Set<Marker> get _markers => {
    if (widget.pickup != null)
      Marker(
        markerId: const MarkerId('pickup'),
        position: widget.pickup!,
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueBlue),
        infoWindow: InfoWindow(title: 'Pickup', snippet: widget.pickupTitle),
      ),
    if (widget.drop != null)
      Marker(
        markerId: const MarkerId('drop'),
        position: widget.drop!,
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
        infoWindow: InfoWindow(title: 'Drop-off', snippet: widget.dropTitle),
      ),
    if (_rider != null)
      Marker(
        markerId: const MarkerId('rider'),
        position: _rider!,
        icon:
            _riderIcon ??
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
        anchor: _riderIcon == null
            ? const Offset(0.5, 1)
            : const Offset(0.5, 0.5),
        rotation: _heading ?? 0,
        flat: _riderIcon != null,
        zIndexInt: 10,
        infoWindow: const InfoWindow(title: 'You'),
      ),
  };

  @override
  Widget build(BuildContext context) {
    final location = ref.watch(riderLocationProvider);
    final issue = location.value?.issue;
    final hasPoints = widget.pickup != null || widget.drop != null;
    final pickupLeg = _toPickup ? _livePickupLeg : null;
    final dropLeg = _liveDropLeg;

    final map = !hasPoints
        ? const _NoLocation()
        : Stack(
            children: [
              Listener(
                onPointerDown: (_) => _userTouchedAt = DateTime.now(),
                child: GoogleMap(
                  initialCameraPosition: CameraPosition(
                    target: widget.pickup ?? widget.drop ?? _rider ?? _bangkok,
                    zoom: 14,
                  ),
                  onMapCreated: (c) {
                    _map = c;
                    _fitAll();
                  },
                  markers: _markers,
                  polylines: _polylines(pickupLeg, dropLeg),
                  // The rider marker above is driven by the same live position
                  // as the route lines, so the built-in blue dot stays off.
                  myLocationEnabled: false,
                  myLocationButtonEnabled: false,
                  zoomControlsEnabled: false,
                  mapToolbarEnabled: false,
                  compassEnabled: false,
                  padding: const EdgeInsets.only(bottom: 4),
                  gestureRecognizers: {
                    Factory<OneSequenceGestureRecognizer>(
                      EagerGestureRecognizer.new,
                    ),
                  },
                ),
              ),
              Positioned(
                right: 10,
                top: 10,
                child: Column(
                  children: [
                    if (!widget.fullScreen) ...[
                      MapRoundButton(
                        icon: Icons.open_in_full_rounded,
                        tooltip: 'Full screen',
                        onTap: _openFullScreen,
                      ),
                      const SizedBox(height: 8),
                    ],
                    MapRoundButton(
                      icon: Icons.zoom_out_map_rounded,
                      tooltip: 'Show whole route',
                      onTap: _recenter,
                    ),
                    if (_rider != null) ...[
                      const SizedBox(height: 8),
                      MapRoundButton(
                        icon: _follow
                            ? Icons.navigation_rounded
                            : Icons.my_location_rounded,
                        tooltip: _follow ? 'Stop following' : 'Follow me',
                        active: _follow,
                        onTap: _toggleFollow,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );

    final legend = _Legend(
      phase: widget.phase,
      pickupLeg: pickupLeg,
      dropLeg: dropLeg,
      pickupTitle: widget.pickupTitle,
      dropTitle: widget.dropTitle,
      issue: issue,
      onFix: issue == null
          ? null
          : () async {
              await fixLocationIssue(issue);
              ref.invalidate(riderLocationProvider);
            },
    );

    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        legend,
        if (hasPoints) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _openInGoogleMaps,
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)),
            icon: const Icon(Icons.map_rounded, size: 20),
            label: Text(
              _toPickup && widget.pickup != null && widget.drop != null
                  ? 'Open pickup & drop-off in Google Maps'
                  : 'Open in Google Maps',
            ),
          ),
        ],
      ],
    );

    if (widget.fullScreen) {
      return Column(
        children: [
          Expanded(child: map),
          Padding(padding: const EdgeInsets.all(14), child: details),
        ],
      );
    }
    return AppCard(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: hasPoints ? 240 : 120, child: map),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: details,
            ),
          ],
        ),
      ),
    );
  }
}

class MapRoundButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;
  const MapRoundButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) => Material(
    color: active ? AppColors.navy700 : Colors.white,
    shape: const CircleBorder(),
    elevation: 2,
    child: IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      visualDensity: VisualDensity.compact,
      icon: Icon(
        icon,
        size: 20,
        color: active ? Colors.white : AppColors.navy900,
      ),
    ),
  );
}

class _Legend extends StatelessWidget {
  final RoutePhase phase;
  final RouteLeg? pickupLeg;
  final RouteLeg? dropLeg;
  final String pickupTitle;
  final String dropTitle;
  final LocationIssue? issue;
  final VoidCallback? onFix;

  const _Legend({
    required this.phase,
    required this.pickupLeg,
    required this.dropLeg,
    required this.pickupTitle,
    required this.dropTitle,
    required this.issue,
    required this.onFix,
  });

  static String _summary(RouteLeg? leg) {
    if (leg == null) return '';
    final parts = <String>[];
    final m = leg.meters;
    if (m != null) {
      parts.add(m >= 1000 ? '${(m / 1000).toStringAsFixed(1)} km' : '$m m');
    }
    final s = leg.seconds;
    if (s != null && leg.onRoads) {
      parts.add('${math.max(1, (s / 60).round())} min');
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget row(Color color, String label, RouteLeg? leg) {
      final summary = _summary(leg);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Container(
              width: 22,
              height: 5,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (summary.isNotEmpty)
              Text(
                summary,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
          ],
        ),
      );
    }

    final straight =
        (pickupLeg != null && !pickupLeg!.onRoads) ||
        (dropLeg != null && !dropLeg!.onRoads);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (phase == RoutePhase.toPickup) ...[
          row(_toPickupColor, 'You → $pickupTitle', pickupLeg),
          row(_toDropColor, '$pickupTitle → $dropTitle', dropLeg),
        ] else
          row(_toDropColor, 'You → $dropTitle', dropLeg),
        if (straight)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Straight-line distance — road route unavailable.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        if (issue != null) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(
                Icons.location_off_rounded,
                size: 18,
                color: AppColors.warning700,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  switch (issue!) {
                    LocationIssue.serviceOff =>
                      'Location is off. Turn it on to see your live position.',
                    LocationIssue.denied || LocationIssue.deniedForever =>
                      'Allow location to see your live position.',
                  },
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.warning700,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                onPressed: onFix,
                child: Text(
                  issue == LocationIssue.serviceOff ? 'Turn on' : 'Allow',
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _NoLocation extends StatelessWidget {
  const _NoLocation();

  @override
  Widget build(BuildContext context) => Container(
    color: AppColors.page,
    alignment: Alignment.center,
    padding: const EdgeInsets.all(20),
    child: Text(
      'Map location is not available for this job.',
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodyMedium,
    ),
  );
}

/// Navy disc with a white direction arrow, rotated to the rider's heading.
Future<BitmapDescriptor> riderMarkerIcon() async {
  const logical = 44.0;
  const scale = 3.0;
  const size = logical * scale;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const c = Offset(size / 2, size / 2);
  canvas.drawCircle(
    c,
    size * 0.46,
    Paint()..color = AppColors.navy700.withValues(alpha: 0.18),
  );
  canvas.drawCircle(c, size * 0.32, Paint()..color = Colors.white);
  canvas.drawCircle(c, size * 0.26, Paint()..color = AppColors.navy700);
  final arrow = Path()
    ..moveTo(c.dx, c.dy - size * 0.17)
    ..lineTo(c.dx + size * 0.12, c.dy + size * 0.13)
    ..lineTo(c.dx, c.dy + size * 0.06)
    ..lineTo(c.dx - size * 0.12, c.dy + size * 0.13)
    ..close();
  canvas.drawPath(arrow, Paint()..color = Colors.white);
  final image = await recorder.endRecording().toImage(
    size.toInt(),
    size.toInt(),
  );
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return BitmapDescriptor.bytes(
    bytes!.buffer.asUint8List(),
    width: logical,
    height: logical,
  );
}
