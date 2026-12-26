import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/feedback_views.dart';
import '../../../core/widgets/status_pill.dart';
import '../model/food_job.dart';
import '../screen/food_job_screen.dart';
import '../service/delivery_controller.dart';
import '../service/pickup_clock.dart';
import 'pickup_countdown.dart';
import 'stage_tracker.dart';

/// New Food assignment: Acknowledge Assignment (primary) or Unable to Take
/// Assignment (secondary, requires a reason).
class FoodAssignmentCard extends ConsumerWidget {
  final FoodJob job;
  const FoodAssignmentCard({super.key, required this.job});

  Future<void> _acknowledge(BuildContext context, WidgetRef ref) async {
    final ok = await ref
        .read(deliveryControllerProvider(job.id).notifier)
        .acknowledge();
    if (!context.mounted) return;
    if (ok) {
      showAppSnack(
        context,
        'Assignment acknowledged. Head to ${job.restaurant}.',
      );
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => FoodJobScreen(orderId: job.id)));
    } else {
      final error = ref.read(deliveryControllerProvider(job.id)).error;
      if (error != null) showAppSnack(context, error, error: true);
    }
  }

  Future<void> _decline(BuildContext context, WidgetRef ref) async {
    final reason = await showReasonSheet(
      context,
      title: 'Unable to take assignment',
      subtitle:
          'Operations will see your reason and reassign order ${job.shortId}.',
      options: AppConfig.declineReasons,
      submitLabel: 'Send to operations',
      destructive: true,
    );
    if (reason == null || !context.mounted) return;
    final ok = await ref
        .read(deliveryControllerProvider(job.id).notifier)
        .decline(reason);
    if (!context.mounted) return;
    showAppSnack(
      context,
      ok
          ? 'Reason sent. Operations will reassign this order.'
          : (ref.read(deliveryControllerProvider(job.id)).error ??
                'Could not send.'),
      error: !ok,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(deliveryControllerProvider(job.id));
    final theme = Theme.of(context);
    return AppCard(
      padding: EdgeInsets.zero,
      border: const BorderSide(color: AppColors.orange100, width: 1.5),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => FoodJobScreen(orderId: job.id))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
            decoration: const BoxDecoration(
              color: AppColors.orange50,
              borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
            ),
            child: Row(
              children: [
                const PulseDot(size: 8),
                const SizedBox(width: 4),
                Text(
                  'NEW FOOD ASSIGNMENT',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: AppColors.orange600,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                  ),
                ),
                const Spacer(),
                if (job.assignedAt != null)
                  Text(
                    Formatters.relative(job.assignedAt),
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '#${job.shortId}',
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                    PaymentPill(job: job),
                  ],
                ),
                if (PickupClock.deadline(job) != null) ...[
                  const SizedBox(height: 10),
                  PickupCountdownPill(job: job),
                ],
                const SizedBox(height: 12),
                _RouteLine(
                  from: job.restaurant,
                  fromDetail: job.pickupAddress,
                  to: 'Deliver to',
                  toDetail: job.deliveryAddress,
                ),
                if (job.cod) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Collect ${Formatters.amount(job.amount)} cash on delivery',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.orange600,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                if (ui.declineSent)
                  const MessageBanner(
                    'Your reason was sent. Waiting for operations to reassign this order.',
                    kind: MessageKind.info,
                    icon: Icons.hourglass_top_rounded,
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: ui.busy != null
                              ? null
                              : () => _decline(context, ref),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.danger600,
                          ),
                          child: Text(
                            ui.busy == 'decline'
                                ? 'Sending…'
                                : 'Unable to take',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: FilledButton.icon(
                          onPressed: ui.busy != null
                              ? null
                              : () => _acknowledge(context, ref),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 50),
                          ),
                          icon: ui.busy == 'acknowledge'
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.check_rounded),
                          label: const Text('Acknowledge'),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One of the rider's in-progress deliveries, with progress and next step.
class CurrentDeliveryCard extends StatelessWidget {
  final FoodJob job;
  const CurrentDeliveryCard({super.key, required this.job});

  String get _nextStep => switch (job.stage) {
    FoodStage.accepted =>
      job.foodReady
          ? 'Food is ready — collect it now'
          : 'Head to the restaurant · food is being prepared',
    FoodStage.pickedUp => 'Start the delivery when you leave',
    FoodStage.outForDelivery =>
      job.cashDue && !job.codCollected
          ? (job.thaiQrCashFallback
                ? 'ThaiQR not verified — collect ${Formatters.amount(job.amount)} cash'
                : 'Collect ${Formatters.amount(job.amount)} and upload proof')
          : (job.proofAttached
                ? 'Review and acknowledge delivery'
                : 'Upload delivery photo'),
    _ => job.stage.label,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badge = job.statusBadge;
    return AppCard(
      gradient: AppColors.heroGradient,
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => FoodJobScreen(orderId: job.id))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.delivery_dining_rounded,
                color: AppColors.orange500,
              ),
              const SizedBox(width: 8),
              Text(
                'CURRENT DELIVERY',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: Colors.white70,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
              const Spacer(),
              StatusPill(
                badge.label,
                tone: badge.tone,
                icon: badge.icon,
                dense: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '#${job.shortId} · ${job.restaurant}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleLarge?.copyWith(color: Colors.white),
          ),
          const SizedBox(height: 4),
          Text(
            job.stage == FoodStage.accepted
                ? job.pickupAddress
                : job.deliveryAddress,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70),
          ),
          if (PickupClock.deadline(job) != null) ...[
            const SizedBox(height: 12),
            PickupCountdownPill(job: job),
          ],
          const SizedBox(height: 18),
          StageTracker(stage: job.stage, light: true),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.flag_circle_rounded,
                  color: AppColors.orange500,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _nextStep,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: Colors.white),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact row for history lists.
class FoodHistoryTile extends StatelessWidget {
  final FoodJob job;
  const FoodHistoryTile({super.key, required this.job});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badge = job.statusBadge;
    return AppCard(
      padding: const EdgeInsets.all(14),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => FoodJobScreen(orderId: job.id))),
      child: Row(
        children: [
          IconTile(
            icon: Icons.restaurant_rounded,
            tone: job.isDelivered ? Tone.green : Tone.red,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  job.restaurant,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  '#${job.shortId} · ${Formatters.friendly(job.lastActivityAt)}',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    StatusPill(badge.label, tone: badge.tone, dense: true),
                    if (!job.cod) PaymentPill(job: job, dense: true),
                    if (job.cod)
                      StatusPill(
                        'COD ${Formatters.money(job.codCollection?.amount ?? job.amount)}'
                        '${job.codCollection == null
                            ? ''
                            : job.codCollection!.settled
                            ? ' · handed over'
                            : ' · with you'}',
                        tone: job.codCollection?.settled == true
                            ? Tone.green
                            : Tone.orange,
                        dense: true,
                      ),
                    StatusPill(
                      job.proofAttached ? 'Proof ✓' : 'No proof',
                      tone: job.proofAttached ? Tone.navy : Tone.grey,
                      dense: true,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: AppColors.inkSubtle),
        ],
      ),
    );
  }
}

class _RouteLine extends StatelessWidget {
  final String from;
  final String fromDetail;
  final String to;
  final String toDetail;
  const _RouteLine({
    required this.from,
    required this.fromDetail,
    required this.to,
    required this.toDetail,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget stop(IconData icon, Color color, String title, String detail) => Row(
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
    return Column(
      children: [
        stop(Icons.storefront_rounded, AppColors.navy700, from, fromDetail),
        Padding(
          padding: const EdgeInsets.only(left: 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Container(width: 2, height: 14, color: AppColors.border),
          ),
        ),
        stop(Icons.location_on_rounded, AppColors.orange600, to, toDetail),
      ],
    );
  }
}
