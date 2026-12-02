import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../app/home_shell.dart';
import '../../../core/maps/job_route_map.dart';
import '../../../core/maps/rider_location.dart';
import '../../../core/maps/route_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/feedback_views.dart';
import '../../../core/widgets/status_pill.dart';
import '../../food_delivery/screen/food_job_screen.dart';
import '../../food_delivery/widget/pickup_countdown.dart';
import '../../transport/screen/trip_detail_screen.dart';
import '../service/map_orders_provider.dart';

/// Map tab: every accepted order at once — numbered pickups (P1, P2 …) and
/// drop-offs (D1, D2 …), one colour per order, plus the rider's position.
class OrdersMapScreen extends ConsumerWidget {
  const OrdersMapScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The shell keeps every tab alive; only build the map (and run GPS)
    // while this tab is on screen.
    final visible = ref.watch(shellTabProvider) == ShellTab.map;
    if (!visible) return const SizedBox.shrink();
    final orders = ref.watch(mapOrdersProvider);
    if (orders.isEmpty) {
      return SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
              child: Text(
                'Map',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
            const Expanded(
              child: EmptyState(
                icon: Icons.map_rounded,
                title: 'No active orders',
                message:
                    'Orders you acknowledge appear here together, with every pickup and drop-off on one map.',
              ),
            ),
          ],
        ),
      );
    }
    return const _OrdersMap();
  }
}

class _OrdersMap extends ConsumerStatefulWidget {
  const _OrdersMap();

  @override
  ConsumerState<_OrdersMap> createState() => _OrdersMapState();
}

class _OrdersMapState extends ConsumerState<_OrdersMap> {
  static const _bangkok = LatLng(13.7563, 100.5018);
  static const _cardHeight = 186.0;
  static const _cardGap = 10.0;

  GoogleMapController? _map;
  final _list = ScrollController();

  LatLng? _rider;
  double? _heading;
  BitmapDescriptor? _riderIcon;

  /// Stop chips ("P1", "D2" …) by tag + colour + faded.
  final _icons = <String, BitmapDescriptor>{};
  final _iconsLoading = <String>{};

  /// Pickup → drop-off road routes by order + coordinates.
  final _legs = <String, RouteLeg>{};
  final _legsLoading = <String>{};

  String? _selected;
  String _framedIds = '';

  @override
  void initState() {
    super.initState();
    unawaited(
      riderMarkerIcon().then((i) {
        if (mounted) setState(() => _riderIcon = i);
      }),
    );
    ref.listenManual(
      riderLocationProvider,
      (_, next) => _onRider(next.value),
      fireImmediately: true,
    );
    ref.listenManual(
      mapOrdersProvider,
      (_, next) => _sync(next),
      fireImmediately: true,
    );
  }

  @override
  void dispose() {
    _map?.dispose();
    _list.dispose();
    super.dispose();
  }

  List<MapOrder> get _orders => ref.read(mapOrdersProvider);

  void _onRider(RiderLocation? location) {
    final position = location?.position;
    if (position == null || !mounted) return;
    final first = _rider == null;
    setState(() {
      _rider = position;
      if (location!.heading != null) _heading = location.heading;
    });
    if (first && _selected == null) _frame(_orders);
  }

