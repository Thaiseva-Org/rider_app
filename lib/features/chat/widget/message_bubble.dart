import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/remote_image.dart';
import '../../../core/widgets/feedback_views.dart';
import '../model/chat_message.dart';
import '../service/chat_provider.dart';
import '../screen/photo_viewer_screen.dart';

class MessageBubble extends ConsumerWidget {
  final ChatMessage message;
  final ChatChannel channel;
  final ChatMessage? replied;
  final bool readByAdmin;
  final VoidCallback? onLongPress;
  final void Function(ChatCard card)? onCardTap;

  const MessageBubble({
    super.key,
    required this.message,
    required this.channel,
    this.replied,
    this.readByAdmin = false,
    this.onLongPress,
    this.onCardTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = message;
    final theme = Theme.of(context);

    if (m.isHeading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            const Expanded(child: Divider()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                'Topic: ${m.text}',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const Expanded(child: Divider()),
          ],
        ),
      );
    }

    final mine = m.mine;
    final bg = mine ? AppColors.navy900 : Colors.white;
    final fg = mine ? Colors.white : AppColors.ink;
    final radius = BorderRadius.only(
      topLeft: const Radius.circular(20),
      topRight: const Radius.circular(20),
      bottomLeft: Radius.circular(mine ? 20 : 6),
      bottomRight: Radius.circular(mine ? 6 : 20),
    );

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.8,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Column(
            crossAxisAlignment: mine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onLongPress: onLongPress,
                onTap: m.sendState == SendState.failed ? onLongPress : null,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: m.deleted
                        ? (mine ? AppColors.navy800 : const Color(0xFFF1F5F9))
                        : bg,
                    borderRadius: radius,
                    border: mine
                        ? null
                        : Border.all(color: AppColors.borderSoft),
                    boxShadow: mine ? null : AppColors.cardShadow,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (m.deleted)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                          child: Text(
                            '🚫 Message deleted',
                            style: TextStyle(
                              color: fg.withValues(alpha: 0.6),
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        )
                      else ...[
                        if (replied != null)
                          _ReplyQuote(message: replied!, mine: mine),
                        if (m.hasImage)
                          _ImageAttachment(message: m, channel: channel),
                        if (m.file != null && !m.file!.isImage)
                          _FileAttachment(file: m.file!, mine: mine),
                        if (m.card != null)
                          _CardAttachment(
                            card: m.card!,
                            mine: mine,
                            onTap: onCardTap,
                          ),
                        if (m.text.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(10, 7, 10, 4),
                            child: Text(
                              m.text,
                              style: TextStyle(
                                color: fg,
                                fontSize: 14.5,
                                height: 1.35,
                              ),
                            ),
                          ),
                      ],
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 2, 8, 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (m.editedAt != null && !m.deleted)
                              Text(
                                'edited · ',
                                style: TextStyle(
                                  color: fg.withValues(alpha: 0.55),
                                  fontSize: 10.5,
                                ),
                              ),
                            Text(
                              Formatters.time(m.createdAt),
                              style: TextStyle(
                                color: fg.withValues(alpha: 0.55),
                                fontSize: 10.5,
                              ),
                            ),
                            if (mine) ...[
                              const SizedBox(width: 4),
                              Icon(
                                switch (m.sendState) {
                                  SendState.sending => Icons.schedule_rounded,
                                  SendState.failed => Icons.error_rounded,
                                  SendState.sent =>
                                    readByAdmin
                                        ? Icons.done_all_rounded
                                        : Icons.done_rounded,
                                },
                                size: 14,
                                color: m.sendState == SendState.failed
                                    ? AppColors.danger500
                                    : readByAdmin
                                    ? AppColors.orange500
                                    : Colors.white60,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (m.sendState == SendState.failed)
                Padding(
                  padding: const EdgeInsets.only(top: 4, right: 4),
                  child: Text(
                    m.error ?? 'Not sent — tap to retry',
                    style: const TextStyle(
                      color: AppColors.danger600,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReplyQuote extends StatelessWidget {
  final ChatMessage message;
  final bool mine;
  const _ReplyQuote({required this.message, required this.mine});

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.fromLTRB(4, 4, 4, 2),
    padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
    decoration: BoxDecoration(
      color: mine ? Colors.white.withValues(alpha: 0.1) : AppColors.navy50,
      borderRadius: BorderRadius.circular(12),
      border: const Border(
        left: BorderSide(color: AppColors.orange500, width: 3),
      ),
    ),
    child: Text(
      message.preview,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: mine ? Colors.white70 : AppColors.inkMuted,
        fontSize: 12.5,
      ),
    ),
  );
}

class _CardAttachment extends StatelessWidget {
  final ChatCard card;
  final bool mine;
  final void Function(ChatCard card)? onTap;
  const _CardAttachment({required this.card, required this.mine, this.onTap});

  @override
  Widget build(BuildContext context) {
    final icon = card.isOrder
        ? Icons.receipt_long_rounded
        : card.kind == 'van'
        ? Icons.airport_shuttle_rounded
        : Icons.local_taxi_rounded;
    return InkWell(
      onTap: onTap == null ? null : () => onTap!(card),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: 240,
        margin: const EdgeInsets.all(2),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: mine ? Colors.white.withValues(alpha: 0.1) : AppColors.page,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Icon(icon, color: mine ? AppColors.orange500 : AppColors.navy700),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${card.isOrder ? 'Order' : 'Trip'} ${card.reference}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: mine ? Colors.white : AppColors.ink,
                      fontSize: 13,
                    ),
                  ),
                  if (card.title.isNotEmpty)
                    Text(
                      card.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: mine ? Colors.white70 : AppColors.inkMuted,
                        fontSize: 12,
                      ),
                    ),
                  if (card.status.isNotEmpty)
                    Text(
                      card.status,
                      style: TextStyle(
                        color: mine ? AppColors.orange500 : AppColors.navy700,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Food photo (signed URL, refreshed on expiry) or transport image file
/// (downloaded privately as bytes).
class _ImageAttachment extends ConsumerWidget {
  final ChatMessage message;
  final ChatChannel channel;
  const _ImageAttachment({required this.message, required this.channel});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = message;
    Widget frame(Widget child, {VoidCallback? onTap}) => GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(width: 230, height: 200, child: child),
      ),
    );

    if (m.localImage != null) {
      return frame(Image.memory(m.localImage!, fit: BoxFit.cover));
    }

    if (channel == ChatChannel.food) {
      final expired =
          (m.imageUrlExpiresAt ?? 0) <
          DateTime.now().millisecondsSinceEpoch + 5000;
      if (m.imageUrl == null || expired) {
        return frame(
          ColoredBox(
            color: AppColors.navy50,
            child: Center(
              child: TextButton.icon(
                onPressed: () =>
                    ref.read(chatProvider(channel).notifier).refreshImageUrl(m),
                icon: const Icon(Icons.image_outlined),
                label: const Text('Load photo'),
              ),
            ),
          ),
        );
      }
      return frame(
        Image(
          image: remoteImageProvider(m.imageUrl!),
          fit: BoxFit.cover,
          loadingBuilder: (_, child, progress) => progress == null
              ? child
              : const ColoredBox(color: AppColors.navy50, child: LoadingView()),
          errorBuilder: (_, _, _) => ColoredBox(
            color: AppColors.navy50,
            child: Center(
              child: TextButton.icon(
                onPressed: () =>
                    ref.read(chatProvider(channel).notifier).refreshImageUrl(m),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Reload photo'),
              ),
            ),
          ),
        ),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) =>
                PhotoViewerScreen(image: remoteImageProvider(m.imageUrl!)),
          ),
        ),
      );
    }

    final file = m.file;
    if (file == null) return const SizedBox.shrink();
    final bytes = ref.watch(attachmentBytesProvider(file.id));
    return frame(
      bytes.when(
        loading: () =>
            const ColoredBox(color: AppColors.navy50, child: LoadingView()),
        error: (_, _) => ColoredBox(
          color: AppColors.navy50,
          child: Center(
            child: TextButton.icon(
              onPressed: () => ref.invalidate(attachmentBytesProvider(file.id)),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Reload'),
            ),
          ),
        ),
        data: (d) => Image.memory(d.bytes, fit: BoxFit.cover),
      ),
      onTap: bytes.value == null
          ? null
          : () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) =>
                    PhotoViewerScreen(image: MemoryImage(bytes.value!.bytes)),
              ),
            ),
    );
  }
}

