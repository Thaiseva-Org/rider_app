import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/maps/job_route_map.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/feedback_views.dart';
import '../../../core/widgets/slide_to_confirm.dart';
import '../../../core/widgets/status_pill.dart';
import '../../chat/model/chat_message.dart';
import '../../chat/screen/chat_screen.dart';
import '../model/food_job.dart';
import '../service/delivery_controller.dart';
import '../service/food_jobs_provider.dart';
import '../service/pickup_clock.dart';
import '../widget/delivery_sections.dart';
import '../widget/pickup_countdown.dart';
import '../widget/stage_tracker.dart';

/// One Food order, from assignment to delivered. Shows only the next valid
/// step; refreshes every few seconds so "Food ready" appears promptly.
class FoodJobScreen extends ConsumerStatefulWidget {
  final String orderId;
  const FoodJobScreen({super.key, required this.orderId});

  @override
  ConsumerState<FoodJobScreen> createState() => _FoodJobScreenState();
}

class _FoodJobScreenState extends ConsumerState<FoodJobScreen> {
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(AppConfig.activeJobPollInterval, (_) {
      final job = ref.read(foodJobProvider(widget.orderId));
      if (job != null && job.isOpen) {
        ref.read(foodJobsProvider.notifier).refresh();
      }
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  DeliveryController get _controller =>
      ref.read(deliveryControllerProvider(widget.orderId).notifier);

  void _result(bool ok, String success) {
    if (!mounted) return;
    final error = ref.read(deliveryControllerProvider(widget.orderId)).error;
    showAppSnack(
      context,
      ok ? success : (error ?? 'Something went wrong.'),
      error: !ok,
    );
  }

  Future<void> _reportProblem(FoodJob job) async {
    final reason = await showReasonSheet(
      context,
      title: 'Report a problem',
      subtitle:
          'Operations will be alerted with order #${job.shortId}. The delivery stays open.',
      options: AppConfig.quickIssues,
      submitLabel: 'Send report',
    );
    if (reason == null) return;
    _result(
      await _controller.reportProblem(reason),
      'Problem reported to operations.',
    );
  }

  Future<void> _decline(FoodJob job) async {
    final reason = await showReasonSheet(
      context,
      title: 'Unable to take assignment',
      subtitle:
          'Operations will see your reason and reassign order #${job.shortId}.',
      options: AppConfig.declineReasons,
      submitLabel: 'Send to operations',
      destructive: true,
    );
    if (reason == null) return;
    _result(
      await _controller.decline(reason),
      'Reason sent. Operations will reassign this order.',
    );
  }

  Future<void> _acknowledgeDelivery(FoodJob job) async {
    final photo = ref.read(deliveryControllerProvider(widget.orderId)).photo;
    final confirmed = await showDeliveryReview(context, job, photo);
    if (!confirmed) return;
    _result(
      await _controller.acknowledgeDelivery(),
      'Delivery acknowledged. Great job!',
    );
  }

  void _openChat() => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) =>
          ChatScreen(channel: ChatChannel.food, attachOrderId: widget.orderId),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final jobs = ref.watch(foodJobsProvider);
    final job = ref.watch(foodJobProvider(widget.orderId));
    final ui = ref.watch(deliveryControllerProvider(widget.orderId));

    if (job == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Order')),
        body: jobs.isLoading
            ? const LoadingView()
            : EmptyState(
                icon: Icons.assignment_late_rounded,
                title: 'Order no longer assigned',
                message: 'This order was reassigned or removed by operations.',
                action: FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Back to home'),
                ),
              ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('#${job.shortId}'),
        actions: [
          IconButton(
            tooltip: 'Rider Chat',
            onPressed: _openChat,
            icon: const Icon(Icons.chat_bubble_outline_rounded),
          ),
          if (job.isOpen)
            IconButton(
              tooltip: 'Report problem',
              onPressed: () => _reportProblem(job),
              icon: const Icon(Icons.outlined_flag_rounded),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(foodJobsProvider.notifier).refresh(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            _Header(job: job),
            const SizedBox(height: 14),
            if (job.isOpen) ...[
              JobRouteMap(
                pickup: latLngFrom(job.pickupLocation),
                drop: latLngFrom(job.destination),
                phase:
                    job.stage == FoodStage.assigned ||
                        job.stage == FoodStage.accepted
                    ? RoutePhase.toPickup
                    : RoutePhase.toDrop,
                pickupTitle: job.restaurant,
                dropTitle: job.customer,
                motorbike: true,
              ),
              const SizedBox(height: 14),
            ],
            if (ui.error != null) ...[
              MessageBanner(
                ui.error!,
                action: _DismissButton(onTap: _controller.clearError),
              ),
              const SizedBox(height: 14),
            ],
            if (ui.completionPending) ...[
              MessageBanner(
                'Delivery acknowledgement is pending server confirmation. Your photo and payment are saved.',
                kind: MessageKind.warning,
                title: 'Pending',
                icon: Icons.hourglass_top_rounded,
                action: FilledButton.icon(
                  onPressed: ui.busy == null
                      ? () => _acknowledgeDelivery(job)
                      : null,
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                  icon: const Icon(Icons.replay_rounded, size: 18),
                  label: const Text('Retry'),
                ),
              ),
              const SizedBox(height: 14),
            ],
            ..._stageBody(job, ui),
            const SizedBox(height: 14),
            _Timeline(job: job),
          ],
        ),
      ),
      bottomNavigationBar: _bottomAction(job, ui),
    );
  }

