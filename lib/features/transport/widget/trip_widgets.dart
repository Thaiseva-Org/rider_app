import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/status_pill.dart';
import '../model/trip.dart';
import '../screen/trip_detail_screen.dart';

class ServiceChip extends StatelessWidget {
  final TripService service;
  const ServiceChip({super.key, required this.service});

  @override
  Widget build(BuildContext context) => StatusPill(
    service.label,
    tone: service == TripService.van ? Tone.violet : Tone.amber,
    icon: service.icon,
    dense: true,
  );
}

/// Pickup → destination with connecting rail.
class RouteView extends StatelessWidget {
  final String pickup;
  final String destination;
  final int maxLines;
  const RouteView({
    super.key,
    required this.pickup,
    required this.destination,
    this.maxLines = 2,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget stop(Color color, String label, String value) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          margin: const EdgeInsets.only(top: 4),
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: color, width: 3.5),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.inkSubtle,
                ),
              ),
              Text(
                value.isEmpty ? 'Not provided' : value,
                maxLines: maxLines,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
    return Column(
      children: [
        stop(AppColors.navy700, 'Pickup', pickup),
        Padding(
          padding: const EdgeInsets.only(left: 5),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Container(width: 2, height: 16, color: AppColors.border),
          ),
        ),
        stop(AppColors.orange500, 'Drop-off', destination),
      ],
    );
  }
}

class TripCard extends StatelessWidget {
  final Trip trip;
  final bool highlight;
  const TripCard({super.key, required this.trip, this.highlight = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badge = trip.badge;
    return AppCard(
      padding: const EdgeInsets.all(16),
      border: highlight
          ? const BorderSide(color: AppColors.orange100, width: 1.5)
          : null,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => TripDetailScreen(bookingId: trip.id)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (highlight) ...[
                const PulseDot(size: 7),
                const SizedBox(width: 2),
              ],
              ServiceChip(service: trip.service),
              const SizedBox(width: 6),
              StatusPill(badge.label, tone: badge.tone, dense: true),
              const Spacer(),
              Icon(
                Icons.schedule_rounded,
                size: 15,
                color: AppColors.inkSubtle,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  trip.scheduleLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          RouteView(
            pickup: trip.pickup,
            destination: trip.destination,
            maxLines: 1,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(
                Icons.person_rounded,
                size: 16,
                color: AppColors.inkSubtle,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  [
                    trip.customerName,
                    if (trip.passengerCount != null)
                      '${trip.passengerCount} pax',
                    if (trip.flightNumber.isNotEmpty) '✈ ${trip.flightNumber}',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ),
              if (trip.canCollectCash)
                const StatusPill(
                  'Cash due',
                  tone: Tone.orange,
                  icon: Icons.payments_rounded,
                  dense: true,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Vertical stage checklist for a trip.
class TripProgress extends StatelessWidget {
  final Trip trip;
  const TripProgress({super.key, required this.trip});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final current = trip.stage.index;
    return Column(
      children: [
        for (final s in TripStage.values)
          Row(
            children: [
              Column(
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: s.index < current || trip.isCompleted
                          ? AppColors.success500
                          : s.index == current
                          ? AppColors.orange500
                          : Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: s.index <= current
                            ? Colors.transparent
                            : AppColors.border,
                        width: 1.5,
                      ),
                    ),
                    child: s.index < current || trip.isCompleted
                        ? const Icon(
                            Icons.check_rounded,
                            size: 14,
                            color: Colors.white,
                          )
                        : null,
                  ),
                  if (s != TripStage.values.last)
                    Container(
                      width: 2,
                      height: 18,
                      color: s.index < current
                          ? AppColors.success500
                          : AppColors.border,
                    ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: Text(
                    s.label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: s.index == current
                          ? FontWeight.w800
                          : FontWeight.w500,
                      color: s.index <= current
                          ? AppColors.ink
                          : AppColors.inkSubtle,
                    ),
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}
