import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_services.dart';
import '../../auth/service/auth_provider.dart';
import 'notifications_service.dart';

final notificationsServiceProvider = Provider<NotificationsService>(
  (ref) => ref.watch(appServicesProvider).notifications,
);

/// Registers FCM with each backend the signed-in rider can use. Re-runs when
/// the account or its service access changes. `AuthNotifier.signOut`
/// unregisters before signing out.
final pushRegistrationProvider = Provider<void>((ref) {
  final key = ref.watch(
    authProvider.select((s) {
      final session = s.session;
      if (session == null || s.status != AuthStatus.signedIn) return null;
      return (
        uid: session.uid,
        food: session.hasFood,
        transport: session.hasTransport,
      );
    }),
  );
  if (key == null) return;
  unawaited(
    ref
        .read(notificationsServiceProvider)
        .startPush(food: key.food, transport: key.transport),
  );
});
