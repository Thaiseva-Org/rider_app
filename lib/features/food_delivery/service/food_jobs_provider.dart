import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_services.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/formatters.dart';
import '../../auth/service/auth_provider.dart';
import '../../home/service/sync_provider.dart';
import '../model/food_job.dart';
import 'food_service.dart';

final foodServiceProvider = Provider<FoodService>(
  (ref) => ref.watch(appServicesProvider).food,
);

/// All Food orders assigned to the signed-in rider (latest 100).
final foodJobsProvider = AsyncNotifierProvider<FoodJobsNotifier, List<FoodJob>>(
  FoodJobsNotifier.new,
);

class FoodJobsNotifier extends AsyncNotifier<List<FoodJob>> {
  FoodService get _service => ref.read(foodServiceProvider);
  bool _inFlight = false;

  @override
  Future<List<FoodJob>> build() async {
    ref.watch(riderUidProvider);
    final enabled = ref.watch(
      sessionProvider.select((s) => s?.hasFood ?? false),
    );
    if (!enabled) return const [];
    final cached = _service.freshCache;
    if (cached != null) {
      ref.read(syncStatusProvider.notifier).foodOk();
      return cached;
    }
    return _fetch();
  }

  Future<List<FoodJob>> _fetch() async {
    try {
      final jobs = await _service.fetchJobs();
      ref.read(syncStatusProvider.notifier).foodOk();
      return jobs;
    } on ApiException catch (e) {
      _handle(e);
      rethrow;
    }
  }

  void _handle(ApiException e) {
    ref.read(syncStatusProvider.notifier).foodFailed(e.message);
    if (e.isUnauthenticated) {
      unawaited(ref.read(authProvider.notifier).handleUnauthenticated());
    } else if (e.isPermissionDenied) {
      // `jobs` has no per-order checks, so this is "Rider access is
      // disabled." — Food only; transport stays usable.
      ref.read(authProvider.notifier).foodAccessLost();
    }
  }

  /// Background refresh that keeps the current list on screen.
  Future<void> refresh() async {
    if (_inFlight) return;
    if (!(ref.read(sessionProvider)?.hasFood ?? false)) return;
    _inFlight = true;
    try {
      final jobs = await _service.fetchJobs();
      ref.read(syncStatusProvider.notifier).foodOk();
      state = AsyncData(jobs);
    } on ApiException catch (e) {
      _handle(e);
      if (!state.hasValue) state = AsyncError(e, StackTrace.current);
    } finally {
      _inFlight = false;
    }
  }
}

final foodJobProvider = Provider.family<FoodJob?, String>((ref, id) {
  final jobs = ref.watch(foodJobsProvider).value ?? const [];
  for (final j in jobs) {
    if (j.id == id) return j;
  }
  return null;
});

/// Assignments waiting for Acknowledge / Unable to Take.
final newFoodAssignmentsProvider = Provider<List<FoodJob>>((ref) {
  final jobs = ref.watch(foodJobsProvider).value ?? const [];
  return jobs.where((j) => j.isNewAssignment).toList();
});

/// Every delivery the rider has acknowledged and not yet finished. A rider
/// may carry several orders at once.
final activeFoodJobsProvider = Provider<List<FoodJob>>((ref) {
  final jobs = ref.watch(foodJobsProvider).value ?? const [];
  return jobs.where((j) => j.isInProgress).toList();
});

final foodHistoryProvider = Provider<List<FoodJob>>((ref) {
  final jobs = ref.watch(foodJobsProvider).value ?? const [];
  return jobs.where((j) => j.isClosed).toList();
});

final deliveredTodayProvider = Provider<int>((ref) {
  final jobs = ref.watch(foodJobsProvider).value ?? const [];
  return jobs
      .where((j) => j.isDelivered && Formatters.isToday(j.lastActivityAt))
      .length;
});

/// COD cash summary derived from the rider's own jobs.
class CashSummary {
  final num collected;
  final num handedOver;
  final int collections;
  final int settledCount;
  const CashSummary(
    this.collected,
    this.handedOver,
    this.collections,
    this.settledCount,
  );
  num get outstanding => collected - handedOver;
  int get unsettledCount => collections - settledCount;
}

final foodCashSummaryProvider = Provider<CashSummary>((ref) {
  final jobs = ref.watch(foodJobsProvider).value ?? const [];
  num collected = 0, handed = 0;
  var count = 0, settled = 0;
  for (final j in jobs) {
    final c = j.codCollection;
    if (c == null) continue;
    count++;
    collected += c.amount;
    if (c.settled) {
      settled++;
      handed += c.amount;
    }
  }
  return CashSummary(collected, handed, count, settled);
});
