import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/launchers.dart';
import '../service/auth_provider.dart';

/// Signed in, but no module is usable: rider record inactive, transport link
/// disabled, or the login isn't a rider at all.
class AccountBlockedScreen extends ConsumerStatefulWidget {
  const AccountBlockedScreen({super.key});

  @override
  ConsumerState<AccountBlockedScreen> createState() =>
      _AccountBlockedScreenState();
}

class _AccountBlockedScreenState extends ConsumerState<AccountBlockedScreen> {
  bool _checking = false;

  Future<void> _retry() async {
    setState(() => _checking = true);
    await ref.read(authProvider.notifier).refreshAccess();
    if (mounted) setState(() => _checking = false);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final theme = Theme.of(context);
    final suspended = session?.wasFoodRider ?? false;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Spacer(),
              Container(
                width: 96,
                height: 96,
                decoration: const BoxDecoration(
                  color: AppColors.danger50,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.no_accounts_rounded,
                  size: 48,
                  color: AppColors.danger600,
                ),
              ),
              const SizedBox(height: 22),
              Text(
                suspended ? 'Account suspended' : 'No rider access',
                style: theme.textTheme.headlineMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              Text(
                suspended
                    ? 'Your rider account is currently disabled by Thaiseva operations. You can\'t receive or work on assignments until it is reactivated.'
                    : 'This login (${session?.email ?? ''}) isn\'t linked to an active Food rider or Taxi & Van driver account.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppColors.inkMuted,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 22),
              OutlinedButton.icon(
                onPressed: () => Launchers.email(
                  AppConfig.supportEmail,
                  subject: 'Rider account access',
                ),
                icon: const Icon(Icons.support_agent_rounded),
                label: const Text('Contact operations'),
              ),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _checking ? null : _retry,
                  child: Text(_checking ? 'Checking…' : 'Check again'),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => ref.read(authProvider.notifier).signOut(),
                  child: const Text('Log out'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
