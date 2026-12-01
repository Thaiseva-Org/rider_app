import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/maps/job_route_map.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/launchers.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/feedback_views.dart';
import '../../../core/widgets/slide_to_confirm.dart';
import '../../../core/widgets/status_pill.dart';
import '../../chat/model/chat_message.dart';
import '../../chat/screen/chat_screen.dart';
import '../model/trip.dart';
import '../service/transport_provider.dart';
import '../widget/trip_widgets.dart';

/// Fresh `jobDetails` drives which controls appear. Only the next permitted
/// stage is offered; stale versions refresh and require a new choice.
class TripDetailScreen extends ConsumerStatefulWidget {
  final String bookingId;
  const TripDetailScreen({super.key, required this.bookingId});

  @override
  ConsumerState<TripDetailScreen> createState() => _TripDetailScreenState();
}

class _TripDetailScreenState extends ConsumerState<TripDetailScreen> {
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(AppConfig.jobsPollInterval, (_) {
      if (ref.read(tripActionProvider(widget.bookingId)).busy == null) {
        ref.read(tripDetailProvider(widget.bookingId).notifier).refresh();
      }
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  TripActionController get _actions =>
      ref.read(tripActionProvider(widget.bookingId).notifier);

  void _toast(bool ok, String success) {
    if (!mounted) return;
    showAppSnack(
      context,
      ok
          ? success
          : (ref.read(tripActionProvider(widget.bookingId)).error ?? 'Failed'),
      error: !ok,
    );
  }

  Future<void> _advance(Trip trip) async {
    final label = trip.nextAction?.label ?? '';
    if (trip.nextAction?.action == 'completeTrip') {
      final ok = await confirmDialog(
        context,
        title: 'Finish this trip?',
        message: trip.canCollectCash
            ? 'Record the cash collection first — this trip has an authorised balance of ${Formatters.amount(trip.remainingBalance)}.'
            : 'Confirm the passenger has reached the destination.',
        confirmLabel: 'Finish trip',
        icon: Icons.flag_rounded,
      );
      if (!ok) return;
    }
    _toast(await _actions.advance(trip), '$label — confirmed.');
  }

  Future<void> _report(Trip trip) async {
    final reason = await showReasonSheet(
      context,
      title: 'Report trip issue',
      subtitle:
          'Sent to transport admin for review. The trip is not cancelled.',
      options: const [
        'Passenger not at pickup',
        'Passenger unreachable',
        'Wrong address',
        'Vehicle problem',
        'Traffic delay',
        'Payment issue',
      ],
      submitLabel: 'Send report',
      maxLength: 2000,
    );
    if (reason == null) return;
    _toast(
      await _actions.reportIssue(trip, reason),
      'Issue reported to transport admin.',
    );
  }

  Future<void> _collectCash(Trip trip) async {
    // Reload before confirming so the amount is the current authorised balance.
    await ref.read(tripDetailProvider(widget.bookingId).notifier).refresh();
    final fresh = ref.read(tripDetailProvider(widget.bookingId)).value;
    if (!mounted || fresh == null) return;
    if (!fresh.canCollectCash) {
      showAppSnack(
        context,
        'Cash collection is no longer available for this trip.',
        error: true,
      );
      return;
    }
    final ok = await confirmDialog(
      context,
      title: 'Collect ${Formatters.amount(fresh.remainingBalance)}?',
      message:
          'I acknowledge that I collected exactly ${Formatters.amount(fresh.remainingBalance)} in cash from the passenger.',
      confirmLabel: 'I collected it',
      icon: Icons.payments_rounded,
    );
    if (!ok) return;
    _toast(await _actions.collectCash(fresh), 'Cash collection recorded.');
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(tripDetailProvider(widget.bookingId));
    final actions = ref.watch(tripActionProvider(widget.bookingId));

    // Discard queued actions for an older assignment version.
    ref.listen(tripDetailProvider(widget.bookingId), (_, next) {
      final trip = next.value;
      if (trip != null) _actions.reconcile(trip);
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(
          async.value == null ? 'Trip' : 'Trip ${async.value!.shortId}',
        ),
        actions: [
          IconButton(
            tooltip: 'Taxi Rider Chat',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ChatScreen(
                  channel: ChatChannel.taxi,
                  attachTripId: widget.bookingId,
                ),
              ),
            ),
            icon: const Icon(Icons.chat_bubble_outline_rounded),
          ),
          if (async.value?.isActive ?? false)
            IconButton(
              tooltip: 'Report issue',
              onPressed: () => _report(async.value!),
              icon: const Icon(Icons.outlined_flag_rounded),
            ),
        ],
      ),
      body: async.when(
        loading: () =>
            const LoadingView(message: 'Loading latest trip details…'),
        error: (e, _) => ErrorView(
          error: e,
          onRetry: () => ref.invalidate(tripDetailProvider(widget.bookingId)),
        ),
        data: (trip) => RefreshIndicator(
          onRefresh: () =>
              ref.read(tripDetailProvider(widget.bookingId).notifier).refresh(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              _Header(trip: trip),
              const SizedBox(height: 14),
              if (trip.isActive) ...[
                JobRouteMap(
                  pickup: latLngFrom(trip.pickupRaw),
                  drop: latLngFrom(trip.destinationRaw),
                  phase: trip.stage == TripStage.tripStarted
                      ? RoutePhase.toDrop
                      : RoutePhase.toPickup,
                  pickupTitle: 'Pickup',
                  dropTitle: 'Drop-off',
                ),
                const SizedBox(height: 14),
              ],
              if (actions.error != null) ...[
                MessageBanner(actions.error!),
                const SizedBox(height: 14),
              ],
              if (actions.pending != null && actions.busy == null) ...[
                MessageBanner(
                  'An action wasn\'t confirmed by the server. Retry sends the same request safely.',
                  kind: MessageKind.warning,
                  title: 'Pending',
                  action: FilledButton.icon(
                    onPressed: () async =>
                        _toast(await _actions.retryPending(trip), 'Confirmed.'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 40),
                    ),
                    icon: const Icon(Icons.replay_rounded, size: 18),
                    label: const Text('Retry'),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              if (trip.isCancelled) ...[
                const MessageBanner(
                  'This booking was cancelled. Driver actions are no longer available.',
                  title: 'Cancelled',
                ),
                const SizedBox(height: 14),
              ],
              if (trip.issue != null) ...[
                MessageBanner(
                  trip.issue!.str('reason'),
                  kind: MessageKind.warning,
                  title:
                      'Issue reported ${Formatters.relative(trip.issue!['at'])}',
                  icon: Icons.flag_rounded,
                ),
                const SizedBox(height: 14),
              ],
              _RouteCard(trip: trip),
              const SizedBox(height: 14),
              _PassengerCard(trip: trip),
              const SizedBox(height: 14),
              _CashCard(
                trip: trip,
                busy: actions.busy,
                onCollect: () => _collectCash(trip),
              ),
              const SizedBox(height: 14),
              SectionCard(
                icon: Icons.route_rounded,
                title: 'Progress',
                tone: Tone.grey,
                children: [TripProgress(trip: trip)],
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: async.value?.nextAction == null
          ? null
          : SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: AppColors.borderSoft)),
                ),
                child: SlideToConfirm(
                  key: ValueKey(
                    '${async.value!.stage}-${async.value!.assignmentVersion}',
                  ),
                  label: async.value!.nextAction!.label,
                  icon: async.value!.nextAction!.icon,
                  enabled: actions.busy == null,
                  gradient: async.value!.nextAction!.action == 'completeTrip'
                      ? AppColors.onlineGradient
                      : AppColors.heroGradient,
                  onConfirm: () => _advance(async.value!),
                ),
              ),
            ),
    );
  }
}

class _Header extends StatelessWidget {
  final Trip trip;
  const _Header({required this.trip});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final badge = trip.badge;
    return AppCard(
      gradient: AppColors.heroGradient,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ServiceChip(service: trip.service),
              const SizedBox(width: 8),
              StatusPill(badge.label, tone: badge.tone, dense: true),
              const Spacer(),
              Text(
                'v${trip.assignmentVersion}',
                style: const TextStyle(color: Colors.white38, fontSize: 11),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            trip.scheduleLabel,
            style: theme.textTheme.headlineSmall?.copyWith(color: Colors.white),
          ),
          const SizedBox(height: 4),
          Text(
            'Booking ${trip.shortId} · ${trip.status}',
            style: const TextStyle(color: Colors.white70),
          ),
        ],
      ),
    );
  }
}

