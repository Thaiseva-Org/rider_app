import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';

/// Rider-side progress for a Food order (`riderPolicy.js` FLOW).
/// assigned → accepted → picked_up → out_for_delivery → (complete)
enum FoodStage {
  assigned('assigned', 'New assignment'),
  accepted('accepted', 'Acknowledged'),
  pickedUp('picked_up', 'Food received'),
  outForDelivery('out_for_delivery', 'Out for delivery'),
  delivered('delivered', 'Delivered'),
  cancelled('cancelled', 'Cancelled');

  final String wire;
  final String label;
  const FoodStage(this.wire, this.label);

  static FoodStage parse(String value) => switch (value) {
    'accepted' => accepted,
    'picked_up' => pickedUp,
    'out_for_delivery' => outForDelivery,
    _ => assigned,
  };

  /// The 4 visible steps of the progress tracker.
  static const steps = [
    assigned,
    accepted,
    pickedUp,
    outForDelivery,
    delivered,
  ];
}

class CodCollection {
  final num amount;
  final dynamic collectedAt;
  final bool settled;
  final dynamic settledAt;

  const CodCollection({
    required this.amount,
    this.collectedAt,
    this.settled = false,
    this.settledAt,
  });

  static CodCollection? fromMap(Map<String, dynamic>? m) => m == null
      ? null
      : CodCollection(
          amount: m.number('amount'),
          collectedAt: m['collectedAt'],
          settled: m.flag('settled'),
          settledAt: m['settledAt'],
        );
}

class FoodItem {
  final String name;
  final int quantity;
  final String? note;
  const FoodItem(this.name, this.quantity, [this.note]);
}

class TimelineEntry {
  final String stage;
  final dynamic at;
  const TimelineEntry(this.stage, this.at);
}

/// One assigned Food order, as returned by `foodRiderPortal` `jobs`
/// (`riderJob()` in thaiseva-food-portal/functions/src/lib/riderPolicy.js).
class FoodJob {
  final String id;
  final String status; // canonical order status, e.g. "Ready for pickup"
  final String stageWire;
  final String restaurant;
  final String pickupAddress;
  final String restaurantPhone;
  final String deliveryAddress;
  final dynamic destination; // optional {lat,lng}
  final dynamic pickupLocation; // restaurant {lat,lng}, optional
  final String customer;
  final String customerPhone;
  final String deliveryInstructions;
  final num amount;
  final bool cod;

  /// `cod`, `thaiqr`, `card` (or another raw method); empty from older
  /// backends that did not send it.
  final String paymentMethod;

  /// Payment confirmed (`isPaymentDone`). Thai QR stays false until master
  /// admin verifies it. Null from older backends that did not send it.
  final bool? paid;

  /// Server's `cashDue` (COD, or Thai QR not yet verified). Null from older
  /// backends; [cashDue] then works it out locally.
  final bool? cashDueFlag;
  final CodCollection? codCollection;
  final String? proofPath;
  final List<TimelineEntry> timeline;
  final List<FoodItem> items;
  final dynamic assignedAt;

  /// Preparation time the restaurant entered when confirming (minutes).
  final int? prepMinutes;

  /// When the restaurant expects the food to be ready: the pickup deadline.
  /// Moves when the kitchen adds time. Null on older orders.
  final DateTime? estimatedReadyAt;

  /// When the restaurant actually marked the order ready.
  final DateTime? readyAt;

  const FoodJob({
    required this.id,
    required this.status,
    required this.stageWire,
    required this.restaurant,
    required this.pickupAddress,
    required this.restaurantPhone,
    required this.deliveryAddress,
    required this.destination,
    this.pickupLocation,
    required this.customer,
    required this.customerPhone,
    required this.deliveryInstructions,
    required this.amount,
    required this.cod,
    this.paymentMethod = '',
    this.paid,
    this.cashDueFlag,
    required this.codCollection,
    required this.proofPath,
    required this.timeline,
    required this.items,
    required this.assignedAt,
    this.prepMinutes,
    this.estimatedReadyAt,
    this.readyAt,
  });

  factory FoodJob.fromMap(Map<String, dynamic> m) {
    final timeline = [
      for (final t in m.maps('timeline'))
        TimelineEntry(t.str('stage'), t['at']),
    ];
    // `items`, `restaurantPhone` and `assignedAt` are not in today's riderJob
    // payload; they are read when the backend starts returning them.
    final items = <FoodItem>[
      for (final i in m.maps('items'))
        FoodItem(
          i.str('name', i.str('title', 'Item')),
          i.integer('quantity', i.integer('qty', 1)),
          i.str('note').isEmpty ? null : i.str('note'),
        ),
    ];
    return FoodJob(
      id: m.str('id'),
      status: m.str('status'),
      stageWire: m.str('stage', 'assigned'),
      restaurant: m.str('restaurant', 'Restaurant'),
      pickupAddress: m.str('pickup'),
      restaurantPhone: m.str('restaurantPhone'),
      deliveryAddress: m.str('location'),
      destination: m['destination'],
      pickupLocation: m['pickupLocation'],
      customer: m.str('customer', 'Customer'),
      customerPhone: m.str('phone'),
      deliveryInstructions: m.str('deliveryInstructions'),
      amount: m.number('amount'),
      cod: m.flag('cod'),
      paymentMethod: m.str('paymentMethod'),
      paid: m['paid'] is bool ? m['paid'] as bool : null,
      cashDueFlag: m['cashDue'] is bool ? m['cashDue'] as bool : null,
      codCollection: CodCollection.fromMap(m.subOrNull('codCollection')),
      proofPath: m['proofPath'] as String?,
      timeline: timeline,
      items: items,
      assignedAt: m['assignedAt'],
      prepMinutes: m['prepMinutes'] is num
          ? (m['prepMinutes'] as num).toInt()
          : null,
      estimatedReadyAt: Formatters.toDate(m['estimatedReadyAt']),
      readyAt: Formatters.toDate(m['readyAt']),
    );
  }

