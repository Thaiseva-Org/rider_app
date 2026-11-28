import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/connectivity_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/feedback_views.dart';
import '../service/availability_provider.dart';
import '../service/sync_provider.dart';

/// Big availability card: Available / Busy / Offline with the toggle.
class AvailabilityCard extends ConsumerWidget {
  const AvailabilityCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(riderStatusProvider);
    final availability = ref.watch(availabilityProvider);
    ref.listen(availabilityProvider.select((s) => s.error), (_, error) {
      if (error != null) {
        showAppSnack(context, error, error: true);
        ref.read(availabilityProvider.notifier).clearError();
      }
    });

    final (gradient, title, subtitle, icon) = switch (status) {
      RiderStatus.available => (
        AppColors.onlineGradient,
        'You\'re available',
        'Ready to receive new assignments',
        Icons.wifi_tethering_rounded,
      ),
      RiderStatus.busy => (
        AppColors.busyGradient,
        'Busy on a job',
        'Finish your current job to get the next one',
        Icons.delivery_dining_rounded,
      ),
      RiderStatus.offline => (
        const LinearGradient(colors: [Color(0xFF334155), Color(0xFF475569)]),
        'You\'re offline',
        'Go available to start receiving work',
        Icons.wifi_tethering_off_rounded,
      ),
    };

    return AnimatedContainer(
      duration: const Duration(milliseconds: 350),
      padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
      decoration: BoxDecoration(
        gradient: gradient,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: Colors.white),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(color: Colors.white),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                ),
              ],
            ),
          ),
          availability.saving
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: Colors.white,
                    ),
                  ),
                )
              : Transform.scale(
                  scale: 1.1,
                  child: Switch(
                    value: availability.available,
                    activeTrackColor: Colors.white.withValues(alpha: 0.35),
                    inactiveTrackColor: Colors.white.withValues(alpha: 0.2),
                    onChanged: (v) =>
                        ref.read(availabilityProvider.notifier).set(v),
                  ),
                ),
        ],
      ),
    );
  }
}

/// "Synced 12s ago" / "Offline — showing saved data" indicator.
class SyncChip extends ConsumerStatefulWidget {
  const SyncChip({super.key});

  @override
  ConsumerState<SyncChip> createState() => _SyncChipState();
}

class _SyncChipState extends ConsumerState<SyncChip> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 15), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(isOnlineProvider);
    final sync = ref.watch(syncStatusProvider);
    final (color, label, icon) = !online
        ? (
            AppColors.danger500,
            'Offline · showing saved data',
            Icons.cloud_off_rounded,
          )
        : sync.error != null
        ? (
            AppColors.warning500,
            'Sync issue · retrying',
            Icons.sync_problem_rounded,
          )
        : sync.lastAt == null
        ? (Colors.white70, 'Connecting…', Icons.sync_rounded)
        : (
            AppColors.success500,
            'Synced ${Formatters.relative(sync.lastAt)}',
            Icons.cloud_done_rounded,
          );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class StatTile extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  const StatTile({
    super.key,
    required this.icon,
    required this.value,
    required this.label,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.borderSoft),
              boxShadow: AppColors.cardShadow,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 20, color: color),
                const SizedBox(height: 10),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String title;
  final int? count;
  final Widget? trailing;
  const SectionTitle(this.title, {super.key, this.count, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 22, 4, 12),
    child: Row(
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        if (count != null && count! > 0) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: AppColors.orange500,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '$count',
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                color: AppColors.navy950,
                fontSize: 12,
              ),
            ),
          ),
        ],
        const Spacer(),
        ?trailing,
      ],
    ),
  );
}
