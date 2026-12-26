import '../../../core/config/app_config.dart';
import '../../../core/utils/formatters.dart';
import '../model/food_job.dart';

/// When a Food order must be picked up by: the restaurant's
/// `estimatedReadyAt` (its prep time) from the moment it is assigned, else
/// [AppConfig.pickupWindow] after the rider acknowledged it (orders confirmed
/// without a prep time).
class PickupClock {
  PickupClock._();

  /// Acknowledgements made on this device, used until the server timeline
  /// (the `accepted` entry) comes back with the real time.
  static final _acknowledgedLocally = <String, DateTime>{};

  static void markAcknowledged(String orderId) =>
      _acknowledgedLocally.putIfAbsent(orderId, DateTime.now);

  /// Null once the food is picked up, or when the start time is unknown.
  static DateTime? deadline(FoodJob job) {
    if (!job.isOpen) return null;
    if (job.stage != FoodStage.assigned && job.stage != FoodStage.accepted) {
      return null;
    }
    if (job.estimatedReadyAt != null) return job.estimatedReadyAt;
    if (job.stage == FoodStage.assigned) return null;
    final start =
        Formatters.toDate(job.acknowledgedAt) ?? _acknowledgedLocally[job.id];
    return start?.add(AppConfig.pickupWindow);
  }

  /// True when [deadline] is the restaurant's ready time.
  static bool fromKitchen(FoodJob job) => job.estimatedReadyAt != null;

  /// Length of the countdown, for its progress bar.
  static Duration window(FoodJob job) {
    final minutes = job.prepMinutes;
    if (fromKitchen(job) && minutes != null && minutes > 0) {
      return Duration(minutes: minutes);
    }
    return AppConfig.pickupWindow;
  }
}