  List<Widget> _stageBody(FoodJob job, DeliveryUiState ui) {
    const gap = SizedBox(height: 14);
    switch (job.stage) {
      case FoodStage.assigned:
        return [
          if (ui.declineSent) ...[
            const MessageBanner(
              'Your reason was sent. Waiting for operations to reassign this order.',
              kind: MessageKind.info,
              icon: Icons.hourglass_top_rounded,
            ),
            gap,
          ],
          if (PickupClock.deadline(job) != null) ...[
            PickupCountdownBanner(job: job),
            gap,
          ],
          PickupSection(job: job),
          gap,
          CustomerSection(job: job),
          gap,
          PaymentSection(job: job, allowCollect: false),
        ];
      case FoodStage.accepted:
        return [
          if (PickupClock.deadline(job) != null) ...[
            PickupCountdownBanner(job: job),
            gap,
          ],
          if (!job.foodReady) ...[
            const MessageBanner(
              'The restaurant is preparing this order. "Food received" unlocks when they mark it ready — this screen updates automatically.',
              kind: MessageKind.warning,
              title: 'Waiting for food',
              icon: Icons.soup_kitchen_rounded,
            ),
            gap,
          ],
          PickupSection(job: job),
          gap,
          OrderItemsSection(job: job),
          gap,
          PaymentSection(job: job, allowCollect: false),
        ];
      case FoodStage.pickedUp:
        return [
          CustomerSection(job: job),
          gap,
          PaymentSection(job: job, allowCollect: false),
        ];
      case FoodStage.outForDelivery:
        return [
          CustomerSection(job: job),
          gap,
          PaymentSection(job: job, allowCollect: true),
          gap,
          ProofPhotoSection(job: job),
        ];
      case FoodStage.delivered:
        return [
          _DoneCard(job: job),
          gap,
          PaymentSection(job: job, allowCollect: false),
          if (job.proofAttached) ...[gap, ProofPhotoSection(job: job)],
        ];
      case FoodStage.cancelled:
        return [
          const MessageBanner(
            'This order was cancelled. No further action is needed.',
            title: 'Order cancelled',
            icon: Icons.cancel_rounded,
          ),
        ];
    }
  }

