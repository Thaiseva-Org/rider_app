import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Last successful server sync per module, for the "Synced 12s ago" chip.
@immutable
class SyncStatus {
  final DateTime? foodAt;
  final DateTime? transportAt;
  final String? foodError;
  final String? transportError;

  const SyncStatus({
    this.foodAt,
    this.transportAt,
    this.foodError,
    this.transportError,
  });

  DateTime? get lastAt {
    if (foodAt == null) return transportAt;
    if (transportAt == null) return foodAt;
    return foodAt!.isAfter(transportAt!) ? foodAt : transportAt;
  }

  String? get error => foodError ?? transportError;
}

final syncStatusProvider = NotifierProvider<SyncNotifier, SyncStatus>(
  SyncNotifier.new,
);

class SyncNotifier extends Notifier<SyncStatus> {
  @override
  SyncStatus build() => const SyncStatus();

  void foodOk() => state = SyncStatus(
    foodAt: DateTime.now(),
    transportAt: state.transportAt,
    transportError: state.transportError,
  );

  void foodFailed(String message) => state = SyncStatus(
    foodAt: state.foodAt,
    transportAt: state.transportAt,
    foodError: message,
    transportError: state.transportError,
  );

  void transportOk() => state = SyncStatus(
    foodAt: state.foodAt,
    transportAt: DateTime.now(),
    foodError: state.foodError,
  );

  void transportFailed(String message) => state = SyncStatus(
    foodAt: state.foodAt,
    transportAt: state.transportAt,
    foodError: state.foodError,
    transportError: message,
  );
}

/// Bumped by push notifications / app resume so list providers refetch.
final refreshTickProvider = NotifierProvider<RefreshTick, int>(RefreshTick.new);

class RefreshTick extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}
