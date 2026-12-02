import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_config.dart';
import '../core/theme/app_colors.dart';
import '../core/widgets/feedback_views.dart';
import '../features/auth/service/auth_provider.dart';
import '../features/chat/model/chat_message.dart';
import '../features/chat/screen/chat_hub_screen.dart';
import '../features/chat/screen/chat_screen.dart';
import '../features/chat/service/chat_provider.dart';
import '../features/food_delivery/screen/food_job_screen.dart';
import '../features/food_delivery/service/food_jobs_provider.dart';
import '../features/home/screen/home_screen.dart';
import '../features/home/service/sync_provider.dart';
import '../features/map/screen/orders_map_screen.dart';
import '../features/map/service/map_orders_provider.dart';
import '../features/notifications/model/push_event.dart';
import '../features/notifications/service/new_order_alerts_provider.dart';
import '../features/notifications/service/notifications_provider.dart';
import '../features/notifications/service/order_alarm.dart';
import '../features/notifications/widget/new_order_dialog.dart';
import '../features/profile/screen/profile_screen.dart';
import '../features/transport/screen/trip_detail_screen.dart';
import '../features/transport/screen/trips_screen.dart';
import '../features/transport/service/transport_provider.dart';
import '../features/transport/service/transport_service.dart';

enum ShellTab { home, map, chat, trips, profile }

/// Currently selected bottom tab (Home can jump to Trips / Chat).
final shellTabProvider = NotifierProvider<ShellTabNotifier, ShellTab>(
  ShellTabNotifier.new,
);

class ShellTabNotifier extends Notifier<ShellTab> {
  @override
  ShellTab build() => ShellTab.home;
  void select(ShellTab tab) => state = tab;
}

