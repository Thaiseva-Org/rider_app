import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/feedback_views.dart';
import '../../auth/service/auth_provider.dart';
import '../../food_delivery/service/food_jobs_provider.dart';
import '../../food_delivery/widget/food_job_cards.dart';
import '../../transport/service/transport_provider.dart';
import '../../transport/service/transport_service.dart';
import '../../transport/widget/trip_widgets.dart';
import '../widget/cash_summary_card.dart';

/// Own completed work and cash custody. Settlement is recorded by admin.
class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    if (session == null) return const SizedBox.shrink();
    final tabs = [
      if (session.hasFood) const Tab(text: 'Food deliveries'),
      if (session.hasTransport) const Tab(text: 'Taxi & Van'),
    ];
    final views = [
      if (session.hasFood) const _FoodHistory(),
      if (session.hasTransport) const _TripHistory(),
    ];

    return SafeArea(
      bottom: false,
      child: DefaultTabController(
        length: tabs.length,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
              child: Text(
                'History',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
            if (tabs.length > 1)
              TabBar(
                tabs: tabs,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                labelColor: AppColors.navy900,
                unselectedLabelColor: AppColors.inkSubtle,
                indicatorColor: AppColors.orange500,
                indicatorWeight: 3,
                dividerColor: Colors.transparent,
                labelStyle: const TextStyle(fontWeight: FontWeight.w800),
              ),
            Expanded(
              child: views.isEmpty
                  ? const EmptyState(
                      icon: Icons.history_rounded,
                      title: 'Nothing here yet',
                    )
                  : TabBarView(children: views),
            ),
          ],
        ),
      ),
    );
  }
}

class _FoodHistory extends ConsumerWidget {
  const _FoodHistory();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(foodJobsProvider);
    final history = ref.watch(foodHistoryProvider);
    final cash = ref.watch(foodCashSummaryProvider);
    final jobs = async.value ?? const [];
    final settlements = jobs.where((j) => j.codCollection != null).toList()
      ..sort(
        (a, b) =>
            Formatters.millis(b.codCollection!.collectedAt)
                .compareTo(Formatters.millis(a.codCollection!.collectedAt)),
      );

    return RefreshIndicator(
      onRefresh: () => ref.read(foodJobsProvider.notifier).refresh(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          CashSummaryCard(
            collected: cash.collected,
            handedOver: cash.handedOver,
            outstanding: cash.outstanding,
            note: 'Hand COD cash to Food operations. Admin confirms each handover.',
          ),
          if (settlements.isNotEmpty) ...[
            const _Heading('Cash collections'),
            for (final j in settlements.take(20))
              SettlementRow(
                reference: '#${j.shortId}',
                amount: j.codCollection!.amount,
                collectedAt: j.codCollection!.collectedAt,
                settled: j.codCollection!.settled,
                settledAt: j.codCollection!.settledAt,
              ),
          ],
          const _Heading('Completed deliveries'),
          if (async.isLoading && jobs.isEmpty)
            const LoadingView()
          else if (async.hasError && jobs.isEmpty)
            ErrorView(
              error: async.error!,
              onRetry: () => ref.read(foodJobsProvider.notifier).refresh(),
              compact: true,
            )
          else if (history.isEmpty)
            const EmptyState(
              icon: Icons.receipt_long_rounded,
              title: 'No completed deliveries yet',
              compact: true,
            )
          else
            for (final j in history)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: FoodHistoryTile(job: j),
              ),
          if (jobs.length >= 100)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Showing your latest 100 assignments.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }
}

class _TripHistory extends ConsumerWidget {
  const _TripHistory();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(tripsProvider(TripFilter.history));
    final trips = async.value?.trips ?? const [];
    num collected = 0, handed = 0;
    for (final t in trips) {
      final c = t.cashCollection;
      if (c == null) continue;
      collected += c.amount;
      if (c.settled) handed += c.amount;
    }

    return RefreshIndicator(
      onRefresh: () =>
          ref.read(tripsProvider(TripFilter.history).notifier).refresh(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          CashSummaryCard(
            collected: collected,
            handedOver: handed,
            outstanding: collected - handed,
            note: 'Cash collection is a custody record, not payment verification. Transport admin confirms handover.',
          ),
          const _Heading('Past trips'),
          ...async.when(
            loading: () => [const LoadingView()],
            error: (e, _) => [
              ErrorView(
                error: e,
                onRetry: () =>
                    ref.invalidate(tripsProvider(TripFilter.history)),
                compact: true,
              ),
            ],
            data: (state) => [
              if (state.trips.isEmpty)
                const EmptyState(
                  icon: Icons.local_taxi_rounded,
                  title: 'No past trips yet',
                  compact: true,
                ),
              for (final t in state.trips)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TripCard(trip: t),
                ),
              if (state.hasMore)
                Center(
                  child: OutlinedButton(
                    onPressed: state.loadingMore
                        ? null
                        : () => ref
                              .read(tripsProvider(TripFilter.history).notifier)
                              .loadMore(),
                    child: Text(state.loadingMore ? 'Loading…' : 'Load more'),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  final String text;
  const _Heading(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
    child: Text(text, style: Theme.of(context).textTheme.titleLarge),
  );
}
