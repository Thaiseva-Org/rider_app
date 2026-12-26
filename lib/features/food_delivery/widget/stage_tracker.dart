import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../model/food_job.dart';

/// Horizontal 5-step progress: Assigned → Acknowledged → Food received →
/// Out for delivery → Delivered.
class StageTracker extends StatelessWidget {
  final FoodStage stage;
  final bool light;
  const StageTracker({super.key, required this.stage, this.light = false});

  static const _labels = [
    'Assigned',
    'Accepted',
    'Picked up',
    'On the way',
    'Delivered',
  ];
  static const _icons = [
    Icons.assignment_rounded,
    Icons.thumb_up_alt_rounded,
    Icons.shopping_bag_rounded,
    Icons.delivery_dining_rounded,
    Icons.task_alt_rounded,
  ];

  @override
  Widget build(BuildContext context) {
    final current = FoodStage.steps.indexOf(stage).clamp(0, 4);
    final done = light ? Colors.white : AppColors.navy900;
    final todo = light ? Colors.white24 : AppColors.border;
    return LayoutBuilder(
      builder: (context, constraints) {
        // Five labels share the width; they shrink on narrow screens.
        final labelWidth = constraints.maxWidth.isFinite
            ? (constraints.maxWidth / 5).clamp(30.0, 58.0)
            : 58.0;
        return Row(
          children: [
            for (var i = 0; i < 5; i++) ...[
              Column(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: i < current
                          ? done
                          : i == current
                          ? AppColors.orange500
                          : (light ? Colors.white10 : Colors.white),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: i <= current ? Colors.transparent : todo,
                        width: 1.5,
                      ),
                    ),
                    child: Icon(
                      i < current ? Icons.check_rounded : _icons[i],
                      size: 16,
                      color: i < current
                          ? (light ? AppColors.navy900 : Colors.white)
                          : i == current
                          ? AppColors.navy950
                          : (light ? Colors.white54 : AppColors.inkSubtle),
                    ),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    width: labelWidth,
                    child: Text(
                      _labels[i],
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: i == current
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: light
                            ? (i <= current ? Colors.white : Colors.white54)
                            : (i <= current
                                  ? AppColors.ink
                                  : AppColors.inkSubtle),
                      ),
                    ),
                  ),
                ],
              ),
              if (i < 4)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: Container(
                      height: 2.5,
                      color: i < current ? done : todo,
                    ),
                  ),
                ),
            ],
          ],
        );
      },
    );
  }
}

/// COD / ThaiQR · Unpaid / ThaiQR · Paid / Prepaid pill.
class PaymentPill extends StatelessWidget {
  final FoodJob job;
  final bool dense;
  const PaymentPill({super.key, required this.job, this.dense = false});

  @override
  Widget build(BuildContext context) {
    final badge = job.paymentBadge;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 8 : 10,
        vertical: dense ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: badge.tone.background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(badge.icon, size: dense ? 12 : 14, color: badge.tone.foreground),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              badge.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: dense ? 11 : 12,
                fontWeight: FontWeight.w800,
                color: badge.tone.foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
