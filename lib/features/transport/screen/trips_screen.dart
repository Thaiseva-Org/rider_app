import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/feedback_views.dart';
import '../../auth/service/auth_provider.dart';
import '../model/trip.dart';
import '../service/transport_provider.dart';
import '../service/transport_service.dart';
import '../widget/trip_widgets.dart';

/// Assigned Taxi & Van trips with Active / Upcoming / History filters.
class TripsScreen extends ConsumerStatefulWidget {
  const TripsScreen({super.key});

  @override
  ConsumerState<TripsScreen> createState() => _TripsScreenState();
}

class _TripsScreenState extends ConsumerState<TripsScreen> {
  TripFilter _filter = TripFilter.active;
  TripService? _service; // null = all permitted services

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final async = ref.watch(tripsProvider(_filter));
    final both = (session?.hasTaxi ?? false) && (session?.hasVan ?? false);
    final theme = Theme.of(context);

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text('Trips', style: theme.textTheme.headlineMedium),
                ),
                if (session?.hasTaxi ?? false)
                  const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: ServiceChip(service: TripService.taxi),
                  ),
                if (session?.hasVan ?? false)
                  const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: ServiceChip(service: TripService.van),
                  ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Row(
              children: [
                for (final f in const [
                  TripFilter.active,
                  TripFilter.upcoming,
                  TripFilter.history,
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(f.label),
                      selected: _filter == f,
                      onSelected: (_) => setState(() => _filter = f),
                    ),
                  ),
                if (both) ...[
                  Container(
                    width: 1,
                    height: 24,
                    color: AppColors.border,
                    margin: const EdgeInsets.only(right: 8),
                  ),
                  for (final s in TripService.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        avatar: Icon(
                          s.icon,
                          size: 16,
                          color: _service == s
                              ? Colors.white
                              : AppColors.inkMuted,
                        ),
                        label: Text(s.label),
                        selected: _service == s,
                        showCheckmark: false,
                        onSelected: (v) =>
                            setState(() => _service = v ? s : null),
                      ),
                    ),
                ],
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () =>
                  ref.read(tripsProvider(_filter).notifier).refresh(),
              child: async.when(
                loading: () => const LoadingView(message: 'Loading trips…'),
                error: (e, _) => ListView(
                  children: [
                    ErrorView(
                      error: e,
                      onRetry: () => ref.invalidate(tripsProvider(_filter)),
                    ),
                  ],
                ),
                data: (state) {
                  final trips = _service == null
                      ? state.trips
                      : state.trips
                            .where((t) => t.service == _service)
                            .toList();
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                    children: [
                      if (trips.isEmpty)
                        EmptyState(
                          icon: Icons.local_taxi_rounded,
                          title: switch (_filter) {
                            TripFilter.history => 'No past trips yet',
                            TripFilter.upcoming => 'No upcoming trips',
                            _ => 'No active trips',
                          },
                          message: state.hasMore
                              ? 'More assignments may exist further back.'
                              : 'Assigned trips from operations appear here.',
                        ),
                      for (final t in trips)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: TripCard(
                            trip: t,
                            highlight: t.needsAcknowledge,
                          ),
                        ),
                      if (state.hasMore)
                        Center(
                          child: OutlinedButton.icon(
                            onPressed: state.loadingMore
                                ? null
                                : () => ref
                                      .read(tripsProvider(_filter).notifier)
                                      .loadMore(),
                            icon: state.loadingMore
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.expand_more_rounded),
                            label: Text(
                              state.loadingMore ? 'Loading…' : 'Load more',
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
