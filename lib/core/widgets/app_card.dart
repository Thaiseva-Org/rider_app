import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// White rounded surface with the soft brand shadow.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Gradient? gradient;
  final Color? color;
  final BorderSide? border;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.onTap,
    this.gradient,
    this.color,
    this.border,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(22);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: gradient == null ? (color ?? AppColors.card) : null,
        gradient: gradient,
        borderRadius: radius,
        border: border == null
            ? (gradient == null
                  ? Border.all(color: AppColors.borderSoft)
                  : null)
            : Border.fromBorderSide(border!),
        boxShadow: AppColors.cardShadow,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Card with an icon tile + title header, used for each detail section.
class SectionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final Tone tone;
  final Widget? trailing;
  final List<Widget> children;

  const SectionCard({
    super.key,
    required this.icon,
    required this.title,
    required this.children,
    this.tone = Tone.navy,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconTile(icon: icon, tone: tone, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }
}

class IconTile extends StatelessWidget {
  final IconData icon;
  final Tone tone;
  final double size;
  const IconTile({
    super.key,
    required this.icon,
    this.tone = Tone.navy,
    this.size = 44,
  });

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: tone.background,
      borderRadius: BorderRadius.circular(size * 0.32),
    ),
    child: Icon(icon, color: tone.foreground, size: size * 0.5),
  );
}

/// Label / value row with optional trailing quick actions.
class InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final List<Widget> actions;
  final int maxLines;

  const InfoRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.actions = const [],
    this.maxLines = 3,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 18, color: AppColors.inkSubtle),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.inkSubtle,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value.isEmpty ? '—' : value,
                  maxLines: maxLines,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (actions.isNotEmpty) ...[const SizedBox(width: 8), ...actions],
        ],
      ),
    );
  }
}

/// Round quick action (call / navigate / chat).
class RoundAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Tone tone;

  const RoundAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.tone = Tone.navy,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 6),
    child: Material(
      color: tone.background,
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, color: tone.foreground, size: 20),
      ),
    ),
  );
}

/// Large tappable tile with icon + label, used for Call / Maps / Chat rows.
class ActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Tone tone;

  const ActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.tone = Tone.navy,
  });

  @override
  Widget build(BuildContext context) => Expanded(
    child: Material(
      color: tone.background,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            children: [
              Icon(icon, color: tone.foreground, size: 22),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  color: tone.foreground,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
