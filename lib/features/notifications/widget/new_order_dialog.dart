import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/status_pill.dart';
import '../../food_delivery/service/delivery_controller.dart';
import '../../food_delivery/widget/pickup_countdown.dart';
import '../../transport/service/transport_provider.dart';
import '../service/new_order_alerts_provider.dart';
import '../service/order_alarm.dart';

/// Shows the ringing pop-up for [alert]. Resolves with the alert when the
/// rider acknowledged it, or null when they closed it (or it went away).
Future<NewOrderAlert?> showNewOrderDialog(
  BuildContext context,
  NewOrderAlert alert,
) => showGeneralDialog<NewOrderAlert>(
  context: context,
  barrierDismissible: false,
  barrierLabel: 'New order',
  barrierColor: Colors.black.withValues(alpha: 0.6),
  transitionDuration: const Duration(milliseconds: 220),
  pageBuilder: (_, _, _) => NewOrderDialog(alertKey: alert.key),
  transitionBuilder: (_, animation, _, child) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutBack,
    );
    return FadeTransition(
      opacity: animation,
      child: ScaleTransition(
        scale: Tween(begin: 0.9, end: 1.0).animate(curved),
        child: child,
      ),
    );
  },
);

/// New-order pop-up: details, ✕ to close, and Acknowledge. The alarm rings
/// until one of the two is pressed. Closes by itself if the assignment is
/// acknowledged elsewhere, reassigned or cancelled.
class NewOrderDialog extends ConsumerStatefulWidget {
  final String alertKey;
  const NewOrderDialog({super.key, required this.alertKey});

  @override
  ConsumerState<NewOrderDialog> createState() => _NewOrderDialogState();
}

class _NewOrderDialogState extends ConsumerState<NewOrderDialog> {
  NewOrderAlert? _alert;
  bool _acknowledging = false;
  bool _closed = false;
  String? _error;

  void _close([NewOrderAlert? result]) {
    if (_closed || !mounted) return;
    _closed = true;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    if (route.isCurrent) {
      Navigator.of(context).pop(result);
    } else {
      Navigator.of(context).removeRoute(route);
    }
  }

  void _dismiss() {
    final alert = _alert;
    if (alert == null || _acknowledging) return;
    unawaited(ref.read(orderAlarmProvider).stop());
    ref.read(dismissedOrderAlertsProvider.notifier).dismiss(alert.key);
    _close();
  }

