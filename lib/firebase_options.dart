// ignore_for_file: type=lint
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Firebase project `gothai-ffea1` (shared by Food, Admin and Website).
///
/// Android: registered rider app `com.thaiseva.rider` (matches
/// android/app/google-services.json).
///
/// ⚠️ iOS still uses the Partner app's registration. Register an iOS app with
/// bundle ID `com.thaiseva.rider`, add its GoogleService-Info.plist to
/// ios/Runner and update [ios] below (or run `flutterfire configure`).
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      throw UnsupportedError('The rider app supports Android and iOS only.');
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      default:
        throw UnsupportedError('The rider app supports Android and iOS only.');
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyCvRdBxctqIp_vBIM8Q-v3EwIKXe_M6OUA',
    appId: '1:46959975552:android:10515db81d04db61dc9a65',
    messagingSenderId: '46959975552',
    projectId: 'gothai-ffea1',
    storageBucket: 'gothai-ffea1.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyCuP1ZwVCgYFHgYzGwuRp-tVPU6od0VY6w',
    appId: '1:46959975552:ios:b03c8f6bda9cca0cdc9a65',
    messagingSenderId: '46959975552',
    projectId: 'gothai-ffea1',
    storageBucket: 'gothai-ffea1.firebasestorage.app',
    iosBundleId: 'com.thaiseva.rider',
  );
}
