import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_config.dart';
import '../core/theme/app_theme.dart';
import '../features/auth/screen/account_blocked_screen.dart';
import '../features/auth/screen/login_screen.dart';
import '../features/auth/screen/splash_screen.dart';
import '../features/auth/service/auth_provider.dart';
import '../features/notifications/service/notifications_provider.dart';
import 'app_services.dart';
import 'home_shell.dart';

class RiderApp extends StatelessWidget {
  final AppServices services;
  const RiderApp({super.key, required this.services});

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent),
    );
    return ProviderScope(
      overrides: [appServicesProvider.overrideWithValue(services)],
      child: MaterialApp(
        title: AppConfig.appName,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        home: const AuthGate(),
      ),
    );
  }
}

final _minSplashProvider = FutureProvider.autoDispose<void>(
  (ref) => Future.delayed(const Duration(milliseconds: 1600)),
);

/// Routes by sign-in + account state:
/// splash → login → (blocked | home).
class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final splashDone = ref.watch(_minSplashProvider).hasValue;
    ref.watch(pushRegistrationProvider);

    final Widget child = switch (auth.status) {
      _ when !splashDone => const SplashScreen(),
      AuthStatus.loading => const SplashScreen(),
      AuthStatus.signedOut => const LoginScreen(),
      AuthStatus.blocked => const AccountBlockedScreen(),
      // Keyed by uid so every account-scoped listener resets on switch.
      AuthStatus.signedIn => HomeShell(key: ValueKey(auth.session!.uid)),
    };
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      child: child,
    );
  }
}