  Future<void> _acknowledge() async {
    final alert = _alert;
    if (alert == null || _acknowledging) return;
    setState(() {
      _acknowledging = true;
      _error = null;
    });
    final alarm = ref.read(orderAlarmProvider);
    unawaited(alarm.stop());

    final bool ok;
    final String? error;
    if (alert.food != null) {
      final id = alert.food!.id;
      ok = await ref
          .read(deliveryControllerProvider(id).notifier)
          .acknowledge();
      error = ok ? null : ref.read(deliveryControllerProvider(id)).error;
    } else {
      final id = alert.trip!.id;
      ok = await ref.read(tripActionProvider(id).notifier).advance(alert.trip!);
      error = ok ? null : ref.read(tripActionProvider(id)).error;
    }
    if (!mounted) return;
    if (ok) {
      _close(alert);
      return;
    }
    setState(() {
      _acknowledging = false;
      _error = error ?? 'Could not acknowledge. Try again.';
    });
    // Still unacknowledged: keep ringing if the pop-up is still needed.
    final stillPending = ref
        .read(pendingOrderAlertsProvider)
        .any((a) => a.key == widget.alertKey);
    if (stillPending) {
      unawaited(alarm.start());
    } else {
      _close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = ref.watch(pendingOrderAlertsProvider);
    NewOrderAlert? current;
    for (final a in pending) {
      if (a.key == widget.alertKey) current = a;
    }
    if (current != null) {
      _alert = current;
    } else if (!_acknowledging) {
      // Acknowledged elsewhere, reassigned or cancelled.
      WidgetsBinding.instance.addPostFrameCallback((_) => _close());
    }
    // Keep the action controllers alive while their request runs.
    final alert = _alert;
    if (alert?.food != null) {
      ref.watch(deliveryControllerProvider(alert!.food!.id));
    } else if (alert?.trip != null) {
      ref.watch(tripActionProvider(alert!.trip!.id));
    }
    if (alert == null) return const SizedBox.shrink();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _dismiss();
      },
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Material(
                color: AppColors.card,
                borderRadius: BorderRadius.circular(26),
                clipBehavior: Clip.antiAlias,
                child: _DialogBody(
                  alert: alert,
                  acknowledging: _acknowledging,
                  error: _error,
                  more: pending.where((a) => a.key != alert.key).length,
                  onClose: _dismiss,
                  onAcknowledge: _acknowledge,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DialogBody extends StatelessWidget {
  final NewOrderAlert alert;
  final bool acknowledging;
  final String? error;
  final int more;
  final VoidCallback onClose;
  final VoidCallback onAcknowledge;

  const _DialogBody({
    required this.alert,
    required this.acknowledging,
    required this.error,
    required this.more,
    required this.onClose,
    required this.onAcknowledge,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final food = alert.food;
    final trip = alert.trip;

    final String heading;
    final IconData icon;
    final String id;
    final ({IconData icon, String title, String detail}) from;
    final ({IconData icon, String title, String detail}) to;
    final List<Widget> extras;

    if (food != null) {
      heading = 'NEW FOOD ORDER';
      icon = Icons.delivery_dining_rounded;
      id = food.shortId;
      from = (
        icon: Icons.storefront_rounded,
        title: food.restaurant,
        detail: food.pickupAddress,
      );
      to = (
        icon: Icons.location_on_rounded,
        title: food.customer,
        detail: food.deliveryAddress,
      );
      extras = [
        StatusPill(
          food.cod
              ? 'Cash ${Formatters.amount(food.amount)}'
              : food.paymentBadge.label,
          tone: food.paymentBadge.tone,
          icon: food.paymentBadge.icon,
        ),
        if (food.foodReady)
          const StatusPill(
            'Food ready',
            tone: Tone.green,
            icon: Icons.check_circle_rounded,
          )
        else
          PickupCountdownPill(job: food),
        if (food.items.isNotEmpty)
          StatusPill(
            '${food.items.fold<int>(0, (n, i) => n + i.quantity)} items',
            tone: Tone.navy,
            icon: Icons.shopping_bag_rounded,
          ),
      ];
    } else {
      heading = 'NEW ${trip!.service.label.toUpperCase()} TRIP';
      icon = trip.service.icon;
      id = trip.shortId;
      from = (
        icon: Icons.trip_origin_rounded,
        title: 'Pickup',
        detail: trip.pickup,
      );
      to = (
        icon: Icons.location_on_rounded,
        title: 'Drop-off',
        detail: trip.destination,
      );
      extras = [
        StatusPill(
          trip.scheduleLabel,
          tone: Tone.navy,
          icon: Icons.schedule_rounded,
        ),
        if (trip.passengerCount != null)
          StatusPill(
            '${trip.passengerCount} pax',
            tone: Tone.violet,
            icon: Icons.people_alt_rounded,
          ),
      ];
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ─── Header ───
        Container(
          padding: const EdgeInsets.fromLTRB(20, 18, 8, 18),
          decoration: const BoxDecoration(gradient: AppColors.heroGradient),
          child: Row(
            children: [
              _RingingIcon(icon: icon),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      heading,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: AppColors.orange500,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '#$id',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: acknowledging ? null : onClose,
                icon: const Icon(Icons.close_rounded, color: Colors.white),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.12),
                ),
              ),
            ],
          ),
        ),

        // ─── Details ───
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Stop(
                icon: from.icon,
                color: AppColors.navy700,
                title: from.title,
                detail: from.detail,
              ),
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    width: 2,
                    height: 14,
                    color: AppColors.border,
                  ),
                ),
              ),
              _Stop(
                icon: to.icon,
                color: AppColors.orange600,
                title: to.title,
                detail: to.detail,
              ),
              const SizedBox(height: 14),
              Wrap(spacing: 8, runSpacing: 8, children: extras),
              if (error != null) ...[
                const SizedBox(height: 14),
                Text(
                  error!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.danger600,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: acknowledging ? null : onAcknowledge,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                  backgroundColor: AppColors.success600,
                  textStyle: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                icon: acknowledging
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.check_rounded),
                label: Text(acknowledging ? 'Acknowledging…' : 'Acknowledge'),
              ),
              if (more > 0) ...[
                const SizedBox(height: 10),
                Text(
                  more == 1
                      ? '1 more new assignment waiting'
                      : '$more more new assignments waiting',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Stop extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String detail;
  const _Stop({
    required this.icon,
    required this.color,
    required this.title,
    required this.detail,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleSmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (detail.isNotEmpty)
                Text(
                  detail,
                  style: theme.textTheme.bodySmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Service icon with a soft pulsing ring while the alarm sounds.
class _RingingIcon extends StatefulWidget {
  final IconData icon;
  const _RingingIcon({required this.icon});

  @override
  State<_RingingIcon> createState() => _RingingIconState();
}

class _RingingIconState extends State<_RingingIcon>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 52,
    height: 52,
    child: AnimatedBuilder(
      animation: _controller,
      builder: (_, child) {
        final t = _controller.value;
        return Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 36 + 16 * t,
              height: 36 + 16 * t,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.orange500.withValues(alpha: 0.35 * (1 - t)),
              ),
            ),
            child!,
          ],
        );
      },
      child: Container(
        width: 40,
        height: 40,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.orange500,
        ),
        child: Icon(widget.icon, color: AppColors.navy950, size: 22),
      ),
    ),
  );
}
