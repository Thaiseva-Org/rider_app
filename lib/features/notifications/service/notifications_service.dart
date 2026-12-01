import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../../core/config/app_config.dart';
import '../../food_delivery/service/food_service.dart';
import '../../transport/service/transport_service.dart';
import '../model/push_event.dart';

/// FCM registration with both backends + foreground/background/tap handling.
///
/// * Food pushes: `rider_assignment`, `rider_assignment_changed`, `rider_chat`.
/// * Transport pushes: `transport_assignment`, `transport_assignment_changed`,
///   `transport_chat` (with `eventId`).
///
/// The system shows pushes while the app is backgrounded; in the foreground a
/// local notification is raised instead. Every event is deduplicated and only
/// triggers a refresh — never a trip or delivery action.
class NotificationsService {
  final FoodService _food;
  final TransportService _transport;
  final FirebaseMessaging? _injected;

  NotificationsService({
    required FoodService food,
    required TransportService transport,
    FirebaseMessaging? messaging,
  }) : _food = food, // ignore: prefer_initializing_formals
       _transport = transport, // ignore: prefer_initializing_formals
       _injected = messaging;

  late final FirebaseMessaging _messaging =
      _injected ?? FirebaseMessaging.instance;

  static final _events = StreamController<PushEvent>.broadcast();
  static PushEvent? _launchEvent;
  static final _seen = <String>[];
  static final _local = FlutterLocalNotificationsPlugin();

  static const _channel = AndroidNotificationChannel(
    AppConfig.notificationChannelId,
    AppConfig.notificationChannelName,
    description: 'New assignments, order changes and operations messages.',
    importance: Importance.high,
  );

  static const _newOrderChannel = AndroidNotificationChannel(
    AppConfig.newOrderChannelId,
    AppConfig.newOrderChannelName,
    description: 'Rings with the order chime when a job is assigned to you.',
    importance: Importance.max,
    sound: RawResourceAndroidNotificationSound(AppConfig.newOrderSoundAndroid),
  );

  static void _emit(PushEvent e) {
    // Taps always pass through (the rider wants to open it); background
    // refresh hints are deduplicated.
    if (!e.tapped) {
      if (_seen.contains(e.dedupKey)) return;
      _seen.add(e.dedupKey);
      if (_seen.length > 200) _seen.removeAt(0);
    }
    _events.add(e);
  }

  static PushEvent _fromPayload(String? payload, {bool tapped = true}) {
    try {
      return PushEvent.fromData(
        Map<String, dynamic>.from(jsonDecode(payload ?? '{}') as Map),
        tapped: tapped,
      );
    } catch (_) {
      return PushEvent(type: payload ?? '', tapped: tapped);
    }
  }

