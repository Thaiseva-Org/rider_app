/// A push or local-notification signal. Push is only a refresh hint: the
/// app always reloads canonical state before acting (both rider guides).
class PushEvent {
  final String type;
  final String? orderId; // Food
  final String? bookingId; // Taxi / Van
  final String? messageId;
  final String? eventId;
  final bool tapped;

  const PushEvent({
    required this.type,
    this.orderId,
    this.bookingId,
    this.messageId,
    this.eventId,
    this.tapped = false,
  });

  factory PushEvent.fromData(
    Map<String, dynamic> data, {
    bool tapped = false,
  }) => PushEvent(
    type: '${data['type'] ?? ''}',
    orderId: data['orderId']?.toString(),
    bookingId: data['bookingId']?.toString(),
    messageId: data['messageId']?.toString(),
    eventId: data['eventId']?.toString(),
    tapped: tapped,
  );

  Map<String, String> toPayload() => {
    'type': type,
    'orderId': ?orderId,
    'bookingId': ?bookingId,
    'messageId': ?messageId,
    'eventId': ?eventId,
  };

  /// Dedup key: transport sends `eventId`; Food dedups by order/message ID.
  String get dedupKey =>
      eventId ?? '$type:${orderId ?? bookingId ?? ''}:${messageId ?? ''}';

  /// Also `rider_prep_time`: the restaurant changed when the food is ready.
  bool get isFoodAssignment =>
      type == 'rider_assignment' ||
      type == 'rider_assignment_changed' ||
      type == 'rider_prep_time';
  bool get isFoodChat => type == 'rider_chat';
  bool get isTripAssignment =>
      type == 'transport_assignment' || type == 'transport_assignment_changed';
  bool get isTaxiChat => type == 'transport_chat';
  bool get isChat => isFoodChat || isTaxiChat;
  bool get isAssignmentChanged => type.endsWith('_assignment_changed');

  /// A job just assigned to this rider (not a change or cancellation).
  bool get isNewAssignment =>
      type == 'rider_assignment' || type == 'transport_assignment';
}
