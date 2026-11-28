import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_services.dart';
import '../../../core/config/app_config.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/photo_picker.dart';
import '../../../core/widgets/feedback_views.dart';
import '../../food_delivery/screen/food_job_screen.dart';
import '../../food_delivery/service/food_jobs_provider.dart';
import '../../transport/screen/trip_detail_screen.dart';
import '../model/chat_message.dart';
import '../service/chat_provider.dart';
import '../widget/attach_sheet.dart';
import '../widget/message_bubble.dart';

/// Rider ↔ operations conversation. [attachOrderId] / [attachTripId]
/// pre-attach the job the rider opened chat from.
class ChatScreen extends ConsumerStatefulWidget {
  final ChatChannel channel;
  final String? attachOrderId;
  final String? attachTripId;

  const ChatScreen({
    super.key,
    required this.channel,
    this.attachOrderId,
    this.attachTripId,
  });

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  Timer? _poll;
  ChatCard? _card;
  Uint8List? _image;
  String? _imageName;
  String? _imageType;
  ChatMessage? _replyTo;
  ChatMessage? _editing;
  int _lastCount = 0;

  ChatController get _chat => ref.read(chatProvider(widget.channel).notifier);
  bool get _isTaxi => widget.channel == ChatChannel.taxi;

  @override
  void initState() {
    super.initState();
    _prefillCard();
    unawaited(_chat.refresh());
    _poll = Timer.periodic(AppConfig.chatPollInterval, (_) => _chat.refresh());
    _scroll.addListener(() {
      // Reversed list: max extent = oldest messages.
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 200) {
        _chat.loadOlder();
      }
    });
  }

  void _prefillCard() {
    if (widget.attachOrderId != null) {
      final job = ref.read(foodJobProvider(widget.attachOrderId!));
      if (job != null) {
        _card = ChatCard(
          id: job.id,
          kind: 'order',
          reference: job.shortId,
          title: job.restaurant,
          subtitle: '',
          status: job.status,
        );
      }
    }
    if (widget.attachTripId != null) {
      _card = ChatCard(
        id: widget.attachTripId!,
        kind: 'taxi',
        reference: Formatters.orderId(widget.attachTripId),
        title: 'This trip',
        subtitle: '',
        status: '',
      );
      // Resolve the service so the backend can verify it.
      unawaited(_resolveTripService(widget.attachTripId!));
    }
  }

  Future<void> _resolveTripService(String id) async {
    try {
      final trip = await ref.read(appServicesProvider).transport.jobDetails(id);
      if (mounted && _card?.id == id) {
        setState(
          () => _card = ChatCard(
            id: id,
            kind: trip.service.wire,
            reference: trip.shortId,
            title: '${trip.pickup} → ${trip.destination}',
            subtitle: trip.scheduleLabel,
            status: trip.status,
          ),
        );
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _poll?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ─── Composer ───────────────────────────────────────────────

  void _onChanged(String v) {
    // "/" at the start or after a space opens the assignment picker.
    if (v.endsWith('/') && (v.length == 1 || v[v.length - 2] == ' ')) {
      _text.text = v.substring(0, v.length - 1);
      _text.selection = TextSelection.collapsed(offset: _text.text.length);
      _pickCard();
    }
    setState(() {});
  }

  Future<void> _pickCard() async {
    final card = await showAttachSheet(context, widget.channel);
    if (card != null && mounted) setState(() => _card = card);
  }

  Future<void> _pickPhoto() async {
    try {
      final photo = await PhotoPicker.pick(context, title: 'Send a photo');
      if (photo != null && mounted) {
        setState(() {
          _image = photo.bytes;
          _imageName = photo.name;
          _imageType = photo.contentType;
        });
      }
    } catch (e) {
      if (mounted) showAppSnack(context, e.toString(), error: true);
    }
  }

  /// Transport only: PDF, audio, video (≤ 8 MiB).
  Future<void> _pickFile() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'mp4', 'webm', 'mp3', 'ogg', 'm4a'],
      );
      if (files.isEmpty) return;
      final f = files.first;
      final bytes = await f.xFile.readAsBytes();
      if (bytes.length > AppConfig.maxChatFileBytes) {
        if (mounted) {
          showAppSnack(context, 'Files must be 8 MB or smaller.', error: true);
        }
        return;
      }
      final ext = (f.extension ?? '').toLowerCase();
      final type = switch (ext) {
        'pdf' => 'application/pdf',
        'mp4' => 'video/mp4',
        'webm' => 'video/webm',
        'mp3' => 'audio/mpeg',
        'ogg' => 'audio/ogg',
        'm4a' => 'audio/mp4',
        _ => 'application/octet-stream',
      };
      setState(() {
        _image = bytes;
        _imageName = f.name;
        _imageType = type;
      });
    } catch (e) {
      if (mounted) {
        showAppSnack(context, 'Could not attach file: $e', error: true);
      }
    }
  }

  Future<void> _send([String? quick]) async {
    if (_editing != null) return _saveEdit();
    final draft = ChatDraft(
      text: quick ?? _text.text,
      card: _card,
      imageBytes: _image,
      imageName: _imageName,
      imageContentType: _imageType,
      replyTo: _replyTo?.id,
    );
    if (draft.isEmpty) return;
    setState(() {
      _text.clear();
      _card = null;
      _image = null;
      _imageName = null;
      _imageType = null;
      _replyTo = null;
    });
    await _chat.send(draft);
  }

  Future<void> _saveEdit() async {
    final m = _editing!;
    final text = _text.text.trim();
    setState(() {
      _editing = null;
      _text.clear();
    });
    if (text.isEmpty || text == m.text) return;
    final error = await _chat.edit(m, text);
    if (error != null && mounted) showAppSnack(context, error, error: true);
  }

  // ─── Message actions ────────────────────────────────────────

  Future<void> _actions(ChatMessage m) async {
    if (m.deleted) return;
    final now = DateTime.now();
    final failed = m.sendState == SendState.failed;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (failed) ...[
              ListTile(
                leading: const Icon(Icons.replay_rounded),
                title: const Text('Retry sending'),
                onTap: () => Navigator.pop(context, 'retry'),
              ),
              ListTile(
                leading: const Icon(
                  Icons.close_rounded,
                  color: AppColors.danger600,
                ),
                title: const Text('Cancel message'),
                onTap: () => Navigator.pop(context, 'cancel'),
              ),
            ] else ...[
              if (_isTaxi && m.sendState == SendState.sent)
                ListTile(
                  leading: const Icon(Icons.reply_rounded),
                  title: const Text('Reply'),
                  onTap: () => Navigator.pop(context, 'reply'),
                ),
              if (_isTaxi && m.canEdit(now))
                ListTile(
                  leading: const Icon(Icons.edit_rounded),
                  title: const Text('Edit (within 1 min)'),
                  onTap: () => Navigator.pop(context, 'edit'),
                ),
              if (_isTaxi && m.mine && m.sendState == SendState.sent)
                ListTile(
                  leading: const Icon(
                    Icons.delete_outline_rounded,
                    color: AppColors.danger600,
                  ),
                  title: const Text('Delete'),
                  onTap: () => Navigator.pop(context, 'delete'),
                ),
            ],
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'retry':
        await _chat.retry(m);
      case 'cancel':
        await _chat.cancel(m);
      case 'reply':
        setState(() => _replyTo = m);
      case 'edit':
        setState(() {
          _editing = m;
          _text.text = m.text;
        });
      case 'delete':
        final ok = await confirmDialog(
          context,
          title: 'Delete message?',
          message: 'Operations will see it as deleted.',
          destructive: true,
          confirmLabel: 'Delete',
        );
        if (!ok) return;
        final error = await _chat.delete(m);
        if (error != null && mounted) showAppSnack(context, error, error: true);
    }
  }

  void _openCard(ChatCard card) {
    if (card.isOrder) {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => FoodJobScreen(orderId: card.id)),
      );
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => TripDetailScreen(bookingId: card.id)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(chatProvider(widget.channel));
    final messages = state.messages;
    final byId = {for (final m in messages) m.id: m};

    // Mark seen after new messages are actually rendered.
    if (messages.length != _lastCount) {
      _lastCount = messages.length;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _chat.markSeen();
      });
    } else if (state.unread > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _chat.markSeen();
      });
    }

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            CircleAvatar(
              backgroundColor: _isTaxi ? AppColors.navy50 : AppColors.orange100,
              child: Icon(
                _isTaxi
                    ? Icons.local_taxi_rounded
                    : Icons.support_agent_rounded,
                color: _isTaxi ? AppColors.navy800 : AppColors.orange600,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.channel.title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    widget.channel.subtitle,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          if (state.error != null && messages.isNotEmpty)
            Container(
              width: double.infinity,
              color: AppColors.warning50,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Text(
                'Connection issue — retrying. ${state.error}',
                style: const TextStyle(
                  color: AppColors.warning700,
                  fontSize: 12,
                ),
              ),
            ),
          Expanded(
            child: state.loading && messages.isEmpty
                ? const LoadingView(message: 'Loading conversation…')
                : messages.isEmpty
                ? (state.error != null
                      ? ErrorView(error: state.error!, onRetry: _chat.refresh)
                      : const EmptyState(
                          icon: Icons.forum_outlined,
                          title: 'Start the conversation',
                          message: 'Use a quick message below or type your own. Operations usually reply within minutes.',
                        ))
                : ListView.builder(
                    controller: _scroll,
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                    itemCount: messages.length + (state.hasOlder ? 1 : 0),
                    itemBuilder: (context, i) {
                      if (i == messages.length) {
                        return const Padding(
                          padding: EdgeInsets.all(12),
                          child: Center(
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        );
                      }
                      final m = messages[messages.length - 1 - i];
                      final prev = i + 1 < messages.length
                          ? messages[messages.length - 2 - i]
                          : null;
                      final newDay =
                          prev == null ||
                          Formatters.date(prev.createdAt) !=
                              Formatters.date(m.createdAt);
                      return Column(
                        children: [
                          if (newDay) _DayDivider(at: m.createdAt),
                          MessageBubble(
                            message: m,
                            channel: widget.channel,
                            replied: m.replyTo == null ? null : byId[m.replyTo],
                            readByAdmin:
                                _isTaxi &&
                                m.mine &&
                                state.adminReadAt != null &&
                                state.adminReadAt! >= m.createdAt,
                            onLongPress: () => _actions(m),
                            onCardTap: _openCard,
                          ),
                        ],
                      );
                    },
                  ),
          ),
          _QuickIssues(onTap: (text) => _send(text)),
          _Composer(
            controller: _text,
            onChanged: _onChanged,
            onSend: () => _send(),
            onAttachCard: _pickCard,
            onAttachPhoto: _pickPhoto,
            onAttachFile: _isTaxi ? _pickFile : null,
            card: _card,
            onRemoveCard: () => setState(() => _card = null),
            image: _imageType?.startsWith('image/') == true ? _image : null,
            fileName: _imageType?.startsWith('image/') == false
                ? _imageName
                : null,
            onRemoveImage: () => setState(() {
              _image = null;
              _imageName = null;
              _imageType = null;
            }),
            replyTo: _replyTo,
            onCancelReply: () => setState(() => _replyTo = null),
            editing: _editing != null,
            onCancelEdit: () => setState(() {
              _editing = null;
              _text.clear();
            }),
          ),
        ],
      ),
    );
  }
}

