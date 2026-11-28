import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';

enum TripService {
  taxi('taxi', 'Taxi', Icons.local_taxi_rounded),
  van('van', 'Van', Icons.airport_shuttle_rounded);

  final String wire;
  final String label;
  final IconData icon;
  const TripService(this.wire, this.label, this.icon);

  static TripService parse(String v) => v == 'van' ? van : taxi;
}

/// Driver progress (`tripStages` in transportRiderPolicy.ts).
enum TripStage {
  assigned('assigned', 'Assigned'),
  acknowledged('acknowledged', 'Acknowledged'),
  onTheWay('on_the_way', 'On the way'),
  arrived('arrived', 'Arrived at pickup'),
  tripStarted('trip_started', 'Trip started'),
  completed('completed', 'Completed');

  final String wire;
  final String label;
  const TripStage(this.wire, this.label);

  static TripStage parse(String v) =>
      values.firstWhere((s) => s.wire == v, orElse: () => assigned);

  TripStage? get next => index + 1 < values.length ? values[index + 1] : null;
}

/// The single next permitted action for a stage (guide §6 / §17 step 4).
class TripAction {
  final String action; // acknowledge | updateStage | completeTrip
  final String? stage; // for updateStage
  final String label;
  final IconData icon;
  const TripAction(this.action, this.stage, this.label, this.icon);

  static TripAction? forStage(TripStage s) => switch (s) {
    TripStage.assigned => const TripAction(
      'acknowledge',
      null,
      'Acknowledge assignment',
      Icons.thumb_up_alt_rounded,
    ),
    TripStage.acknowledged => const TripAction(
      'updateStage',
      'on_the_way',
      'On the way to pickup',
      Icons.navigation_rounded,
    ),
    TripStage.onTheWay => const TripAction(
      'updateStage',
      'arrived',
      'Arrived at pickup',
      Icons.place_rounded,
    ),
    TripStage.arrived => const TripAction(
      'updateStage',
      'trip_started',
      'Start trip',
      Icons.play_arrow_rounded,
    ),
    TripStage.tripStarted => const TripAction(
      'completeTrip',
      null,
      'Finish trip',
      Icons.flag_rounded,
    ),
    TripStage.completed => null,
  };
}

class CashCollection {
  final num amount;
  final dynamic collectedAt;
  final bool settled;
  final dynamic settledAt;
  const CashCollection(
    this.amount,
    this.collectedAt,
    this.settled,
    this.settledAt,
  );

  static CashCollection? fromMap(Map<String, dynamic>? m) => m == null
      ? null
      : CashCollection(
          m.number('amount'),
          m['collectedAt'],
          m.flag('settled'),
          m['settledAt'],
        );
}

/// A Taxi/Van booking assigned to the driver (`tripCard()` in
/// Thaiseva-Admin/functions/src/transportRiderPolicy.ts).
class Trip {
  final String id;
  final TripService service;
  final String
  status; // booking status: Accepted, Confirmed, Completed, Cancelled…
  final TripStage stage;
  final int assignmentVersion;
  final String pickup;
  final dynamic pickupRaw;
  final String destination;
  final dynamic destinationRaw;
  final dynamic travelAt;
  final String timeString;
  final String customerName;
  final String customerPhone;
  final num? passengerCount;
  final String flightNumber;
  final Map<String, dynamic>? vehicle;
  final String notes;
  final Map<String, dynamic>? issue;
  final String paymentStatus;
  final num remainingBalance;
  final bool cashCollectionAllowed;
  final CashCollection? cashCollection;
  final List<Map<String, dynamic>> timeline;

  const Trip({
    required this.id,
    required this.service,
    required this.status,
    required this.stage,
    required this.assignmentVersion,
    required this.pickup,
    required this.pickupRaw,
    required this.destination,
    required this.destinationRaw,
    required this.travelAt,
    required this.timeString,
    required this.customerName,
    required this.customerPhone,
    required this.passengerCount,
    required this.flightNumber,
    required this.vehicle,
    required this.notes,
    required this.issue,
    required this.paymentStatus,
    required this.remainingBalance,
    required this.cashCollectionAllowed,
    required this.cashCollection,
    required this.timeline,
  });

