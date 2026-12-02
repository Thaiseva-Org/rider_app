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

  // ─── Pickup ─────────────────────────────────────────────────
  /// Time the rider has to collect a Food order once they acknowledge it.
  static const pickupWindow = Duration(minutes: 20);

  /// The pickup countdown turns amber when this little time is left.
  static const pickupWarning = Duration(minutes: 5);

  // ─── Upload limits (enforced by the backends) ───────────────
  /// Food `uploadImage` and legacy transport photos: JPEG/PNG ≤ 2 MB.
  static const maxPhotoBytes = 2 * 1024 * 1024;

  /// Transport chat `upload`: images, PDF, audio, video ≤ 8 MiB.
  static const maxChatFileBytes = 8 * 1024 * 1024;

  // ─── Support ────────────────────────────────────────────────
  static const supportEmail = 'thaiseva@gmail.com';
  static const supportPhone = '01723646378';

  // ─── Maps ───────────────────────────────────────────────────
  /// Google Maps key shared with the main Thaiseva app (also set in
  /// AndroidManifest.xml and Info.plist `GMSApiKey`). Used here for road
  /// routes (Routes API); without it the map draws straight lines.
  static const mapsApiKey = 'AIzaSyDwTBiBiGtJLrlbaiKzVN5BBCj8He1l5Zc';
  static const appPackageId = 'com.thaiseva.rider';

  // ─── Notifications ──────────────────────────────────────────
  static const notificationChannelId = 'rider_alerts';
  static const notificationChannelName = 'Delivery & trip alerts';

  /// New assignments ring with their own chime. Android fixes a channel's
  /// sound when it is created, so change the ID if the sound ever changes.
  /// The backends send new-assignment pushes on this channel too.
  static const newOrderChannelId = 'new_orders';
  static const newOrderChannelName = 'New orders';

  /// `android/app/src/main/res/raw/new_order.wav` and
  /// `ios/Runner/new_order.caf`.
  static const newOrderSoundAndroid = 'new_order';
  static const newOrderSoundIos = 'new_order.caf';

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
