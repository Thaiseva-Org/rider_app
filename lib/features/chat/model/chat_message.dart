import 'dart:typed_data';

import '../../../core/utils/formatters.dart';

/// The two separate rider ↔ admin conversations. Food and transport keep
/// their own APIs, data and unread state (transport guide §8).
enum ChatChannel {
  food('Food Support', 'Food delivery operations team'),
  taxi('Taxi Rider Chat', 'Taxi & Van operations team');

  final String title;
  final String subtitle;
  const ChatChannel(this.title, this.subtitle);
}

/// Order (Food) or trip (Taxi/Van) card attached to a message. Built by the
/// server from the assignment, never from client-supplied details.
class ChatCard {
  final String id;
  final String kind; // order | taxi | van
  final String reference;
  final String title;
  final String subtitle;
  final String status;

  const ChatCard({
    required this.id,
    required this.kind,
    required this.reference,
    required this.title,
    required this.subtitle,
    required this.status,
  });

  bool get isOrder => kind == 'order';

  /// Food `attachment` = `riderJob()` snapshot.
  factory ChatCard.fromFoodJob(Map<String, dynamic> m) => ChatCard(
    id: m.str('id'),
    kind: 'order',
    reference: Formatters.orderId(m.str('id')),
    title: m.str('restaurant', 'Order'),
    subtitle: m.str('location'),
    status: m.str('status'),
  );

  /// Transport `booking` = `transportBookingCard()`.
  factory ChatCard.fromBooking(Map<String, dynamic> m) => ChatCard(
    id: m.str('id'),
    kind: m.str('service', 'taxi'),
    reference: m.str('reference', m.str('id')),
    title: m.str('title'),
    subtitle: Formatters.friendly(m['date']),
    status: m.str('status'),
  );
}

/// File metadata (transport `upload` contract).
class ChatFile {
  final String id;
  final String name;
  final String contentType;
  final num? size;
  final String category; // media | documents

  const ChatFile({
    required this.id,
    required this.name,
    required this.contentType,
    this.size,
    this.category = 'media',
  });

  bool get isImage => contentType.startsWith('image/');
  bool get isVideo => contentType.startsWith('video/');
  bool get isAudio => contentType.startsWith('audio/');
  bool get isPdf => contentType == 'application/pdf';

  static ChatFile? fromMap(Map<String, dynamic>? m) => m == null
      ? null
      : ChatFile(
          id: m.str('id'),
          name: m.str('name', 'Attachment'),
          contentType: m.str('contentType', 'application/octet-stream'),
          size: m['size'] is num ? m['size'] as num : null,
          category: m.str('category', 'media'),
        );
}

enum SendState { sent, sending, failed }

class ChatMessage {
  final String id; // server id, or local request id while pending
  final bool mine;
  final String text;
  final int createdAt;
  final int? editedAt;
  final bool deleted;
  final bool isHeading;

  // Food photos: private path + 5-minute signed URL.
  final String? imagePath;
  final String? imageUrl;
  final int? imageUrlExpiresAt;

  // Transport files (images, PDF, audio, video).
  final ChatFile? file;

  final ChatCard? card;
  final String? replyTo;

  // Local-only send state.
  final SendState sendState;
  final String? requestId;
  final Uint8List? localImage;
  final String? error;

  const ChatMessage({
    required this.id,
    required this.mine,
    required this.text,
    required this.createdAt,
    this.editedAt,
    this.deleted = false,
    this.isHeading = false,
    this.imagePath,
    this.imageUrl,
    this.imageUrlExpiresAt,
    this.file,
    this.card,
    this.replyTo,
    this.sendState = SendState.sent,
    this.requestId,
    this.localImage,
    this.error,
  });

  bool get hasImage =>
      imagePath != null ||
      imageUrl != null ||
      localImage != null ||
      (file?.isImage ?? false);

  /// Transport allows editing own messages for one minute.
  bool canEdit(DateTime now) =>
      mine &&
      !deleted &&
      !isHeading &&
      sendState == SendState.sent &&
      now.millisecondsSinceEpoch - createdAt < 60000;

  String get preview {
    if (deleted) return 'Message deleted';
    if (text.isNotEmpty) return text;
    if (hasImage) return '📷 Photo';
    if (file != null) return '📎 ${file!.name}';
    if (card != null) {
      return card!.isOrder
          ? '🧾 Order ${card!.reference}'
          : '🚕 Trip ${card!.reference}';
    }
    return '';
  }

  ChatMessage copyWith({
    SendState? sendState,
    String? error,
    String? imageUrl,
    int? imageUrlExpiresAt,
  }) => ChatMessage(
    id: id,
    mine: mine,
    text: text,
    createdAt: createdAt,
    editedAt: editedAt,
    deleted: deleted,
    isHeading: isHeading,
    imagePath: imagePath,
    imageUrl: imageUrl ?? this.imageUrl,
    imageUrlExpiresAt: imageUrlExpiresAt ?? this.imageUrlExpiresAt,
    file: file,
    card: card,
    replyTo: replyTo,
    sendState: sendState ?? this.sendState,
    requestId: requestId,
    localImage: localImage,
    error: error,
  );

  /// `foodRiderPortal` `messages[]`.
  factory ChatMessage.fromFood(Map<String, dynamic> m, String uid) =>
      ChatMessage(
        id: m.str('id'),
        mine: m.str('senderUid') == uid || m.str('senderRole') == 'foodRider',
        text: m.str('text'),
        createdAt: Formatters.millis(m['createdAt']),
        imagePath: m['imagePath'] as String?,
        imageUrl: m['imageUrl'] as String?,
        imageUrlExpiresAt: m['imageUrlExpiresAt'] is num
            ? (m['imageUrlExpiresAt'] as num).toInt()
            : null,
        card: m.subOrNull('attachment') == null
            ? null
            : ChatCard.fromFoodJob(m.sub('attachment')),
      );

  /// `taxiRiderChat` `items[]` (current contract).
  factory ChatMessage.fromTaxi(
    Map<String, dynamic> m,
    String uid,
  ) => ChatMessage(
    id: m.str('id'),
    mine: m.str('senderId') == uid || m.str('senderRole') == 'transportDriver',
    text: m.str('text'),
    createdAt: Formatters.millis(m['createdAt']),
    editedAt: m['editedAt'] == null ? null : Formatters.millis(m['editedAt']),
    deleted: m.flag('deleted'),
    isHeading: m.str('type') == 'heading',
    file: ChatFile.fromMap(m.subOrNull('attachment')),
    card: m.subOrNull('booking') == null
        ? null
        : ChatCard.fromBooking(m.sub('booking')),
    replyTo: m['replyTo'] is String ? m['replyTo'] as String : null,
  );
}

/// What the composer is about to send.
class ChatDraft {
  final String text;
  final ChatCard? card;
  final Uint8List? imageBytes;
  final String? imageName;
  final String? imageContentType;
  final String? replyTo;

  const ChatDraft({
    this.text = '',
    this.card,
    this.imageBytes,
    this.imageName,
    this.imageContentType,
    this.replyTo,
  });

  bool get isEmpty => text.trim().isEmpty && card == null && imageBytes == null;
}
