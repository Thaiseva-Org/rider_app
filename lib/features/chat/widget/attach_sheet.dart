import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_services.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/feedback_views.dart';
import '../../auth/service/auth_provider.dart';
import '../../food_delivery/service/food_jobs_provider.dart';
import '../model/chat_message.dart';

/// `/` picker: only this rider's assigned orders (Food) or trips (Taxi/Van).
Future<ChatCard?> showAttachSheet(BuildContext context, ChatChannel channel) =>
    showModalBottomSheet<ChatCard>(
      context: context,
      isScrollControlled: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        maxChildSize: 0.92,
        builder: (context, scroll) => channel == ChatChannel.food
            ? _FoodOrders(scroll: scroll)
            : _TransportBookings(scroll: scroll),
      ),
    );

class _Header extends StatelessWidget {
  final String title;
  const _Header(this.title);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 2),
        Text(
          'Operations will see a verified card built from your assignment.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ),
  );
}

class _FoodOrders extends ConsumerWidget {
  final ScrollController scroll;
  const _FoodOrders({required this.scroll});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jobs = ref.watch(foodJobsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Header('Attach an order'),
        Expanded(
          child: jobs.when(
            loading: () => const LoadingView(),
            error: (e, _) => ErrorView(
              error: e,
              onRetry: () => ref.read(foodJobsProvider.notifier).refresh(),
            ),
            data: (list) => list.isEmpty
                ? const EmptyState(
                    icon: Icons.receipt_long_rounded,
                    title: 'No assigned orders',
                  )
                : ListView.builder(
                    controller: scroll,
                    itemCount: list.length,
                    itemBuilder: (context, i) {
                      final j = list[i];
                      return ListTile(
                        leading: const CircleAvatar(
                          backgroundColor: AppColors.orange100,
                          child: Icon(
                            Icons.receipt_long_rounded,
                            color: AppColors.orange600,
                          ),
                        ),
                        title: Text(
                          '#${j.shortId} · ${j.restaurant}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${j.status} · ${Formatters.friendly(j.lastActivityAt)}',
                        ),
                        onTap: () => Navigator.pop(
                          context,
                          ChatCard(
                            id: j.id,
                            kind: 'order',
                            reference: j.shortId,
                            title: j.restaurant,
                            subtitle: j.deliveryAddress,
                            status: j.status,
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

class _TransportBookings extends ConsumerStatefulWidget {
  final ScrollController scroll;
  const _TransportBookings({required this.scroll});

  @override
  ConsumerState<_TransportBookings> createState() => _TransportBookingsState();
}

class _TransportBookingsState extends ConsumerState<_TransportBookings> {
  late String _service = (ref.read(sessionProvider)?.hasTaxi ?? true)
      ? 'taxi'
      : 'van';
  final _items = <ChatCard>[];
  String? _cursor;
  bool _loading = false;
  bool _done = false;
  String? _error;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
      if (reset) {
        _items.clear();
        _cursor = null;
        _done = false;
      }
    });
    try {
      final page = await ref
          .read(appServicesProvider)
          .taxiChat
          .bookings(_service, cursor: _cursor);
      if (!mounted) return;
      setState(() {
        for (final b in page.items) {
          if (!_items.any((x) => x.id == b.id)) _items.add(b);
        }
        _cursor = page.nextCursor;
        _done = page.nextCursor == null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final q = _query.toLowerCase();
    final visible = q.isEmpty
        ? _items
        : _items
              .where(
                (b) => '${b.reference} ${b.title} ${b.subtitle}'
                    .toLowerCase()
                    .contains(q),
              )
              .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Header('Attach a trip'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              for (final s in ['taxi', 'van'])
                if ((s == 'taxi' && (session?.hasTaxi ?? false)) ||
                    (s == 'van' && (session?.hasVan ?? false)))
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(s == 'taxi' ? 'Taxi' : 'Van'),
                      selected: _service == s,
                      onSelected: (_) {
                        setState(() => _service = s);
                        _load(reset: true);
                      },
                    ),
                  ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: TextField(
            onChanged: (v) => setState(() => _query = v),
            decoration: const InputDecoration(
              hintText: 'Search reference, route or date',
              prefixIcon: Icon(Icons.search_rounded),
              isDense: true,
            ),
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: MessageBanner(_error!),
          ),
        Expanded(
          child: ListView(
            controller: widget.scroll,
            children: [
              for (final b in visible)
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: AppColors.navy50,
                    child: Icon(
                      b.kind == 'van'
                          ? Icons.airport_shuttle_rounded
                          : Icons.local_taxi_rounded,
                      color: AppColors.navy800,
                    ),
                  ),
                  title: Text(
                    b.reference,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${b.title}\n${b.subtitle} · ${b.status}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  isThreeLine: true,
                  onTap: () => Navigator.pop(context, b),
                ),
              if (visible.isEmpty && !_loading && _done)
                const EmptyState(
                  icon: Icons.local_taxi_rounded,
                  title: 'No assigned trips',
                  compact: true,
                ),
              if (!_done)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Center(
                    child: _loading
                        ? const CircularProgressIndicator()
                        : OutlinedButton(
                            onPressed: _load,
                            child: const Text('Load more'),
                          ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