  Widget? _bottomAction(FoodJob job, DeliveryUiState ui) {
    final Widget? action = switch (job.stage) {
      FoodStage.assigned when !ui.declineSent => Row(
        children: [
          OutlinedButton(
            onPressed: ui.busy != null ? null : () => _decline(job),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.danger600,
              minimumSize: const Size(0, 62),
            ),
            child: const Text('Unable to take'),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SlideToConfirm(
              label: 'Acknowledge assignment',
              onConfirm: () async => _result(
                await _controller.acknowledge(),
                'Assignment acknowledged.',
              ),
            ),
          ),
        ],
      ),
      FoodStage.accepted => SlideToConfirm(
        label: 'Food received',
        disabledLabel: 'Waiting for food to be ready',
        enabled: job.foodReady,
        icon: Icons.shopping_bag_rounded,
        onConfirm: () async => _result(
          await _controller.foodReceived(),
          'Pickup recorded. Start the delivery when ready.',
        ),
      ),
      FoodStage.pickedUp => SlideToConfirm(
        label: 'Out for delivery',
        icon: Icons.delivery_dining_rounded,
        gradient: AppColors.busyGradient,
        onConfirm: () async => _result(
          await _controller.outForDelivery(),
          'You\'re on the way. Drive safe!',
        ),
      ),
      FoodStage.outForDelivery => SlideToConfirm(
        label: 'Acknowledge delivery',
        disabledLabel: !job.proofAttached
            ? 'Upload delivery photo first'
            : job.thaiQrCashFallback
            ? 'ThaiQR not verified — collect cash first'
            : 'Record cash collection first',
        enabled: job.canComplete && ui.busy == null,
        icon: Icons.task_alt_rounded,
        gradient: AppColors.onlineGradient,
        onConfirm: () => _acknowledgeDelivery(job),
      ),
      _ => null,
    };
    if (action == null) return null;
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.borderSoft)),
        ),
        child: action,
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final FoodJob job;
  const _Header({required this.job});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badge = job.statusBadge;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Pills wrap to a second line on narrow screens.
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    StatusPill(badge.label, tone: badge.tone, icon: badge.icon),
                    PaymentPill(job: job),
                  ],
                ),
              ),
              if (job.cashDue) ...[
                const SizedBox(width: 8),
                Text(
                  Formatters.amount(job.amount),
                  style: theme.textTheme.titleMedium,
                ),
              ],
            ],
          ),
          const SizedBox(height: 18),
          StageTracker(stage: job.stage),
        ],
      ),
    );
  }
}

class _DoneCard extends StatelessWidget {
  final FoodJob job;
  const _DoneCard({required this.job});

  @override
  Widget build(BuildContext context) => AppCard(
    gradient: AppColors.onlineGradient,
    child: Row(
      children: [
        const Icon(Icons.task_alt_rounded, color: Colors.white, size: 40),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Delivered',
                style: Theme.of(context).textTheme.headlineSmall
                    ?.copyWith(color: Colors.white),
              ),
              Text(
                'Order #${job.shortId} is complete.',
                style: const TextStyle(color: Colors.white70),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Timeline extends StatelessWidget {
  final FoodJob job;
  const _Timeline({required this.job});

  static const _labels = {
    'accepted': 'Assignment acknowledged',
    'picked_up': 'Food received',
    'out_for_delivery': 'Out for delivery',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entries = [
      if (job.assignedAt != null) ('Assigned to you', job.assignedAt),
      for (final t in job.timeline)
        (_labels[t.stage] ?? Formatters.titleCase(t.stage), t.at),
      if (job.codCollection != null)
        ('Cash collected', job.codCollection!.collectedAt),
      if (job.codCollection?.settled == true)
        ('Cash handed over', job.codCollection!.settledAt),
    ];
    if (entries.isEmpty) return const SizedBox.shrink();
    return SectionCard(
      icon: Icons.timeline_rounded,
      title: 'Activity',
      tone: Tone.grey,
      children: [
        for (final (label, at) in entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                const Icon(Icons.circle, size: 8, color: AppColors.navy700),
                const SizedBox(width: 12),
                Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
                Text(Formatters.friendly(at), style: theme.textTheme.bodySmall),
              ],
            ),
          ),
      ],
    );
  }
}

class _DismissButton extends StatelessWidget {
  final VoidCallback onTap;
  const _DismissButton({required this.onTap});

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: const Size(0, 30),
      ),
      child: const Text('Dismiss'),
    ),
  );
}
