/// App-wide constants shared with the Food portal and Thaiseva Admin backends.
class AppConfig {
  AppConfig._();

  static const appName = 'Thaiseva Rider';

  // ─── Firebase callables ─────────────────────────────────────
  // Food: thaiseva-food-portal/functions (docs/RIDER_APP_INTEGRATION.md).
  static const foodRegion = 'asia-southeast1';
  static const foodRiderPortal = 'foodRiderPortal';

  // Taxi & Van: Thaiseva-Admin/functions (docs/RIDER_APP_TAXI_VAN_INTEGRATION.md).
  static const transportRegion = 'asia-east2';
  static const transportRiderPortal = 'transportRiderPortal';
  static const taxiRiderChat = 'taxiRiderChat';

  // ─── Refresh cadence ────────────────────────────────────────
  /// Jobs refresh while the app is in the foreground (push is only a hint).
  static const jobsPollInterval = Duration(seconds: 20);

  /// An open job screen refreshes faster so "Food ready" shows up quickly.
  static const activeJobPollInterval = Duration(seconds: 12);

  /// Chat refresh while a conversation is visible.
  static const chatPollInterval = Duration(seconds: 10);

  // ─── Upload limits (enforced by the backends) ───────────────
  /// Food `uploadImage` and legacy transport photos: JPEG/PNG ≤ 2 MB.
  static const maxPhotoBytes = 2 * 1024 * 1024;

  /// Transport chat `upload`: images, PDF, audio, video ≤ 8 MiB.
  static const maxChatFileBytes = 8 * 1024 * 1024;

  // ─── Support ────────────────────────────────────────────────
  static const supportEmail = 'thaiseva@gmail.com';
  static const supportPhone = '01723646378';

  // ─── Notifications ──────────────────────────────────────────
  static const notificationChannelId = 'rider_alerts';
  static const notificationChannelName = 'Delivery & trip alerts';

  /// Quick issue messages from the rider requirements (section 6).
  static const quickIssues = [
    'Food Not Ready',
    'Restaurant Closed',
    'Customer Unavailable',
    'Wrong Address',
    'COD Issue',
    'Delivery Delayed',
    'Need Assistance',
  ];

  /// Decline reasons offered on "Unable to Take Assignment".
  static const declineReasons = [
    'Too far from restaurant',
    'Vehicle problem',
    'Already on another delivery',
    'Personal emergency',
    'Ending my shift',
  ];
}