  // ─── Derived state ──────────────────────────────────────────

  bool get isDelivered => status.toLowerCase() == 'delivered';
  bool get isCancelled => status.toLowerCase() == 'cancelled';
  bool get isClosed => isDelivered || isCancelled;
  bool get isOpen => !isClosed;

  FoodStage get stage {
    if (isDelivered) return FoodStage.delivered;
    if (isCancelled) return FoodStage.cancelled;
    return FoodStage.parse(stageWire);
  }

  /// Waiting for the rider to acknowledge or decline.
  bool get isNewAssignment => isOpen && stage == FoodStage.assigned;

  /// Acknowledged and not yet finished — makes the rider "Busy".
  bool get isInProgress => isOpen && stage != FoodStage.assigned;

  /// Restaurant marked the order ready (server requires this for pickup).
  bool get foodReady {
    final s = status.toLowerCase();
    return s == 'ready for pickup' || s == 'out for delivery';
  }

  bool get codCollected => codCollection != null;

  bool get isThaiQr => paymentMethod == 'thaiqr';

  /// Not cash on delivery and the payment is not confirmed yet (e.g. Thai QR
  /// waiting for admin). The rider must not treat it as paid.
  bool get awaitingPayment => !cod && paid == false;

  /// The rider must collect cash before completing: COD, or a Thai QR
  /// payment master admin has not verified yet (the customer pays cash).
  bool get cashDue => cashDueFlag ?? (cod || (isThaiQr && paid == false));

  /// Thai QR not verified, so the rider collects cash instead.
  bool get thaiQrCashFallback => !cod && cashDue;

  /// Payment pill text and colour, shared by every screen.
  ({String label, Tone tone, IconData icon}) get paymentBadge {
    if (cod) {
      return (label: 'COD', tone: Tone.orange, icon: Icons.payments_rounded);
    }
    final method = switch (paymentMethod) {
      'thaiqr' => 'ThaiQR',
      'card' => 'Card',
      _ => '',
    };
    if (awaitingPayment && codCollected) {
      return (
        label: method.isEmpty ? 'Cash collected' : '$method · Cash collected',
        tone: Tone.green,
        icon: Icons.payments_rounded,
      );
    }
    if (awaitingPayment) {
      return (
        label: method.isEmpty ? 'Unpaid' : '$method · Unpaid',
        tone: Tone.red,
        icon: Icons.hourglass_top_rounded,
      );
    }
    return (
      label: method.isEmpty ? 'Prepaid' : '$method · Paid',
      tone: Tone.green,
      icon: Icons.verified_rounded,
    );
  }

  bool get proofAttached => proofPath != null && proofPath!.isNotEmpty;

  /// Server rule for `complete`: photo, plus the cash recorded for COD and
  /// for Thai QR that admin has not verified.
  bool get canComplete =>
      stage == FoodStage.outForDelivery &&
      proofAttached &&
      (!cashDue || codCollected);

  String get shortId => Formatters.orderId(id);

  dynamic timeOf(String stage) {
    for (final t in timeline.reversed) {
      if (t.stage == stage) return t.at;
    }
    return null;
  }

  /// Best timestamp for "when did this happen" lists.
  dynamic get lastActivityAt => timeline.isNotEmpty
      ? timeline.last.at
      : (codCollection?.collectedAt ?? assignedAt);

  dynamic get acknowledgedAt => timeOf('accepted');
  dynamic get pickedUpAt => timeOf('picked_up');
  dynamic get outForDeliveryAt => timeOf('out_for_delivery');

  ({String label, Tone tone, IconData icon}) get statusBadge => switch (stage) {
    FoodStage.assigned => (
      label: 'New',
      tone: Tone.orange,
      icon: Icons.notifications_active_rounded,
    ),
    FoodStage.accepted =>
      foodReady
          ? (
              label: 'Food ready',
              tone: Tone.green,
              icon: Icons.check_circle_rounded,
            )
          : (
              label: 'Preparing',
              tone: Tone.amber,
              icon: Icons.soup_kitchen_rounded,
            ),
    FoodStage.pickedUp => (
      label: 'Picked up',
      tone: Tone.violet,
      icon: Icons.shopping_bag_rounded,
    ),
    FoodStage.outForDelivery => (
      label: 'On the way',
      tone: Tone.navy,
      icon: Icons.delivery_dining_rounded,
    ),
    FoodStage.delivered => (
      label: 'Delivered',
      tone: Tone.green,
      icon: Icons.task_alt_rounded,
    ),
    FoodStage.cancelled => (
      label: 'Cancelled',
      tone: Tone.red,
      icon: Icons.cancel_rounded,
    ),
  };
}