/// Signed-in shell: bottom navigation, foreground refresh loop, app-resume
/// refresh and push routing. Push is only a refresh hint — every screen
/// reloads canonical state before offering actions.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell>
    with WidgetsBindingObserver {
  StreamSubscription<PushEvent>? _pushSub;
  Timer? _poll;
  int _ticks = 0;
  bool _foreground = true;
  bool _alertOpen = false;
  late final OrderAlarm _alarm;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _alarm = ref.read(orderAlarmProvider);
    // New assignments ring and pop up until acknowledged or closed.
    ref.listenManual(
      pendingOrderAlertsProvider,
      (_, _) => _syncOrderAlerts(),
      fireImmediately: true,
    );
    final service = ref.read(notificationsServiceProvider);
    _pushSub = service.events.listen(_onPush);
    final launch = service.takeLaunchEvent();
    if (launch != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _onPush(launch));
    }
    _poll = Timer.periodic(AppConfig.jobsPollInterval, (_) => _pollOnce());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pushSub?.cancel();
    _poll?.cancel();
    unawaited(_alarm.stop());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) unawaited(_refreshAll(checkAccess: true));
    _syncOrderAlerts();
  }

  // ─── New-order pop-up ───────────────────────────────────────

  /// Rings while any new assignment is waiting and the app is in front
  /// (the system notification covers the background), and keeps one
  /// pop-up open for the oldest waiting assignment.
  void _syncOrderAlerts() {
    if (!mounted) return;
    final alerts = ref.read(pendingOrderAlertsProvider);
    if (alerts.isEmpty || !_foreground) {
      unawaited(_alarm.stop());
    } else {
      unawaited(_alarm.start());
    }
    if (alerts.isEmpty || _alertOpen) return;
    _alertOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _showNextAlert());
  }

  Future<void> _showNextAlert() async {
    final alerts = mounted
        ? ref.read(pendingOrderAlertsProvider)
        : const <NewOrderAlert>[];
    if (alerts.isEmpty) {
      _alertOpen = false;
      _syncOrderAlerts();
      return;
    }
    final acknowledged = await showNewOrderDialog(context, alerts.first);
    _alertOpen = false;
    if (!mounted) return;
    _syncOrderAlerts();
    if (acknowledged != null) _openAcknowledged(acknowledged);
  }

  void _openAcknowledged(NewOrderAlert alert) {
    final food = alert.food;
    final trip = alert.trip;
    showAppSnack(
      context,
      food != null
          ? 'Order acknowledged. Head to ${food.restaurant}.'
          : 'Trip acknowledged.',
    );
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => food != null
              ? FoodJobScreen(orderId: food.id)
              : TripDetailScreen(bookingId: trip!.id),
        ),
      ),
    );
  }

  void _pollOnce() {
    if (!_foreground) return;
    _ticks++;
    unawaited(ref.read(foodJobsProvider.notifier).refresh());
    if (ref.read(sessionProvider)?.hasTransport ?? false) {
      unawaited(ref.read(tripsProvider(TripFilter.active).notifier).refresh());
    }
    // Chat badges refresh less often than jobs.
    if (_ticks % 3 == 0) _refreshChats();
  }

  void _refreshChats() {
    final s = ref.read(sessionProvider);
    if (s?.hasFood ?? false) {
      unawaited(ref.read(chatProvider(ChatChannel.food).notifier).refresh());
    }
    if (s?.hasTransport ?? false) {
      unawaited(ref.read(chatProvider(ChatChannel.taxi).notifier).refresh());
    }
  }

  /// App resume: re-check service access, then reload everything.
  Future<void> _refreshAll({bool checkAccess = false}) async {
    if (checkAccess) {
      ref.read(foodServiceProvider).clearCache();
      await ref.read(authProvider.notifier).refreshAccess();
      if (!mounted) return;
    }
    unawaited(ref.read(foodJobsProvider.notifier).refresh());
    ref.read(refreshTickProvider.notifier).bump();
    _refreshChats();
  }

  Future<void> _onPush(PushEvent e) async {
    if (!mounted) return;
    // 1. Refresh the relevant data.
    if (e.isFoodAssignment) {
      await ref.read(foodJobsProvider.notifier).refresh();
    } else if (e.isTripAssignment) {
      ref.read(refreshTickProvider.notifier).bump();
      if (e.bookingId != null &&
          ref.read(tripDetailProvider(e.bookingId!).exists)) {
        unawaited(
          ref.read(tripDetailProvider(e.bookingId!).notifier).refresh(),
        );
      }
    } else if (e.isFoodChat) {
      unawaited(ref.read(chatProvider(ChatChannel.food).notifier).refresh());
    } else if (e.isTaxiChat) {
      unawaited(ref.read(chatProvider(ChatChannel.taxi).notifier).refresh());
    } else {
      await _refreshAll();
    }
    if (!e.tapped || !mounted) return;

    // 2. Navigate only after validating access against fresh data.
    final navigator = Navigator.of(context)..popUntil((r) => r.isFirst);
    final session = ref.read(sessionProvider);
    if (e.isFoodAssignment && e.orderId != null) {
      final job = ref.read(foodJobProvider(e.orderId!));
      if (job == null || job.isClosed) {
        showAppSnack(
          context,
          'Order ${e.orderId} is no longer assigned to you.',
        );
        ref.read(shellTabProvider.notifier).select(ShellTab.home);
        return;
      }
      unawaited(
        navigator.push(
          MaterialPageRoute(builder: (_) => FoodJobScreen(orderId: job.id)),
        ),
      );
    } else if (e.isTripAssignment &&
        e.bookingId != null &&
        (session?.hasTransport ?? false)) {
      if (e.isAssignmentChanged) {
        ref.read(shellTabProvider.notifier).select(ShellTab.trips);
        return;
      }
      unawaited(
        navigator.push(
          MaterialPageRoute(
            builder: (_) => TripDetailScreen(bookingId: e.bookingId!),
          ),
        ),
      );
    } else if (e.isFoodChat && (session?.hasFood ?? false)) {
      unawaited(
        navigator.push(
          MaterialPageRoute(
            builder: (_) => const ChatScreen(channel: ChatChannel.food),
          ),
        ),
      );
    } else if (e.isTaxiChat && (session?.hasTransport ?? false)) {
      unawaited(
        navigator.push(
          MaterialPageRoute(
            builder: (_) => const ChatScreen(channel: ChatChannel.taxi),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasTransport = ref.watch(
      sessionProvider.select((s) => s?.hasTransport ?? false),
    );
    final unread = ref.watch(totalUnreadProvider);
    final activeOrders = ref.watch(mapOrdersProvider).length;
    final newTrips = hasTransport
        ? ref.watch(newTripAssignmentsProvider).length
        : 0;
    var tab = ref.watch(shellTabProvider);
    if (tab == ShellTab.trips && !hasTransport) tab = ShellTab.home;

    final tabs = [
      ShellTab.home,
      ShellTab.map,
      ShellTab.chat,
      if (hasTransport) ShellTab.trips,
      ShellTab.profile,
    ];

    Widget screenFor(ShellTab t) => switch (t) {
      ShellTab.home => const HomeScreen(),
      ShellTab.trips => const TripsScreen(),
      ShellTab.chat => const ChatHubScreen(),
      ShellTab.map => const OrdersMapScreen(),
      ShellTab.profile => const ProfileScreen(),
    };

    NavigationDestination destination(ShellTab t) {
      final (label, icon, selected, badge) = switch (t) {
        ShellTab.home => ('Home', Icons.home_outlined, Icons.home_rounded, 0),
        ShellTab.trips => (
          'Trips',
          Icons.local_taxi_outlined,
          Icons.local_taxi_rounded,
          newTrips,
        ),
        ShellTab.chat => (
          'Chat',
          Icons.chat_bubble_outline_rounded,
          Icons.chat_bubble_rounded,
          unread,
        ),
        ShellTab.map => (
          'Map',
          Icons.map_outlined,
          Icons.map_rounded,
          activeOrders,
        ),
        ShellTab.profile => (
          'Profile',
          Icons.person_outline_rounded,
          Icons.person_rounded,
          0,
        ),
      };
      Widget badged(IconData i) => Badge(
        isLabelVisible: badge > 0,
        backgroundColor: AppColors.orange500,
        textColor: AppColors.navy950,
        label: Text(badge > 99 ? '99+' : '$badge'),
        child: Icon(i),
      );
      return NavigationDestination(
        label: label,
        icon: badged(icon),
        selectedIcon: badged(selected),
      );
    }

    return Scaffold(
      body: IndexedStack(
        index: tabs.indexOf(tab),
        children: [for (final t in tabs) screenFor(t)],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.borderSoft)),
        ),
        child: NavigationBar(
          selectedIndex: tabs.indexOf(tab),
          onDestinationSelected: (i) =>
              ref.read(shellTabProvider.notifier).select(tabs[i]),
          destinations: [for (final t in tabs) destination(t)],
        ),
      ),
    );
  }
}