  factory Trip.fromMap(Map<String, dynamic> m) => Trip(
    id: m.str('id'),
    service: TripService.parse(m.str('service')),
    status: m.str('status', 'Pending'),
    stage: TripStage.parse(m.str('stage', 'assigned')),
    assignmentVersion: m.integer('assignmentVersion'),
    pickup: m.str('pickup'),
    pickupRaw: m['pickup'],
    destination: m.str('destination'),
    destinationRaw: m['destination'],
    travelAt: m['travelAt'],
    timeString: m.str('timeString'),
    customerName: m.str('customerName', 'Passenger'),
    customerPhone: m.str('customerPhone'),
    passengerCount: m['passengerCount'] is num
        ? m['passengerCount'] as num
        : num.tryParse('${m['passengerCount'] ?? ''}'),
    flightNumber: m.str('flightNumber'),
    vehicle: m.subOrNull('vehicle'),
    notes: m.str('notes'),
    issue: m.subOrNull('issue'),
    paymentStatus: m.str('paymentStatus', 'Unverified'),
    remainingBalance: m.number('remainingBalance'),
    cashCollectionAllowed: m.flag('cashCollectionAllowed'),
    cashCollection: CashCollection.fromMap(m.subOrNull('cashCollection')),
    timeline: m.maps('timeline'),
  );

  // ─── Derived ────────────────────────────────────────────────

  String get _s => status.toLowerCase();
  bool get isActive => _s == 'accepted' || _s == 'confirmed';
  bool get isCancelled => _s.contains('cancel');
  bool get isCompleted => stage == TripStage.completed || _s == 'completed';
  bool get needsAcknowledge => isActive && stage == TripStage.assigned;

  TripAction? get nextAction => isActive ? TripAction.forStage(stage) : null;

  /// Guide §17 step 5: only when allowed, a positive balance, not yet recorded.
  bool get canCollectCash =>
      isActive &&
      cashCollectionAllowed &&
      remainingBalance > 0 &&
      cashCollection == null;

  DateTime? get scheduledAt => Formatters.toDate(travelAt);

  String get scheduleLabel {
    final d = scheduledAt;
    if (d != null) return Formatters.friendly(d);
    if (travelAt is String && (travelAt as String).isNotEmpty) {
      return [
        travelAt as String,
        timeString,
      ].where((s) => s.isNotEmpty).join(' · ');
    }
    return timeString.isEmpty ? 'Schedule not set' : timeString;
  }

  String get vehicleLabel {
    final v = vehicle;
    if (v == null) return '';
    final name = v.str('name', v.str('vehicle', v.str('model')));
    final reg = v.str(
      'registrationNumber',
      v.str('vehicleNumber', v.str('plate')),
    );
    return [name, reg].where((s) => s.isNotEmpty).join(' · ');
  }

  String get shortId => Formatters.orderId(id);

  ({String label, Tone tone}) get badge {
    if (isCancelled) return (label: 'Cancelled', tone: Tone.red);
    if (isCompleted) return (label: 'Completed', tone: Tone.green);
    if (!isActive) {
      return (label: Formatters.titleCase(status), tone: Tone.grey);
    }
    return switch (stage) {
      TripStage.assigned => (label: 'New', tone: Tone.orange),
      TripStage.acknowledged => (label: 'Acknowledged', tone: Tone.navy),
      TripStage.onTheWay => (label: 'On the way', tone: Tone.violet),
      TripStage.arrived => (label: 'At pickup', tone: Tone.amber),
      TripStage.tripStarted => (label: 'In trip', tone: Tone.navy),
      TripStage.completed => (label: 'Completed', tone: Tone.green),
    };
  }
}

class TransportProfile {
  final String driverId;
  final String name;
  final String phone;
  final Set<TripService> services;
  final String availability;
  final bool enabled;

  const TransportProfile({
    required this.driverId,
    required this.name,
    required this.phone,
    required this.services,
    required this.availability,
    required this.enabled,
  });

  factory TransportProfile.fromMap(Map<String, dynamic> m) => TransportProfile(
    driverId: m.str('driverId'),
    name: m.str('name'),
    phone: m.str('phone'),
    services: {for (final s in m.list('services')) TripService.parse('$s')},
    availability: m.str('availability', 'offline'),
    enabled: m.flag('enabled'),
  );

  bool get usable => enabled && services.isNotEmpty;
}
