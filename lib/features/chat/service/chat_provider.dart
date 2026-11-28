import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_services.dart';
import '../../../core/network/api_client.dart';
import '../../../core/storage/pending_store.dart';
import '../../auth/service/auth_provider.dart';
import '../model/chat_message.dart';
import 'chat_services.dart';

@immutable
class ChatState {
  final List<ChatMessage> messages; // chronological, server + local pending
  final bool loading;
  final String? error;
  final dynamic olderCursor; // transport only
  final bool loadingOlder;
  final int unread;
  final int? adminReadAt;

  const ChatState({
    this.messages = const [],
    this.loading = true,
    this.error,
    this.olderCursor,
    this.loadingOlder = false,
    this.unread = 0,
    this.adminReadAt,
  });

  bool get hasOlder => olderCursor != null;

  ChatState copyWith({
    List<ChatMessage>? messages,
    bool? loading,
    String? Function()? error,
    dynamic Function()? olderCursor,
    bool? loadingOlder,
    int? unread,
    int? Function()? adminReadAt,
  }) => ChatState(
    messages: messages ?? this.messages,
    loading: loading ?? this.loading,
    error: error != null ? error() : this.error,
    olderCursor: olderCursor != null ? olderCursor() : this.olderCursor,
    loadingOlder: loadingOlder ?? this.loadingOlder,
    unread: unread ?? this.unread,
    adminReadAt: adminReadAt != null ? adminReadAt() : this.adminReadAt,
  );
}

/// One controller per conversation, kept alive for unread badges.
final chatProvider =
    NotifierProvider.family<ChatController, ChatState, ChatChannel>(
      ChatController.new,
    );

class ChatController extends Notifier<ChatState> {
  ChatController(this.channel);
  final ChatChannel channel;

  String get _uid => ref.read(riderUidProvider);
  FoodChatService get _food => ref.read(appServicesProvider).foodChat;
  TaxiChatService get _taxi => ref.read(appServicesProvider).taxiChat;
  String get _pendingPrefix => 'chat:${channel.name}:';
  String get _seenKey => 'chat.${channel.name}.seen';

  bool _inFlight = false;
  bool _opened = false;

  @override
  ChatState build() {
    ref.watch(riderUidProvider);
    final enabled = ref.watch(
      sessionProvider.select(
        (s) => channel == ChatChannel.food
            ? (s?.hasFood ?? false)
            : (s?.hasTransport ?? false),
      ),
    );
    _opened = false;
    if (!enabled) return const ChatState(loading: false);
    unawaited(_restorePending().then((_) => refresh()));
    return const ChatState();
  }

  // ─── Loading ────────────────────────────────────────────────

