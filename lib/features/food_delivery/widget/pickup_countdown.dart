import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/app_colors.dart';
import '../model/food_job.dart';
import '../service/pickup_clock.dart';

/// Rebuilds every second with the time left until [deadline]
/// (negative once it has passed).
class _Countdown extends StatefulWidget {
  final DateTime deadline;
  final Widget Function(BuildContext context, Duration left) builder;
  const _Countdown({required this.deadline, required this.builder});

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, widget.deadline.difference(DateTime.now()));
}

String _clock(Duration d) {
  final s = d.inSeconds.abs();
  final mm = (s ~/ 60).toString().padLeft(2, '0');
  final ss = (s % 60).toString().padLeft(2, '0');
  return '$mm:$ss';
}

({Tone tone, IconData icon, String label}) _look(Duration left) {
  if (left.isNegative) {
    return (
      tone: Tone.red,
      icon: Icons.alarm_rounded,
      label: 'Pickup late ${_clock(left)}',
    );
  }
  return (
    tone: left <= AppConfig.pickupWarning ? Tone.amber : Tone.green,
    icon: Icons.timer_outlined,
    label: 'Pick up in ${_clock(left)}',
  );
}

/// Compact "Pick up in 14:32" pill for cards and map lists. Renders
/// nothing when the order has no running pickup timer.
class PickupCountdownPill extends StatelessWidget {
  final FoodJob job;
  const PickupCountdownPill({super.key, required this.job});

  @override
  Widget build(BuildContext context) {
    final deadline = PickupClock.deadline(job);
    if (deadline == null) return const SizedBox.shrink();
    return _Countdown(
      deadline: deadline,
      builder: (context, left) {
        final look = _look(left);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: look.tone.background,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(look.icon, size: 14, color: look.tone.foreground),
              const SizedBox(width: 4),
              Text(
                look.label,
                style: TextStyle(
                  color: look.tone.foreground,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Large countdown with a progress bar for the order screen.
class PickupCountdownBanner extends StatelessWidget {
  final FoodJob job;
  const PickupCountdownBanner({super.key, required this.job});

  @override
  Widget build(BuildContext context) {
    final deadline = PickupClock.deadline(job);
    if (deadline == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return _Countdown(
      deadline: deadline,
      builder: (context, left) {
        final look = _look(left);
        final late = left.isNegative;
        final window = PickupClock.window(job);
        final kitchen = PickupClock.fromKitchen(job);
        final readyBy = TimeOfDay.fromDateTime(deadline).format(context);
        final fraction = late ? 1.0 : 1 - left.inSeconds / window.inSeconds;
        return Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          decoration: BoxDecoration(
            color: look.tone.background,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(look.icon, color: look.tone.foreground, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      late
                          ? (kitchen ? 'Food should be ready' : 'Pickup time is over')
                          : (kitchen ? 'Food ready in' : 'Time left to pick up'),
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: look.tone.foreground,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    late ? '+${_clock(left)}' : _clock(left),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: look.tone.foreground,
                      fontWeight: FontWeight.w900,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: fraction.clamp(0.0, 1.0),
                  minHeight: 6,
                  backgroundColor: Colors.white.withValues(alpha: 0.7),
                  color: look.tone.foreground,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                kitchen
                    ? (late
                          ? 'The restaurant planned to finish by $readyBy. Collect the order as soon as it is handed over.'
                          : 'The restaurant needs ${window.inMinutes} min. Reach the restaurant by $readyBy.')
                    : (late
                          ? 'You are past the ${AppConfig.pickupWindow.inMinutes}-minute pickup window. Collect the order as soon as possible.'
                          : 'Collect the order within ${AppConfig.pickupWindow.inMinutes} minutes of acknowledging it.'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: look.tone.foreground,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