  /// Loads marker chips and routes for new orders; re-frames the map when
  /// orders are added or finished.
  void _sync(List<MapOrder> orders) {
    for (final o in orders) {
      unawaited(_ensureIcon(o.pickupTag, o.color, faded: o.pickedUp));
      unawaited(_ensureIcon(o.dropTag, o.color, faded: false, outline: true));
      unawaited(_ensureRoute(o));
    }
    if (_selected != null && orders.every((o) => o.id != _selected)) {
      _selected = null;
    }
    final ids = orders.map((o) => o.id).join(',');
    if (ids != _framedIds) {
      _framedIds = ids;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _frame(orders);
      });
    }
  }

  static String _iconKey(String tag, Color c, bool faded, bool outline) =>
      '$tag|${c.toARGB32()}|$faded|$outline';

  Future<void> _ensureIcon(
    String tag,
    Color color, {
    required bool faded,
    bool outline = false,
  }) async {
    final key = _iconKey(tag, color, faded, outline);
    if (_icons.containsKey(key) || !_iconsLoading.add(key)) return;
    final icon = await _stopChip(
      tag,
      faded ? Color.lerp(color, Colors.white, 0.55)! : color,
      outline: outline,
    );
    _iconsLoading.remove(key);
    if (mounted) setState(() => _icons[key] = icon);
  }

  static String _legKey(MapOrder o) => '${o.id}|${o.pickup}|${o.drop}';

  Future<void> _ensureRoute(MapOrder o) async {
    final pickup = o.pickup, drop = o.drop;
    if (pickup == null || drop == null) return;
    final key = _legKey(o);
    if (_legs.containsKey(key) || !_legsLoading.add(key)) return;
    final leg = await RouteService.instance.route(
      pickup,
      drop,
      motorbike: o.food != null,
    );
    _legsLoading.remove(key);
    if (mounted) setState(() => _legs[key] = leg);
  }

  // ─── Camera ─────────────────────────────────────────────────

  void _frame(List<MapOrder> orders, {bool withRider = true}) {
    final points = [
      if (withRider) ?_rider,
      for (final o in orders) ...[?o.pickup, ?o.drop],
    ];
    _fit(points);
  }

  void _fit(List<LatLng> points) {
    final map = _map;
    if (map == null || points.isEmpty) return;
    var south = points.first.latitude, north = south;
    var west = points.first.longitude, east = west;
    for (final p in points) {
      south = math.min(south, p.latitude);
      north = math.max(north, p.latitude);
      west = math.min(west, p.longitude);
      east = math.max(east, p.longitude);
    }
    if ((north - south).abs() < 0.0005 && (east - west).abs() < 0.0005) {
      unawaited(map.animateCamera(CameraUpdate.newLatLngZoom(points.first, 15)));
      return;
    }
    unawaited(
      map.animateCamera(
        CameraUpdate.newLatLngBounds(
          LatLngBounds(
            southwest: LatLng(south, west),
            northeast: LatLng(north, east),
          ),
          60,
        ),
      ),
    );
  }

  void _select(MapOrder o, {bool scroll = false}) {
    setState(() => _selected = o.id);
    _frame([o]);
    if (scroll && _list.hasClients) {
      final index = _orders.indexWhere((e) => e.id == o.id);
      if (index >= 0) {
        unawaited(
          _list.animateTo(
            (index * (_cardWidth + _cardGap)).clamp(
              0,
              _list.position.maxScrollExtent,
            ),
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          ),
        );
      }
    }
  }

  void _showAll() {
    setState(() => _selected = null);
    _frame(_orders);
  }

  void _centerOnMe() {
    final rider = _rider;
    if (rider == null) return;
    unawaited(_map?.animateCamera(CameraUpdate.newLatLngZoom(rider, 16)));
  }

  void _open(MapOrder o) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => o.food != null
          ? FoodJobScreen(orderId: o.food!.id)
          : TripDetailScreen(bookingId: o.trip!.id),
    ),
  );

  double get _cardWidth =>
      math.min(MediaQuery.sizeOf(context).width - 56, 330);

  // ─── Map layers ─────────────────────────────────────────────

  Set<Marker> _markers(List<MapOrder> orders) {
    final markers = <Marker>{};
    for (final o in orders) {
      final selected = o.id == _selected;
      final z = selected ? 5 : 1;
      if (o.pickup != null) {
        markers.add(
          Marker(
            markerId: MarkerId('p_${o.id}'),
            position: o.pickup!,
            icon:
                _icons[_iconKey(o.pickupTag, o.color, o.pickedUp, false)] ??
                BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueBlue),
            zIndexInt: z,
            onTap: () => _select(o, scroll: true),
            infoWindow: InfoWindow(
              title: '${o.pickupTag} · ${o.pickupTitle}',
              snippet: o.pickedUp ? 'Picked up' : o.pickupAddress,
            ),
          ),
        );
      }
      if (o.drop != null) {
        markers.add(
          Marker(
            markerId: MarkerId('d_${o.id}'),
            position: o.drop!,
            icon:
                _icons[_iconKey(o.dropTag, o.color, false, true)] ??
                BitmapDescriptor.defaultMarkerWithHue(
                  BitmapDescriptor.hueOrange,
                ),
            zIndexInt: z + 1,
            onTap: () => _select(o, scroll: true),
            infoWindow: InfoWindow(
              title: '${o.dropTag} · ${o.dropTitle}',
              snippet: o.dropAddress,
            ),
          ),
        );
      }
    }
    final rider = _rider;
    if (rider != null) {
      markers.add(
        Marker(
          markerId: const MarkerId('rider'),
          position: rider,
          icon:
              _riderIcon ??
              BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
          anchor: _riderIcon == null
              ? const Offset(0.5, 1)
              : const Offset(0.5, 0.5),
          rotation: _heading ?? 0,
          flat: _riderIcon != null,
          zIndexInt: 20,
          infoWindow: const InfoWindow(title: 'You'),
        ),
      );
    }
    return markers;
  }

  Set<Polyline> _polylines(List<MapOrder> orders) => {
    for (final o in orders)
      if (_legs[_legKey(o)] case final leg?)
        Polyline(
          polylineId: PolylineId(o.id),
          points: leg.points,
          color: o.pickedUp ? o.color.withValues(alpha: 0.45) : o.color,
          width: o.id == _selected ? 7 : 5,
          zIndex: o.id == _selected ? 5 : 1,
          patterns: leg.onRoads
              ? const []
              : [PatternItem.dash(18), PatternItem.gap(10)],
          startCap: Cap.roundCap,
          endCap: Cap.roundCap,
          jointType: JointType.round,
          consumeTapEvents: true,
          onTap: () => _select(o, scroll: true),
        ),
  };

  @override
  Widget build(BuildContext context) {
    final orders = ref.watch(mapOrdersProvider);
    final issue = ref.watch(riderLocationProvider).value?.issue;
    final first = orders.firstWhere(
      (o) => o.hasLocation,
      orElse: () => orders.first,
    );
    final missing = orders.where((o) => !o.hasLocation).length;
    final cardWidth = _cardWidth;

    return SafeArea(
      bottom: false,
      child: Stack(
        children: [
          Positioned.fill(
            child: GoogleMap(
              initialCameraPosition: CameraPosition(
                target: first.pickup ?? first.drop ?? _rider ?? _bangkok,
                zoom: 13,
              ),
              onMapCreated: (c) {
                _map = c;
                _frame(orders);
              },
              onTap: (_) => setState(() => _selected = null),
              markers: _markers(orders),
              polylines: _polylines(orders),
              myLocationEnabled: false,
              myLocationButtonEnabled: false,
              zoomControlsEnabled: false,
              mapToolbarEnabled: false,
              compassEnabled: false,
              padding: const EdgeInsets.only(
                top: 70,
                bottom: _cardHeight + 28,
              ),
            ),
          ),
          Positioned(
            top: 12,
            left: 12,
            right: 60,
            child: _Header(count: orders.length, missing: missing),
          ),
          Positioned(
            top: 12,
            right: 12,
            child: Column(
              children: [
                MapRoundButton(
                  icon: Icons.zoom_out_map_rounded,
                  tooltip: 'Show all orders',
                  onTap: _showAll,
                ),
                if (_rider != null) ...[
                  const SizedBox(height: 8),
                  MapRoundButton(
                    icon: Icons.my_location_rounded,
                    tooltip: 'My location',
                    onTap: _centerOnMe,
                  ),
                ],
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 12,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (issue != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    child: _LocationIssue(
                      issue: issue,
                      onFix: () async {
                        await fixLocationIssue(issue);
                        ref.invalidate(riderLocationProvider);
                      },
                    ),
                  ),
                SizedBox(
                  height: _cardHeight,
                  child: ListView.separated(
                    controller: _list,
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: orders.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(width: _cardGap),
                    itemBuilder: (_, i) => SizedBox(
                      width: cardWidth,
                      child: _OrderCard(
                        order: orders[i],
                        selected: orders[i].id == _selected,
                        onTap: () => _select(orders[i]),
                        onOpen: () => _open(orders[i]),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final int count;
  final int missing;
  const _Header({required this.count, required this.missing});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget key(String tag, bool outline) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: outline ? Colors.white : AppColors.navy700,
        border: Border.all(color: AppColors.navy700, width: 1.5),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        tag,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w900,
          color: outline ? AppColors.navy700 : Colors.white,
        ),
      ),
    );
    return Align(
      alignment: Alignment.centerLeft,
      child: Material(
        color: Colors.white,
        elevation: 2,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                count == 1 ? '1 active order' : '$count active orders',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  key('P', false),
                  const SizedBox(width: 4),
                  Text('Pickup', style: theme.textTheme.bodySmall),
                  const SizedBox(width: 10),
                  key('D', true),
                  const SizedBox(width: 4),
                  Text('Drop-off', style: theme.textTheme.bodySmall),
                ],
              ),
              if (missing > 0) ...[
                const SizedBox(height: 4),
                Text(
                  missing == 1
                      ? '1 order has no map location'
                      : '$missing orders have no map location',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.warning700,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  final MapOrder order;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onOpen;

  const _OrderCard({
    required this.order,
    required this.selected,
    required this.onTap,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badge = order.badge;
    final food = order.food;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 6),
      border: BorderSide(
        color: selected ? order.color : AppColors.borderSoft,
        width: selected ? 2 : 1,
      ),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 13,
                backgroundColor: order.color,
                child: Text(
                  '${order.number}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                food != null
                    ? Icons.delivery_dining_rounded
                    : order.trip!.service.icon,
                size: 18,
                color: AppColors.inkMuted,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  '#${order.shortId}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: StatusPill(badge.label, tone: badge.tone, dense: true),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _StopLine(
            tag: order.pickupTag,
            color: order.color,
            title: order.pickupTitle,
            address: order.pickupAddress,
            done: order.pickedUp,
          ),
          const SizedBox(height: 6),
          _StopLine(
            tag: order.dropTag,
            color: order.color,
            title: order.dropTitle,
            address: order.dropAddress,
            outline: true,
          ),
          const Spacer(),
          Row(
            children: [
              if (food != null) PickupCountdownPill(job: food),
              const Spacer(),
              TextButton.icon(
                onPressed: onOpen,
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.chevron_right_rounded, size: 20),
                label: const Text('Open'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StopLine extends StatelessWidget {
  final String tag;
  final Color color;
  final String title;
  final String address;
  final bool outline;
  final bool done;

  const _StopLine({
    required this.tag,
    required this.color,
    required this.title,
    required this.address,
    this.outline = false,
    this.done = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = done ? AppColors.inkSubtle : color;
    return Row(
      children: [
        Container(
          width: 30,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(vertical: 2),
          decoration: BoxDecoration(
            color: outline ? Colors.white : c,
            border: Border.all(color: c, width: 1.5),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Text(
            tag,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w900,
              color: outline ? c : Colors.white,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: title,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (address.isNotEmpty) TextSpan(text: ' · $address'),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: done ? AppColors.inkSubtle : AppColors.ink,
              decoration: done ? TextDecoration.lineThrough : null,
            ),
          ),
        ),
        if (done)
          const Padding(
            padding: EdgeInsets.only(left: 4, right: 6),
            child: Icon(
              Icons.check_circle_rounded,
              size: 16,
              color: AppColors.success600,
            ),
          ),
      ],
    );
  }
}

class _LocationIssue extends StatelessWidget {
  final LocationIssue issue;
  final VoidCallback onFix;
  const _LocationIssue({required this.issue, required this.onFix});

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.warning50,
    elevation: 2,
    borderRadius: BorderRadius.circular(14),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      child: Row(
        children: [
          const Icon(
            Icons.location_off_rounded,
            size: 18,
            color: AppColors.warning700,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              issue == LocationIssue.serviceOff
                  ? 'Location is off — turn it on to see yourself on the map.'
                  : 'Allow location to see yourself on the map.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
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
    ),
  );
}

/// Rounded "P1" / "D1" chip with a pointer at the bottom, anchored at the
/// stop. Pickups are filled with the order colour, drop-offs are outlined.
Future<BitmapDescriptor> _stopChip(
  String text,
  Color color, {
  bool outline = false,
}) async {
  const scale = 3.0;
  const height = 26.0 * scale;
  const tail = 7.0 * scale;
  const stroke = 2.5 * scale;
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontSize: 13 * scale,
        fontWeight: FontWeight.w900,
        color: outline ? color : Colors.white,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final width = painter.width + 18 * scale;

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final body = RRect.fromLTRBR(
    stroke / 2,
    stroke / 2,
    width - stroke / 2,
    height - stroke / 2,
    const Radius.circular(height / 2),
  );
  final pointer = Path()
    ..moveTo(width / 2 - 6 * scale, height - stroke)
    ..lineTo(width / 2, height + tail - stroke / 2)
    ..lineTo(width / 2 + 6 * scale, height - stroke)
    ..close();
  canvas.drawPath(pointer, Paint()..color = color);
  canvas.drawRRect(body, Paint()..color = outline ? Colors.white : color);
  canvas.drawRRect(
    body,
    Paint()
      ..color = outline ? color : Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke,
  );
  painter.paint(
    canvas,
    Offset((width - painter.width) / 2, (height - painter.height) / 2),
  );
  final image = await recorder.endRecording().toImage(
    width.ceil(),
    (height + tail).ceil(),
  );
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return BitmapDescriptor.bytes(
    bytes!.buffer.asUint8List(),
    width: width / scale,
    height: (height + tail) / scale,
  );
}
