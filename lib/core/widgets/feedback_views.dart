import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

class LoadingView extends StatelessWidget {
  final String? message;
  const LoadingView({super.key, this.message});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 30,
            height: 30,
            child: CircularProgressIndicator(strokeWidth: 3),
          ),
          if (message != null) ...[
            const SizedBox(height: 14),
            Text(message!, style: Theme.of(context).textTheme.bodySmall),
          ],
        ],
      ),
    ),
  );
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;
  final bool compact;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: 28,
          vertical: compact ? 20 : 48,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: compact ? 56 : 72,
              height: compact ? 56 : 72,
              decoration: const BoxDecoration(
                color: AppColors.navy50,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: compact ? 26 : 34,
                color: AppColors.navy700,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            if (message != null) ...[
              const SizedBox(height: 6),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (action != null) ...[const SizedBox(height: 18), action!],
          ],
        ),
      ),
    );
  }
}

/// Full error state with retry.
class ErrorView extends StatelessWidget {
  final Object error;
  final VoidCallback? onRetry;
  final bool compact;
  const ErrorView({
    super.key,
    required this.error,
    this.onRetry,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) => EmptyState(
    compact: compact,
    icon: Icons.cloud_off_rounded,
    title: 'Couldn\'t load this',
    message: error.toString(),
    action: onRetry == null
        ? null
        : OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Try again'),
          ),
  );
}

enum MessageKind { error, success, info, warning }

class MessageBanner extends StatelessWidget {
  final String message;
  final MessageKind kind;
  final String? title;
  final IconData? icon;
  final Widget? action;

  const MessageBanner(
    this.message, {
    super.key,
    this.kind = MessageKind.error,
    this.title,
    this.icon,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final (bg, fg, defaultIcon) = switch (kind) {
      MessageKind.error => (
        AppColors.danger50,
        AppColors.danger700,
        Icons.error_outline_rounded,
      ),
      MessageKind.success => (
        AppColors.success50,
        AppColors.success700,
        Icons.check_circle_outline_rounded,
      ),
      MessageKind.warning => (
        AppColors.warning50,
        AppColors.warning700,
        Icons.warning_amber_rounded,
      ),
      MessageKind.info => (
        AppColors.navy50,
        AppColors.navy800,
        Icons.info_outline_rounded,
      ),
    };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: fg.withValues(alpha: 0.16)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon ?? defaultIcon, color: fg, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(
                    title!,
                    style: TextStyle(
                      color: fg,
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  message,
                  style: TextStyle(color: fg, fontSize: 13, height: 1.4),
                ),
                if (action != null) ...[const SizedBox(height: 8), action!],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

void showAppSnack(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? AppColors.danger600 : AppColors.navy950,
      ),
    );
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
  bool destructive = false,
  IconData? icon,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      icon: icon == null
          ? null
          : Icon(
              icon,
              color: destructive ? AppColors.danger600 : AppColors.navy900,
              size: 32,
            ),
      title: Text(title, textAlign: icon == null ? null : TextAlign.center),
      content: Text(message),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 44),
            backgroundColor: destructive ? AppColors.danger600 : null,
          ),
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Bottom sheet that collects a required reason (decline / report problem).
Future<String?> showReasonSheet(
  BuildContext context, {
  required String title,
  required String subtitle,
  required List<String> options,
  required String submitLabel,
  int maxLength = 500,
  bool destructive = false,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _ReasonSheet(
      title: title,
      subtitle: subtitle,
      options: options,
      submitLabel: submitLabel,
      maxLength: maxLength,
      destructive: destructive,
    ),
  );
}

class _ReasonSheet extends StatefulWidget {
  final String title;
  final String subtitle;
  final List<String> options;
  final String submitLabel;
  final int maxLength;
  final bool destructive;

  const _ReasonSheet({
    required this.title,
    required this.subtitle,
    required this.options,
    required this.submitLabel,
    required this.maxLength,
    required this.destructive,
  });

  @override
  State<_ReasonSheet> createState() => _ReasonSheetState();
}

class _ReasonSheetState extends State<_ReasonSheet> {
  String? _selected;
  final _details = TextEditingController();

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  String get _reason {
    final details = _details.text.trim();
    if (_selected == null) return details;
    return details.isEmpty ? _selected! : '$_selected — $details';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.title, style: theme.textTheme.headlineSmall),
            const SizedBox(height: 4),
            Text(widget.subtitle, style: theme.textTheme.bodySmall),
            const SizedBox(height: 18),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final o in widget.options)
                  ChoiceChip(
                    label: Text(o),
                    selected: _selected == o,
                    onSelected: (v) => setState(() => _selected = v ? o : null),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _details,
              maxLength: widget.maxLength,
              minLines: 2,
              maxLines: 4,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Add details (optional if a reason is selected)',
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: widget.destructive
                    ? FilledButton.styleFrom(
                        backgroundColor: AppColors.danger600,
                      )
                    : null,
                onPressed: _reason.isEmpty
                    ? null
                    : () => Navigator.pop(context, _reason),
                child: Text(widget.submitLabel),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
