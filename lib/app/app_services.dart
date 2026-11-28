import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/network/api_client.dart';
import '../features/auth/service/auth_service.dart';
import '../features/chat/service/chat_services.dart';
import '../features/food_delivery/service/food_service.dart';
import '../features/notifications/service/notifications_service.dart';
import '../features/transport/service/transport_service.dart';

/// Every feature service, created once at the app root so screens never
/// construct Firebase-backed services themselves (tests pass fakes here).
class AppServices {
  final AuthService auth;
  final FoodService food;
  final TransportService transport;
  final FoodChatService foodChat;
  final TaxiChatService taxiChat;
  final NotificationsService notifications;

  const AppServices({
    required this.auth,
    required this.food,
    required this.transport,
    required this.foodChat,
    required this.taxiChat,
    required this.notifications,
  });

  factory AppServices.firebase() {
    final api = RiderApi.instance;
    final food = FoodService(api: api);
    final transport = TransportService(api: api);
    return AppServices(
      auth: AuthService(food: food, transport: transport),
      food: food,
      transport: transport,
      foodChat: FoodChatService(api: api),
      taxiChat: TaxiChatService(api: api),
      notifications: NotificationsService(food: food, transport: transport),
    );
  }
}

/// Root dependency. [RiderApp] overrides it (fakes in tests).
final appServicesProvider = Provider<AppServices>(
  (ref) => throw UnimplementedError('appServicesProvider must be overridden'),
);
