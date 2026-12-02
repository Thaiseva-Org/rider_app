import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/launchers.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/feedback_views.dart';
import '../../../core/widgets/status_pill.dart';
import '../../auth/model/rider_session.dart';
import '../../auth/service/auth_provider.dart';
import '../../food_delivery/service/food_jobs_provider.dart';
import '../../history/screen/history_screen.dart';
import '../../home/service/availability_provider.dart';
import '../../transport/model/trip.dart';

/// Rider profile. Edits and cash settlement are owned by admin.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    final ok = await confirmDialog(
      context,
      title: 'Log out?',
      message: 'You will stop receiving assignment alerts on this device.',
      confirmLabel: 'Log out',
      destructive: true,
      icon: Icons.logout_rounded,
    );
    if (ok) await ref.read(authProvider.notifier).signOut();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    if (s == null) return const SizedBox.shrink();
    final status = ref.watch(riderStatusProvider);
    final theme = Theme.of(context);
    final phone = s.transport?.phone ?? '';

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          AppCard(
            gradient: AppColors.heroGradient,
            child: Row(
              children: [
                CircleAvatar(
                  radius: 34,
                  backgroundColor: AppColors.orange500,
                  child: Text(
                    Formatters.initials(s.name),
                    style: const TextStyle(
                      color: AppColors.navy950,
                      fontWeight: FontWeight.w800,
                      fontSize: 22,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.name,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        s.email,
                        style: const TextStyle(color: Colors.white70),
                      ),
                      const SizedBox(height: 8),
                      StatusPill(
                        switch (status) {
                          RiderStatus.available => 'Available',
                          RiderStatus.busy => 'Busy',
                          RiderStatus.offline => 'Offline',
                        },
                        tone: switch (status) {
                          RiderStatus.available => Tone.green,
                          RiderStatus.busy => Tone.orange,
                          RiderStatus.offline => Tone.grey,
                        },
                        dot: true,
                        dense: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _HistoryTile(showCash: s.hasFood),
          const SizedBox(height: 14),
          SectionCard(
            icon: Icons.badge_rounded,
            title: 'Rider details',
            children: [
              InfoRow(
                icon: Icons.person_outline_rounded,
                label: 'Name',
                value: s.name,
              ),
              InfoRow(
                icon: Icons.alternate_email_rounded,
                label: 'Login email',
                value: s.email,
              ),
              InfoRow(
                icon: Icons.phone_outlined,
                label: 'Phone',
                value: phone.isEmpty ? 'On file with operations' : phone,
              ),
              if (s.transport != null && s.transport!.driverId.isNotEmpty)
                InfoRow(
                  icon: Icons.tag_rounded,
                  label: 'Driver ID',
                  value: s.transport!.driverId,
                ),
              const InfoRow(
                icon: Icons.two_wheeler_rounded,
                label: 'Vehicle',
                value: 'Managed by operations — shown on each assignment',
              ),
              const SizedBox(height: 6),
              Text(
                'To change your details or vehicle, contact Thaiseva operations.',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 14),
          SectionCard(
            icon: Icons.verified_user_rounded,
            title: 'Account & services',
            tone: Tone.green,
            children: [
              _ServiceRow(
                icon: Icons.restaurant_rounded,
                label: 'Food delivery',
                state: switch (s.food) {
                  FoodAccess.active => ('Active', Tone.green),
                  FoodAccess.disabled => ('Disabled', Tone.red),
                  FoodAccess.none => ('Not enabled', Tone.grey),
                },
              ),
              _ServiceRow(
                icon: Icons.local_taxi_rounded,
                label: 'Taxi',
                state: s.hasTaxi
                    ? ('Active', Tone.green)
                    : (s.transportUnknown
                          ? ('Checking…', Tone.amber)
                          : ('Not enabled', Tone.grey)),
              ),
              _ServiceRow(
                icon: Icons.airport_shuttle_rounded,
                label: 'Van',
                state:
                    s.transport?.services.contains(TripService.van) == true &&
                        s.hasTransport
                    ? ('Active', Tone.green)
                    : ('Not enabled', Tone.grey),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SectionCard(
            icon: Icons.support_agent_rounded,
            title: 'Support',
            tone: Tone.orange,
            children: [
              InfoRow(
                icon: Icons.call_outlined,
                label: 'Operations phone',
                value: AppConfig.supportPhone,
                actions: [
                  RoundAction(
                    icon: Icons.call_rounded,
                    tooltip: 'Call operations',
                    tone: Tone.green,
                    onPressed: () =>
                        Launchers.call(context, AppConfig.supportPhone),
                  ),
                ],
              ),
              InfoRow(
                icon: Icons.mail_outline_rounded,
                label: 'Email',
                value: AppConfig.supportEmail,
                actions: [
                  RoundAction(
                    icon: Icons.send_rounded,
                    tooltip: 'Email operations',
                    onPressed: () => Launchers.email(
                      AppConfig.supportEmail,
                      subject: 'Rider support',
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: () => _logout(context, ref),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.danger600,
              side: const BorderSide(color: AppColors.danger100),
              minimumSize: const Size(double.infinity, 54),
            ),
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Log out'),
          ),
          const SizedBox(height: 14),
          Center(
            child: Text(
              '${AppConfig.appName} · v1.0.0',
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

/// Entry to completed deliveries, trips and cash custody.
class _HistoryTile extends ConsumerWidget {
  final bool showCash;
  const _HistoryTile({required this.showCash});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final outstanding = showCash
        ? ref.watch(foodCashSummaryProvider).outstanding
        : 0;
    return AppCard(
      onTap: () => HistoryScreen.open(context),
      child: Row(
        children: [
          const IconTile(icon: Icons.receipt_long_rounded, size: 44),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('History', style: theme.textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(
                  'Completed deliveries, trips and cash handovers',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          if (outstanding > 0) ...[
            const SizedBox(width: 8),
            StatusPill(
              '${Formatters.money(outstanding)} COD',
              tone: Tone.orange,
              dense: true,
            ),
          ],
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right_rounded, color: AppColors.inkSubtle),
        ],
      ),
    );
  }
}

class _ServiceRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final (String, Tone) state;
  const _ServiceRow({
    required this.icon,
    required this.label,
    required this.state,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        Icon(icon, size: 20, color: AppColors.inkSubtle),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        StatusPill(state.$1, tone: state.$2, dense: true),
      ],
    ),
  );
}
