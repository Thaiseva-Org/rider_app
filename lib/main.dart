import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app/app.dart';
import 'app/app_services.dart';
import 'features/notifications/service/notifications_service.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // Both rider callables verify App Check (Food enforces it by default).
  // Debug builds print a debug token — register it in Firebase Console →
  // App Check → Apps → Manage debug tokens. Tester APKs outside Google Play
  // can pass a registered token with --dart-define=APP_CHECK_DEBUG_TOKEN=…
  const debugToken = String.fromEnvironment('APP_CHECK_DEBUG_TOKEN');
  final useDebug = !kReleaseMode || debugToken.isNotEmpty;
  try {
    await FirebaseAppCheck.instance.activate(
      providerAndroid: useDebug
          ? AndroidDebugProvider(
              debugToken: debugToken.isEmpty ? null : debugToken,
            )
          : const AndroidPlayIntegrityProvider(),
      providerApple: useDebug
          ? AppleDebugProvider(
              debugToken: debugToken.isEmpty ? null : debugToken,
            )
          : const AppleDeviceCheckProvider(),
    );
  } catch (e) {
    debugPrint('App Check activation failed: $e');
  }

  try {
    await NotificationsService.initLocal();
  } catch (e) {
    debugPrint('Local notifications unavailable: $e');
  }
  try {
    await NotificationsService.initPush();
  } catch (e) {
    debugPrint('Push notifications unavailable: $e');
  }

  runApp(RiderApp(services: AppServices.firebase()));
}
