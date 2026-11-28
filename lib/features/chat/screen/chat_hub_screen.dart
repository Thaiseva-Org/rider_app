import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/feedback_views.dart';
import '../../auth/service/auth_provider.dart';
import '../model/chat_message.dart';
import '../service/chat_provider.dart';
import 'chat_screen.dart';

/// Separate conversations with Food operations and Taxi & Van operations.
class ChatHubScreen extends ConsumerWidget {
  const ChatHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final channels = [
      if (session?.hasFood ?? false) ChatChannel.food,
      if (session?.hasTransport ?? false) ChatChannel.taxi,
    ];
    final theme = Theme.of(context);

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text('Rider Chat', style: theme.textTheme.headlineMedium),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 18),
            child: Text(
              'Private conversations with Thaiseva operations.',
              style: theme.textTheme.bodySmall,
            ),
          ),
          if (channels.isEmpty)
            const EmptyState(
              icon: Icons.forum_outlined,
              title: 'No conversations available',
            ),
          for (final c in channels)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _ChannelTile(channel: c),
            ),
          const SizedBox(height: 8),
          const MessageBanner(
            'Quick tip: inside a chat, type "/" to attach one of your assigned orders or trips.',
            kind: MessageKind.info,
            icon: Icons.tips_and_updates_outlined,
          ),
        ],
      ),
    );
  }
}

class _ChannelTile extends ConsumerWidget {
  final ChatChannel channel;
  const _ChannelTile({required this.channel});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(chatProvider(channel));
    final last = state.messages.isEmpty ? null : state.messages.last;
    final theme = Theme.of(context);
    final isFood = channel == ChatChannel.food;

    return AppCard(
      padding: const EdgeInsets.all(16),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => ChatScreen(channel: channel))),
      child: Row(
        children: [
          IconTile(
            icon: isFood
                ? Icons.restaurant_menu_rounded
                : Icons.local_taxi_rounded,
            tone: isFood ? Tone.orange : Tone.navy,
            size: 52,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        channel.title,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    if (last != null)
                      Text(
                        Formatters.relative(last.createdAt),
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        state.loading && last == null
                            ? 'Loading…'
                            : last == null
                            ? channel.subtitle
                            : '${last.mine ? 'You: ' : ''}${last.preview}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: state.unread > 0
                              ? FontWeight.w800
                              : FontWeight.w500,
                          color: state.unread > 0
                              ? AppColors.ink
                              : AppColors.inkMuted,
                        ),
                      ),
                    ),
                    if (state.unread > 0)
                      Container(
                        margin: const EdgeInsets.only(left: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.orange500,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${state.unread}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                            color: AppColors.navy950,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