class _RouteCard extends StatelessWidget {
  final Trip trip;
  const _RouteCard({required this.trip});

  @override
  Widget build(BuildContext context) {
    final p = latLngOf(trip.pickupRaw);
    final d = latLngOf(trip.destinationRaw);
    return SectionCard(
      icon: Icons.map_rounded,
      title: 'Route',
      children: [
        RouteView(
          pickup: trip.pickup,
          destination: trip.destination,
          maxLines: 3,
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            ActionTile(
              icon: Icons.my_location_rounded,
              label: 'Navigate to pickup',
              onTap: () => Launchers.navigate(
                context,
                address: trip.pickup,
                lat: p?.lat,
                lng: p?.lng,
              ),
            ),
            const SizedBox(width: 10),
            ActionTile(
              icon: Icons.flag_rounded,
              label: 'Navigate to drop-off',
              tone: Tone.orange,
              onTap: () => Launchers.navigate(
                context,
                address: trip.destination,
                lat: d?.lat,
                lng: d?.lng,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PassengerCard extends StatelessWidget {
  final Trip trip;
  const _PassengerCard({required this.trip});

  @override
  Widget build(BuildContext context) => SectionCard(
    icon: Icons.person_rounded,
    title: 'Passenger & vehicle',
    tone: Tone.violet,
    children: [
      InfoRow(
        icon: Icons.badge_outlined,
        label: 'Passenger',
        value: trip.customerName,
        actions: [
          if (trip.customerPhone.isNotEmpty)
            RoundAction(
              icon: Icons.call_rounded,
              tooltip: 'Call passenger',
              tone: Tone.green,
              onPressed: () => Launchers.call(context, trip.customerPhone),
            ),
        ],
      ),
      if (trip.passengerCount != null)
        InfoRow(
          icon: Icons.groups_rounded,
          label: 'Passengers',
          value: '${trip.passengerCount}',
        ),
      if (trip.flightNumber.isNotEmpty)
        InfoRow(
          icon: Icons.flight_rounded,
          label: 'Flight',
          value: trip.flightNumber,
        ),
      InfoRow(
        icon: Icons.directions_car_rounded,
        label: 'Vehicle',
        value: trip.vehicleLabel,
      ),
      if (trip.notes.isNotEmpty)
        InfoRow(
          icon: Icons.sticky_note_2_outlined,
          label: 'Instructions',
          value: trip.notes,
          maxLines: 6,
        ),
    ],
  );
}

class _CashCard extends StatelessWidget {
  final Trip trip;
  final String? busy;
  final VoidCallback onCollect;
  const _CashCard({
    required this.trip,
    required this.busy,
    required this.onCollect,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cash = trip.cashCollection;
    return SectionCard(
      icon: Icons.payments_rounded,
      title: 'Payment',
      tone: Tone.orange,
      trailing: StatusPill(
        trip.paymentStatus,
        tone: trip.paymentStatus.toLowerCase() == 'verified'
            ? Tone.green
            : Tone.grey,
        dense: true,
      ),
      children: [
        if (cash != null) ...[
          Text('Cash collected', style: theme.textTheme.bodySmall),
          Text(
            Formatters.amount(cash.amount),
            style: theme.textTheme.headlineSmall?.copyWith(
              color: AppColors.success700,
            ),
          ),
          const SizedBox(height: 6),
          StatusPill(
            cash.settled
                ? 'Handed over to admin ${Formatters.friendly(cash.settledAt)}'
                : 'With you · hand over to transport admin',
            tone: cash.settled ? Tone.green : Tone.orange,
          ),
        ] else if (trip.cashCollectionAllowed && trip.remainingBalance > 0) ...[
          Text('Authorised cash to collect', style: theme.textTheme.bodySmall),
          Text(
            Formatters.amount(trip.remainingBalance),
            style: theme.textTheme.headlineMedium?.copyWith(
              color: AppColors.orange600,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: trip.canCollectCash && busy == null ? onCollect : null,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.orange600,
              ),
              icon: busy == 'collectCash'
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.price_check_rounded),
              label: const Text('Record cash collected'),
            ),
          ),
        ] else
          Text(
            'No cash collection is authorised for this trip. Do not collect payment unless transport admin tells you to.',
            style: theme.textTheme.bodySmall,
          ),
      ],
    );
  }
}