  /// Once at startup.
  static Future<void> initLocal() async {
    await _local.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (r) => _emit(_fromPayload(r.payload)),
    );
    final android = _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await android?.createNotificationChannel(_channel);
    await android?.createNotificationChannel(_newOrderChannel);
    final launch = await _local.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      _launchEvent = _fromPayload(launch!.notificationResponse?.payload);
    }
  }

  /// Once at startup, after Firebase is initialised.
  static Future<void> initPush() async {
    final messaging = FirebaseMessaging.instance;
    FirebaseMessaging.onMessage.listen(_onForeground);
    FirebaseMessaging.onMessageOpenedApp.listen(
      (m) => _emit(PushEvent.fromData(m.data, tapped: true)),
    );
    final initial = await messaging.getInitialMessage();
    if (initial != null) {
      _launchEvent = PushEvent.fromData(initial.data, tapped: true);
    }
    // The local notification covers the foreground on both platforms.
    await messaging.setForegroundNotificationPresentationOptions(
      alert: false,
      badge: true,
      sound: false,
    );
  }

  static Future<void> _onForeground(RemoteMessage m) async {
    final event = PushEvent.fromData(m.data);
    final fresh = !_seen.contains(event.dedupKey);
    _emit(event);
    if (!fresh) return;
    // In the foreground a new assignment opens the ringing pop-up instead.
    if (event.isNewAssignment) return;
    final n = m.notification;
    // A brand-new assignment rings with the order chime; changes and chat
    // keep the standard alert sound.
    final newOrder = event.isNewAssignment;
    final channel = newOrder ? _newOrderChannel : _channel;
    try {
      await _local.show(
        id: event.dedupKey.hashCode & 0x7fffffff,
        title: n?.title ?? _fallbackTitle(event),
        body: n?.body ?? 'Open the rider app to view the update.',
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            channel.id,
            channel.name,
            channelDescription: channel.description,
            importance: Importance.max,
            priority: Priority.high,
            icon: '@mipmap/ic_launcher',
            sound: channel.sound,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentSound: true,
            sound: newOrder ? AppConfig.newOrderSoundIos : null,
          ),
        ),
        payload: jsonEncode(event.toPayload()),
      );
    } catch (e) {
      debugPrint('Local notification failed: $e');
    }
  }

  static String _fallbackTitle(PushEvent e) {
    if (e.isChat) return 'New message from operations';
    if (e.isAssignmentChanged) return 'Assignment changed';
    return 'New assignment';
  }

  Stream<PushEvent> get events => _events.stream;

  PushEvent? takeLaunchEvent() {
    final e = _launchEvent;
    _launchEvent = null;
    return e;
  }

  // ─── Device registration ────────────────────────────────────

  String? _token;
  bool _foodRegistered = false;
  bool _transportRegistered = false;
  bool _wantFood = false;
  bool _wantTransport = false;
  StreamSubscription<String>? _refreshSub;

  /// Registers this device with each enabled backend. Safe to call again
  /// when service access changes.
  Future<void> startPush({required bool food, required bool transport}) async {
    try {
      final settings = await _messaging.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;
      if (Platform.isIOS && await _messaging.getAPNSToken() == null) {
        debugPrint('Push: no APNs token (simulator or APNs key missing)');
        return;
      }
      // Both backends send with FCM registration tokens (sendEachForMulticast),
      // so the token API is required rather than the FID-based register().
      // ignore: deprecated_member_use
      final token = await _messaging.getToken();
      if (token == null) return;
      _wantFood = food;
      _wantTransport = transport;
      await _register(token, food: food, transport: transport);
      // ignore: deprecated_member_use
      _refreshSub ??= _messaging.onTokenRefresh.listen((t) async {
        final old = _token;
        try {
          if (old != null && old != t) await _unregister(old);
          await _register(t, food: _wantFood, transport: _wantTransport);
        } catch (e) {
          debugPrint('Push token rotation failed: $e');
        }
      });
    } catch (e) {
      debugPrint('Push registration failed: $e');
    }
  }

  Future<void> _register(
    String token, {
    required bool food,
    required bool transport,
  }) async {
    final results = await Future.wait([
      if (food)
        _food.registerDevice(token).then((_) => true).catchError((Object e) {
          debugPrint('Food push register failed: $e');
          return false;
        }),
      if (transport)
        _transport.registerDevice(token).then((_) => true).catchError((
          Object e,
        ) {
          debugPrint('Transport push register failed: $e');
          return false;
        }),
    ]);
    _token = token;
    _foodRegistered = food && results.isNotEmpty && results.first;
    _transportRegistered = transport && results.last;
  }

  Future<void> _unregister(String token) async {
    await Future.wait([
      if (_foodRegistered)
        _food
            .unregisterDevice(token)
            .catchError((Object e) => debugPrint('Food unregister: $e')),
      if (_transportRegistered)
        _transport
            .unregisterDevice(token)
            .catchError((Object e) => debugPrint('Transport unregister: $e')),
    ]);
  }

  /// Before sign-out, while the login can still authenticate.
  Future<void> stopPush() async {
    unawaited(_refreshSub?.cancel());
    _refreshSub = null;
    final token = _token;
    _token = null;
    if (token != null) await _unregister(token);
    _foodRegistered = false;
    _transportRegistered = false;
    _wantFood = false;
    _wantTransport = false;
    try {
      // ignore: deprecated_member_use
      await _messaging.deleteToken(); // fresh token next sign-in
    } catch (_) {}
  }
}