  Future<void> refresh() async {
    if (_inFlight) return;
    final uid = _uid;
    if (uid.isEmpty) return;
    _inFlight = true;
    try {
      final ChatPage page;
      if (channel == ChatChannel.taxi) {
        if (!_opened) {
          await _taxi.open(); // creates the thread when absent
          _opened = true;
        }
        page = await _taxi.messages(uid);
      } else {
        page = await _food.messages(uid);
      }
      if (!ref.mounted) return;
      final merged = _merge(
        page.messages,
        keepOlder: channel == ChatChannel.taxi,
      );
      final firstLoad = !state.messages.any(
        (m) => m.sendState == SendState.sent,
      );
      state = state.copyWith(
        messages: merged,
        loading: false,
        error: () => null,
        // Older-page cursor comes from the first load only; later refreshes
        // must not rewind pagination the rider already scrolled through.
        olderCursor: firstLoad ? () => page.nextCursor : null,
        unread: channel == ChatChannel.taxi
            ? page.unread ?? 0
            : await _foodUnread(merged),
        adminReadAt: () => page.adminReadAt,
      );
    } on ApiException catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(loading: false, error: () => e.message);
      if (e.isUnauthenticated) {
        unawaited(ref.read(authProvider.notifier).handleUnauthenticated());
      }
    } finally {
      _inFlight = false;
    }
  }

  Future<void> loadOlder() async {
    if (channel != ChatChannel.taxi || !state.hasOlder || state.loadingOlder) {
      return;
    }
    state = state.copyWith(loadingOlder: true);
    try {
      final page = await _taxi.messages(_uid, cursor: state.olderCursor);
      if (!ref.mounted) return;
      state = state.copyWith(
        messages: _merge(page.messages, keepOlder: true),
        olderCursor: () => page.nextCursor,
        loadingOlder: false,
      );
    } on ApiException catch (e) {
      if (ref.mounted) {
        state = state.copyWith(loadingOlder: false, error: () => e.message);
      }
    }
  }

  /// Merge by server ID, keep local pending items, sort chronologically.
  List<ChatMessage> _merge(
    List<ChatMessage> incoming, {
    required bool keepOlder,
  }) {
    final byId = <String, ChatMessage>{};
    if (keepOlder) {
      for (final m in state.messages) {
        if (m.sendState == SendState.sent) byId[m.id] = m;
      }
    }
    for (final m in incoming) {
      byId[m.id] = m;
    }
    final pending = state.messages.where((m) => m.sendState != SendState.sent);
    return [...byId.values, ...pending]
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }

  // ─── Read state ─────────────────────────────────────────────

  Future<int> _foodUnread(List<ChatMessage> messages) async {
    final seen = await RiderPrefs.getInt(_uid, _seenKey);
    return messages.where((m) => !m.mine && m.createdAt > seen).length;
  }

  /// Call after messages are rendered on screen. Uses the highest timestamp
  /// actually seen — never because a notification arrived.
  Future<void> markSeen() async {
    if (_marking) return;
    final visible = state.messages.where((m) => m.sendState == SendState.sent);
    if (visible.isEmpty) {
      if (state.unread != 0) state = state.copyWith(unread: 0);
      return;
    }
    // Highest timestamp on screen (own replies included, so the server can
    // clear the unread count when the rider's message is the latest).
    final through = visible.map((m) => m.createdAt).reduce(max);
    _marking = true;
    try {
      if (channel == ChatChannel.food) {
        await RiderPrefs.setInt(_uid, _seenKey, through);
      } else if (state.unread > 0) {
        await _taxi.read(min(through, DateTime.now().millisecondsSinceEpoch));
      }
      if (ref.mounted) state = state.copyWith(unread: 0);
    } on ApiException catch (e) {
      debugPrint('Chat read failed: $e');
    } finally {
      _marking = false;
    }
  }

  bool _marking = false;

  // ─── Sending ────────────────────────────────────────────────

  /// Pending payloads are persisted so an unconfirmed message survives a
  /// restart and is retried with the SAME request/message ID.
  Future<void> _restorePending() async {
    final saved = await PendingStore.withPrefix(_uid, _pendingPrefix);
    if (saved.isEmpty || !ref.mounted) return;
    final restored = [
      for (final p in saved.values)
        ChatMessage(
          id: p['requestId'] as String,
          requestId: p['requestId'] as String,
          mine: true,
          text: (p['text'] as String?) ?? '',
          createdAt:
              (p['_savedAt'] as int?) ?? DateTime.now().millisecondsSinceEpoch,
          imagePath: p['imagePath'] as String?,
          card: p['cardId'] == null
              ? null
              : ChatCard(
                  id: p['cardId'] as String,
                  kind: (p['cardKind'] as String?) ?? 'order',
                  reference: (p['cardRef'] as String?) ?? '',
                  title: (p['cardTitle'] as String?) ?? '',
                  subtitle: '',
                  status: '',
                ),
          file: p['attachmentId'] == null
              ? null
              : ChatFile(
                  id: p['attachmentId'] as String,
                  name: (p['fileName'] as String?) ?? 'Attachment',
                  contentType: (p['fileType'] as String?) ?? 'image/jpeg',
                ),
          replyTo: p['replyTo'] as String?,
          sendState: SendState.failed,
          error: 'Not sent — tap to retry',
        ),
    ];
    state = state.copyWith(messages: [...state.messages, ...restored]);
  }

  Future<void> send(ChatDraft draft) async {
    if (draft.isEmpty) return;
    final requestId = RiderApi.newId(
      channel == ChatChannel.food ? 'msg' : 'req',
    );
    final isImage =
        draft.imageBytes != null &&
        (draft.imageContentType ?? 'image/jpeg').startsWith('image/');
    final local = ChatMessage(
      id: requestId,
      requestId: requestId,
      mine: true,
      text: draft.text.trim(),
      createdAt: DateTime.now().millisecondsSinceEpoch,
      card: draft.card,
      localImage: isImage ? draft.imageBytes : null,
      file: draft.imageBytes != null && !isImage
          ? ChatFile(
              id: requestId,
              name: draft.imageName ?? 'Attachment',
              contentType: draft.imageContentType!,
              size: draft.imageBytes!.length,
            )
          : null,
      replyTo: draft.replyTo,
      sendState: SendState.sending,
    );
    state = state.copyWith(messages: [...state.messages, local]);
    if (draft.imageBytes != null) _bytes[requestId] = draft.imageBytes!;
    await _deliver(
      local,
      _drafts[requestId] = {
        'requestId': requestId,
        'text': draft.text.trim(),
        if (draft.card != null) ...{
          'cardId': draft.card!.id,
          'cardKind': draft.card!.kind,
          'cardRef': draft.card!.reference,
          'cardTitle': draft.card!.title,
        },
        'replyTo': ?draft.replyTo,
        if (draft.imageBytes != null) ...{
          'fileName': draft.imageName ?? 'photo.jpg',
          'fileType': draft.imageContentType ?? 'image/jpeg',
        },
      },
      draft.imageBytes,
    );
  }

  /// Retry with unchanged content and the original ID.
  Future<void> retry(ChatMessage m) async {
    final saved = await PendingStore.get(_uid, '$_pendingPrefix${m.requestId}');
    _replace(m.id, m.copyWith(sendState: SendState.sending));
    await _deliver(
      m,
      saved ??
          _drafts[m.requestId] ??
          {'requestId': m.requestId, 'text': m.text},
      _bytes[m.requestId] ?? m.localImage,
    );
  }

  /// Unsent payloads/bytes kept in memory until the upload step succeeds.
  final _drafts = <String, Map<String, dynamic>>{};
  final _bytes = <String, Uint8List>{};

  /// Rider explicitly gives up on an unconfirmed message.
  Future<void> cancel(ChatMessage m) async {
    await PendingStore.remove(_uid, '$_pendingPrefix${m.requestId}');
    _drafts.remove(m.requestId);
    _bytes.remove(m.requestId);
    state = state.copyWith(
      messages: state.messages.where((x) => x.id != m.id).toList(),
    );
  }

  Future<void> _deliver(
    ChatMessage local,
    Map<String, dynamic> payload,
    Uint8List? bytes,
  ) async {
    final uid = _uid;
    final key = '$_pendingPrefix${payload['requestId']}';
    try {
      // Upload once; the resulting path/ID is persisted before sending.
      if (bytes != null &&
          payload['imagePath'] == null &&
          payload['attachmentId'] == null) {
        if (channel == ChatChannel.food) {
          payload['imagePath'] = await _food.uploadImage(bytes);
        } else {
          final file = await _taxi.upload(
            name: payload['fileName'] as String? ?? 'photo.jpg',
            contentType: payload['fileType'] as String? ?? 'image/jpeg',
            bytes: bytes,
          );
          payload['attachmentId'] = file.id;
        }
      }
      await PendingStore.put(uid, key, payload);

      if (channel == ChatChannel.food) {
        await _food.send(
          messageId: payload['requestId'] as String,
          text: payload['text'] as String? ?? '',
          orderId: payload['cardId'] as String?,
          imagePath: payload['imagePath'] as String?,
        );
      } else {
        await _taxi.send(
          uid,
          requestId: payload['requestId'] as String,
          text: payload['text'] as String? ?? '',
          booking: payload['cardId'] == null
              ? null
              : {'id': payload['cardId'], 'service': payload['cardKind']},
          attachmentId: payload['attachmentId'] as String?,
          replyTo: payload['replyTo'] as String?,
        );
      }
      await PendingStore.remove(uid, key);
      _drafts.remove(payload['requestId']);
      _bytes.remove(payload['requestId']);
      if (!ref.mounted) return;
      state = state.copyWith(
        messages: state.messages.where((m) => m.id != local.id).toList(),
      );
      await refresh();
    } on ApiException catch (e) {
      if (!ref.mounted) return;
      // Expired upload / changed assignment: the rider must start over.
      final definitive = !e.isTransient;
      if (definitive) await PendingStore.remove(uid, key);
      _replace(
        local.id,
        local.copyWith(
          sendState: SendState.failed,
          error: definitive ? e.message : 'Not sent — tap to retry',
        ),
      );
    }
  }

  void _replace(String id, ChatMessage next) => state = state.copyWith(
    messages: [for (final m in state.messages) m.id == id ? next : m],
  );

  // ─── Transport-only message actions ────────────────────────

  Future<String?> edit(ChatMessage m, String text) async {
    try {
      await _taxi.edit(m.id, text.trim());
      await refresh();
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  Future<String?> delete(ChatMessage m) async {
    try {
      await _taxi.delete(m.id);
      await refresh();
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  /// Refreshes an expired Food signed photo URL from its private path.
  Future<String?> refreshImageUrl(ChatMessage m) async {
    if (m.imagePath == null) return null;
    try {
      final r = await _food.imageUrl(m.imagePath!);
      _replace(
        m.id,
        m.copyWith(imageUrl: r.url, imageUrlExpiresAt: r.expiresAt),
      );
      return r.url;
    } on ApiException {
      return null;
    }
  }
}

/// Unread across both conversations, for the Chat tab badge.
final totalUnreadProvider = Provider<int>((ref) {
  final session = ref.watch(sessionProvider);
  var total = 0;
  if (session?.hasFood ?? false) {
    total += ref.watch(chatProvider(ChatChannel.food).select((s) => s.unread));
  }
  if (session?.hasTransport ?? false) {
    total += ref.watch(chatProvider(ChatChannel.taxi).select((s) => s.unread));
  }
  return total;
});

/// In-memory cache of downloaded transport attachments (bytes are private;
/// never written as public URLs).
final attachmentBytesProvider =
    FutureProvider.family<
      ({Uint8List bytes, String contentType, String name}),
      String
    >(
      (ref, attachmentId) =>
          ref.read(appServicesProvider).taxiChat.download(attachmentId),
    );