class _DayDivider extends StatelessWidget {
  final int at;
  const _DayDivider({required this.at});

  @override
  Widget build(BuildContext context) {
    final label = Formatters.isToday(at) ? 'Today' : Formatters.date(at);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: AppColors.navy50,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: AppColors.navy800,
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickIssues extends StatelessWidget {
  final void Function(String text) onTap;
  const _QuickIssues({required this.onTap});

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 46,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      itemCount: AppConfig.quickIssues.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (_, i) => ActionChip(
        label: Text(AppConfig.quickIssues[i]),
        avatar: const Icon(
          Icons.bolt_rounded,
          size: 16,
          color: AppColors.orange600,
        ),
        onPressed: () => onTap(AppConfig.quickIssues[i]),
      ),
    ),
  );
}

class _Composer extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onSend;
  final VoidCallback onAttachCard;
  final VoidCallback onAttachPhoto;
  final VoidCallback? onAttachFile;
  final ChatCard? card;
  final VoidCallback onRemoveCard;
  final Uint8List? image;
  final String? fileName;
  final VoidCallback onRemoveImage;
  final ChatMessage? replyTo;
  final VoidCallback onCancelReply;
  final bool editing;
  final VoidCallback onCancelEdit;

  const _Composer({
    required this.controller,
    required this.onChanged,
    required this.onSend,
    required this.onAttachCard,
    required this.onAttachPhoto,
    required this.onAttachFile,
    required this.card,
    required this.onRemoveCard,
    required this.image,
    required this.fileName,
    required this.onRemoveImage,
    required this.replyTo,
    required this.onCancelReply,
    required this.editing,
    required this.onCancelEdit,
  });

  @override
  Widget build(BuildContext context) {
    final canSend =
        controller.text.trim().isNotEmpty ||
        card != null ||
        image != null ||
        fileName != null;
    Widget chip(IconData icon, String label, VoidCallback onRemove) =>
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
          decoration: BoxDecoration(
            color: AppColors.navy50,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Icon(icon, size: 18, color: AppColors.navy800),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: onRemove,
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ],
          ),
        );

    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.borderSoft)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (editing)
              chip(Icons.edit_rounded, 'Editing message', onCancelEdit),
            if (replyTo != null)
              chip(
                Icons.reply_rounded,
                'Replying: ${replyTo!.preview}',
                onCancelReply,
              ),
            if (card != null)
              chip(
                card!.isOrder
                    ? Icons.receipt_long_rounded
                    : Icons.local_taxi_rounded,
                '${card!.isOrder ? 'Order' : 'Trip'} ${card!.reference} · ${card!.title}',
                onRemoveCard,
              ),
            if (fileName != null)
              chip(Icons.attach_file_rounded, fileName!, onRemoveImage),
            if (image != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Image.memory(
                          image!,
                          width: 90,
                          height: 90,
                          fit: BoxFit.cover,
                        ),
                      ),
                      Positioned(
                        top: 2,
                        right: 2,
                        child: GestureDetector(
                          onTap: onRemoveImage,
                          child: const CircleAvatar(
                            radius: 12,
                            backgroundColor: Colors.black54,
                            child: Icon(
                              Icons.close,
                              size: 14,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (!editing)
                  PopupMenuButton<String>(
                    tooltip: 'Attach',
                    icon: const Icon(
                      Icons.add_circle_rounded,
                      color: AppColors.navy900,
                      size: 30,
                    ),
                    onSelected: (v) => switch (v) {
                      'card' => onAttachCard(),
                      'photo' => onAttachPhoto(),
                      _ => onAttachFile?.call(),
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'card',
                        child: ListTile(
                          leading: Icon(Icons.assignment_rounded),
                          title: Text('Order / trip  ( / )'),
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'photo',
                        child: ListTile(
                          leading: Icon(Icons.photo_camera_rounded),
                          title: Text('Photo'),
                        ),
                      ),
                      if (onAttachFile != null)
                        const PopupMenuItem(
                          value: 'file',
                          child: ListTile(
                            leading: Icon(Icons.attach_file_rounded),
                            title: Text('PDF / audio / video'),
                          ),
                        ),
                    ],
                  ),
                Expanded(
                  child: TextField(
                    controller: controller,
                    onChanged: onChanged,
                    minLines: 1,
                    maxLines: 5,
                    maxLength: 2000,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: 'Message operations…  type / to attach',
                      filled: true,
                      fillColor: AppColors.page,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: const BorderSide(color: AppColors.navy100),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                AnimatedScale(
                  scale: canSend ? 1 : 0.85,
                  duration: const Duration(milliseconds: 150),
                  child: IconButton.filled(
                    onPressed: canSend ? onSend : null,
                    style: IconButton.styleFrom(
                      backgroundColor: AppColors.navy900,
                      disabledBackgroundColor: AppColors.border,
                      minimumSize: const Size(48, 48),
                    ),
                    icon: Icon(
                      editing ? Icons.check_rounded : Icons.send_rounded,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
