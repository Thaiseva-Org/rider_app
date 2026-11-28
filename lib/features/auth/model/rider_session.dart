import '../../transport/model/trip.dart';

/// Whether the signed-in login may use the Food rider module.
enum FoodAccess {
  /// `foodRole: foodRider` claim and an active `foodRiders` record.
  active,

  /// Claim present but the server rejected access (rider set inactive).
  disabled,

  /// Not a Food rider login (transport-only driver).
  none,
}

/// Everything the app knows about the signed-in rider.
///
/// One Firebase login can serve Food and Taxi/Van; each module is enabled
/// independently by its own backend (transport guide §3).
class RiderSession {
  final String uid;
  final String email;
  final String displayName;
  final FoodAccess food;
  final TransportProfile? transport;

  /// Transport access could not be checked (network) — retry later.
  final bool transportUnknown;

  const RiderSession({
    required this.uid,
    required this.email,
    required this.displayName,
    required this.food,
    required this.transport,
    this.transportUnknown = false,
  });

  bool get hasFood => food == FoodAccess.active;
  bool get hasTransport => transport?.usable == true;
  bool get hasTaxi =>
      hasTransport && transport!.services.contains(TripService.taxi);
  bool get hasVan =>
      hasTransport && transport!.services.contains(TripService.van);

  /// No module is usable → show the disabled/suspended account screen.
  bool get blocked => !hasFood && !hasTransport && !transportUnknown;

  /// Disabled module message for the blocked screen.
  bool get wasFoodRider => food != FoodAccess.none;

  String get name {
    if (displayName.trim().isNotEmpty) return displayName.trim();
    if (transport != null && transport!.name.isNotEmpty) return transport!.name;
    return email.split('@').first;
  }

  String get firstName => name.split(' ').first;

  RiderSession copyWith({
    FoodAccess? food,
    TransportProfile? Function()? transport,
    bool? transportUnknown,
  }) => RiderSession(
    uid: uid,
    email: email,
    displayName: displayName,
    food: food ?? this.food,
    transport: transport != null ? transport() : this.transport,
    transportUnknown: transportUnknown ?? this.transportUnknown,
  );
}
