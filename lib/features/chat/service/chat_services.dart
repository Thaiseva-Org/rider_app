import 'dart:convert';
import 'dart:typed_data';

import '../../../core/network/api_client.dart';
import '../../../core/utils/formatters.dart';
import '../model/chat_message.dart';

class ChatPage {
  final List<ChatMessage> messages;
  final dynamic nextCursor; // opaque; passed back unchanged
  final int? unread;
  final int? adminReadAt;
  const ChatPage(
    this.messages, {
    this.nextCursor,
    this.unread,
    this.adminReadAt,
  });
}

/// Rider ↔ Food admin chat on `foodRiderPortal` (latest 60 messages, no
/// pagination or read receipts on this backend).
class FoodChatService {
  final RiderApi _api;
  FoodChatService({RiderApi? api}) : _api = api ?? RiderApi.instance;

  Future<ChatPage> messages(String uid) async {
    final data = await _api.food.call('messages');
    return ChatPage([
      for (final m in data.maps('messages')) ChatMessage.fromFood(m, uid),
    ]);
  }

  /// Chat photos are uploaded without `orderId`.
  Future<String> uploadImage(Uint8List bytes) async {
    final data = await _api.food.call('uploadImage', {
      'base64': base64Encode(bytes),
    });
    return data.str('path');
  }

  /// [messageId] must stay the same for every retry of this message.
  Future<String> send({
    required String messageId,
    String text = '',
    String? orderId,
    String? imagePath,
  }) async {
    final data = await _api.food.call('sendMessage', {
      'messageId': messageId,
      'text': text,
      'orderId': ?orderId,
      'imagePath': ?imagePath,
    });
    return data.str('messageId');
  }

  Future<({String url, int expiresAt})> imageUrl(String path) async {
    final data = await _api.food.call('imageUrl', {'path': path});
    return (url: data.str('url'), expiresAt: data.integer('expiresAt'));
  }
}

/// Taxi Rider Chat on `taxiRiderChat` (current `items` contract).
class TaxiChatService {
  final RiderApi _api;
  TaxiChatService({RiderApi? api}) : _api = api ?? RiderApi.instance;

  Callable get _chat => _api.taxiChat;

  Future<Map<String, dynamic>> open() async =>
      (await _chat.call('open')).sub('conversation');

  Future<ChatPage> messages(String uid, {dynamic cursor}) async {
    final data = await _chat.call('messages', {'cursor': ?cursor});
    final conversation = data.sub('conversation');
    return ChatPage(
      [for (final m in data.maps('items')) ChatMessage.fromTaxi(m, uid)],
      nextCursor: data['nextCursor'],
      unread: conversation.integer('driverUnread'),
      adminReadAt: conversation['adminReadAt'] == null
          ? null
          : Formatters.millis(conversation['adminReadAt']),
    );
  }

  Future<ChatMessage> send(
    String uid, {
    required String requestId,
    String text = '',
    Map<String, dynamic>? booking,
    String? attachmentId,
    String? replyTo,
  }) async {
    final data = await _chat.call('send', {
      'requestId': requestId,
      'text': text,
      'booking': ?booking,
      'attachmentId': ?attachmentId,
      'replyTo': ?replyTo,
    });
    return ChatMessage.fromTaxi(data.sub('message'), uid);
  }

  /// Raw base64 (no data-URL prefix), ≤ 8 MiB.
  Future<ChatFile> upload({
    required String name,
    required String contentType,
    required Uint8List bytes,
  }) async {
    final data = await _chat.call('upload', {
      'name': name,
      'contentType': contentType,
      'contentBase64': base64Encode(bytes),
    });
    return ChatFile.fromMap(data.sub('attachment'))!;
  }

  Future<({Uint8List bytes, String contentType, String name})> download(
    String attachmentId,
  ) async {
    final data = await _chat.call('download', {'attachmentId': attachmentId});
    return (
      bytes: base64Decode(data.str('contentBase64')),
      contentType: data.str('contentType'),
      name: data.str('name', 'attachment'),
    );
  }

  /// Highest timestamp actually seen — never because a push arrived.
  Future<void> read(int through) => _chat.call('read', {'through': through});

  Future<void> edit(String messageId, String text) =>
      _chat.call('edit', {'messageId': messageId, 'text': text});

  Future<void> delete(String messageId) =>
      _chat.call('delete', {'messageId': messageId});

  /// Assigned bookings for the `/` picker.
  Future<({List<ChatCard> items, String? nextCursor})> bookings(
    String service, {
    String? cursor,
  }) async {
    final data = await _chat.call('bookings', {
      'service': service,
      'cursor': ?cursor,
    });
    return (
      items: [for (final b in data.maps('items')) ChatCard.fromBooking(b)],
      nextCursor: data['nextCursor'] as String?,
    );
  }

  /// Fresh, restricted booking details for an attached card.
  Future<Map<String, dynamic>> booking(String id, String service) async =>
      (await _chat.call('booking', {
        'booking': {'id': id, 'service': service},
      })).sub('booking');
}
