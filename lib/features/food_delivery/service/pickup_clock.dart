import '../../../core/config/app_config.dart';
import '../../../core/utils/formatters.dart';
import '../model/food_job.dart';

/// When an acknowledged Food order must be picked up by:
/// [AppConfig.pickupWindow] after the rider acknowledged it.
class PickupClock {
  PickupClock._();

  /// Acknowledgements made on this device, used until the server timeline
  /// (the `accepted` entry) comes back with the real time.
  static final _acknowledgedLocally = <String, DateTime>{};

  static void markAcknowledged(String orderId) =>
      _acknowledgedLocally.putIfAbsent(orderId, DateTime.now);

  /// Null once the food is picked up, or when the start time is unknown.
  static DateTime? deadline(FoodJob job) {
    if (!job.isOpen || job.stage != FoodStage.accepted) return null;
    final start =
        Formatters.toDate(job.acknowledgedAt) ?? _acknowledgedLocally[job.id];
    return start?.add(AppConfig.pickupWindow);
  }
}