/// PDF / audio / video: download privately into the app's temp folder and
/// open it with the system viewer.
class _FileAttachment extends ConsumerStatefulWidget {
  final ChatFile file;
  final bool mine;
  const _FileAttachment({required this.file, required this.mine});

  @override
  ConsumerState<_FileAttachment> createState() => _FileAttachmentState();
}

class _FileAttachmentState extends ConsumerState<_FileAttachment> {
  bool _opening = false;

  Future<void> _open() async {
    setState(() => _opening = true);
    try {
      final d = await ref.read(attachmentBytesProvider(widget.file.id).future);
      final dir = await getTemporaryDirectory();
      final safe = d.name.replaceAll(RegExp(r'[^\w.\-]'), '_');
      final f = File('${dir.path}/rider_chat_$safe');
      await f.writeAsBytes(d.bytes, flush: true);
      await OpenFilex.open(f.path, type: d.contentType);
    } catch (e) {
      if (mounted) {
        showAppSnack(context, 'Could not open file: $e', error: true);
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.file;
    final icon = f.isPdf
        ? Icons.picture_as_pdf_rounded
        : f.isVideo
        ? Icons.movie_rounded
        : f.isAudio
        ? Icons.graphic_eq_rounded
        : Icons.insert_drive_file_rounded;
    final fg = widget.mine ? Colors.white : AppColors.ink;
    return InkWell(
      onTap: _opening ? null : _open,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: 240,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: widget.mine
              ? Colors.white.withValues(alpha: 0.1)
              : AppColors.page,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              color: widget.mine ? AppColors.orange500 : AppColors.danger600,
              size: 30,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    f.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: fg, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    f.size == null
                        ? f.contentType
                        : Formatters.fileSize(f.size),
                    style: TextStyle(
                      color: fg.withValues(alpha: 0.6),
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            _opening
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    Icons.open_in_new_rounded,
                    size: 18,
                    color: fg.withValues(alpha: 0.7),
                  ),
          ],
        ),
      ),
    );
  }
}
