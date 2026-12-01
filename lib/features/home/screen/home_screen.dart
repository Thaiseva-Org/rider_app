import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/home_shell.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/feedback_views.dart';
import '../../auth/service/auth_provider.dart';
import '../../auth/widget/brand_mark.dart';
import '../../chat/service/chat_provider.dart';
import '../../food_delivery/service/food_jobs_provider.dart';
import '../../food_delivery/widget/food_job_cards.dart';
import '../../transport/service/transport_provider.dart';
import '../../transport/service/transport_service.dart';
import '../../transport/widget/trip_widgets.dart';
import '../service/availability_provider.dart';
import '../service/sync_provider.dart';
import '../widget/home_widgets.dart';

/// Home / My Jobs: availability, today's numbers, new assignments and the
/// current job. Food and Taxi/Van stay in clearly separate sections.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    ref.read(refreshTickProvider.notifier).bump();
    await ref.read(foodJobsProvider.notifier).refresh();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    if (session == null) return const SizedBox.shrink();
    final foodAsync = ref.watch(foodJobsProvider);
    final newFood = ref.watch(newFoodAssignmentsProvider);
    final activeFood = ref.watch(activeFoodJobsProvider);
    final deliveredToday = ref.watch(deliveredTodayProvider);
    final cash = ref.watch(foodCashSummaryProvider);
    final unread = ref.watch(totalUnreadProvider);

    final tripsAsync = session.hasTransport
        ? ref.watch(tripsProvider(TripFilter.active))
        : null;
    final activeTrips = session.hasTransport
        ? ref.watch(activeTripsProvider)
        : const [];
    final newTrips = activeTrips.where((t) => t.needsAcknowledge).toList();
    final ongoingTrips = activeTrips.where((t) => !t.needsAcknowledge).toList();
    final status = ref.watch(riderStatusProvider);

    final nothing =
        newFood.isEmpty && activeFood.isEmpty && activeTrips.isEmpty;
    final theme = Theme.of(context);

    return RefreshIndicator(
      onRefresh: () => _refresh(ref),
      edgeOffset: 120,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Container(
              decoration: const BoxDecoration(
                gradient: AppColors.heroGradient,
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(32),
                ),
              ),
              child: Stack(
                children: [
                  const Positioned.fill(child: RoadPattern()),
                  SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 16, 22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _greeting(),
                                      style: const TextStyle(
                                        color: Colors.white60,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      session.firstName,
                                      style: theme.textTheme.headlineMedium
                                          ?.copyWith(color: Colors.white),
                                    ),
                                  ],
                                ),
                              ),
                              _HeaderButton(
                                icon: Icons.chat_bubble_outline_rounded,
                                badge: unread,
                                onTap: () => ref
                                    .read(shellTabProvider.notifier)
                                    .select(ShellTab.chat),
                              ),
                              const SizedBox(width: 8),
                              GestureDetector(
                                onTap: () => ref
                                    .read(shellTabProvider.notifier)
                                    .select(ShellTab.profile),
                                child: CircleAvatar(
                                  radius: 21,
                                  backgroundColor: AppColors.orange500,
                                  child: Text(
                                    Formatters.initials(session.name),
                                    style: const TextStyle(
                                      color: AppColors.navy950,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              const SyncChip(),
                              if (session.hasFood) const _ServiceTag('Food'),
                              if (session.hasTaxi) const _ServiceTag('Taxi'),
                              if (session.hasVan) const _ServiceTag('Van'),
                            ],
                          ),
                          const SizedBox(height: 16),
                          const AvailabilityCard(),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            sliver: SliverList.list(
              children: [
                Row(
                  children: [
                    if (session.hasFood) ...[
                      StatTile(
                        icon: Icons.task_alt_rounded,
                        value: '$deliveredToday',
                        label: 'Delivered today',
                        color: AppColors.success600,
                        onTap: () => ref
                            .read(shellTabProvider.notifier)
                            .select(ShellTab.history),
                      ),
                      const SizedBox(width: 10),
                      StatTile(
                        icon: Icons.account_balance_wallet_rounded,
                        value: Formatters.money(cash.outstanding),
                        label: 'COD with you',
                        color: AppColors.orange600,
                        onTap: () => ref
                            .read(shellTabProvider.notifier)
                            .select(ShellTab.history),
                      ),
                    ],
                    if (session.hasFood && session.hasTransport)
                      const SizedBox(width: 10),
                    if (session.hasTransport)
                      StatTile(
                        icon: Icons.local_taxi_rounded,
                        value: '${activeTrips.length}',
                        label: 'Active trips',
                        color: AppColors.navy700,
                        onTap: () => ref
                            .read(shellTabProvider.notifier)
                            .select(ShellTab.trips),
                      ),
                  ],
                ),
                if (foodAsync.hasError && !foodAsync.hasValue) ...[
                  const SizedBox(height: 16),
                  MessageBanner(
                    'Couldn\'t load food jobs: ${foodAsync.error}',
                    action: TextButton(
                      onPressed: () =>
                          ref.read(foodJobsProvider.notifier).refresh(),
                      child: const Text('Retry'),
                    ),
                  ),
                ],
                if (tripsAsync?.hasError == true &&
                    tripsAsync?.hasValue != true) ...[
                  const SizedBox(height: 16),
                  MessageBanner(
                    'Couldn\'t load trips: ${tripsAsync!.error}',
                    action: TextButton(
                      onPressed: () => ref
                          .read(tripsProvider(TripFilter.active).notifier)
                          .refresh(),
                      child: const Text('Retry'),
                    ),
                  ),
                ],

                // ─── New assignments ───
                if (newFood.isNotEmpty || newTrips.isNotEmpty) ...[
                  SectionTitle(
                    'New assignments',
                    count: newFood.length + newTrips.length,
                  ),
                  for (final job in newFood)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: FoodAssignmentCard(job: job),
                    ),
                  for (final trip in newTrips)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: TripCard(trip: trip, highlight: true),
                    ),
                ],

                // ─── Current work ───
                if (activeFood.isNotEmpty) ...[
                  SectionTitle(
                    activeFood.length == 1
                        ? 'Current delivery'
                        : 'Current deliveries',
                    count: activeFood.length > 1 ? activeFood.length : null,
                  ),
                  for (final job in activeFood)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: CurrentDeliveryCard(job: job),
                    ),
                ],
                if (ongoingTrips.isNotEmpty) ...[
                  SectionTitle(
                    'Active trips',
                    trailing: TextButton(
                      onPressed: () => ref
                          .read(shellTabProvider.notifier)
                          .select(ShellTab.trips),
                      child: const Text('See all'),
                    ),
                  ),
                  for (final trip in ongoingTrips.take(3))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: TripCard(trip: trip),
                    ),
                ],

                if (nothing &&
                    (foodAsync.isLoading || (tripsAsync?.isLoading ?? false)))
                  const Padding(
                    padding: EdgeInsets.only(top: 40),
                    child: LoadingView(message: 'Checking for jobs…'),
                  )
                else if (nothing)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: EmptyState(
                      icon: status == RiderStatus.offline
                          ? Icons.bedtime_rounded
                          : Icons.radar_rounded,
                      title: status == RiderStatus.offline
                          ? 'You\'re offline'
                          : 'You\'re all caught up',
                      message: status == RiderStatus.offline
                          ? 'Switch to available so operations can assign you jobs.'
                          : 'New assignments will appear here instantly. Keep the app open for the fastest alerts.',
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning,';
    if (h < 17) return 'Good afternoon,';
    return 'Good evening,';
  }
}

class _HeaderButton extends StatelessWidget {
  final IconData icon;
  final int badge;
  final VoidCallback onTap;
  const _HeaderButton({
    required this.icon,
    required this.badge,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white.withValues(alpha: 0.12),
    shape: const CircleBorder(),
    child: IconButton(
      onPressed: onTap,
      icon: Badge(
        isLabelVisible: badge > 0,
        backgroundColor: AppColors.orange500,
        textColor: AppColors.navy950,
        label: Text('$badge'),
        child: Icon(icon, color: Colors.white),
      ),
    ),
  );
}

class _ServiceTag extends StatelessWidget {
  final String label;
  const _ServiceTag(this.label);

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      border: Border.all(color: Colors.white24),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      label,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}
