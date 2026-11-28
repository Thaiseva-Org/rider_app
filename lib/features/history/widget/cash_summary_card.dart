import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/status_pill.dart';

/// Total collected / handed over / outstanding.
class CashSummaryCard extends StatelessWidget {
  final num collected;
  final num handedOver;
  final num outstanding;
  final String note;

  const CashSummaryCard({
    super.key,
    required this.collected,
    required this.handedOver,
    required this.outstanding,
    required this.note,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final progress = collected <= 0
        ? 0.0
        : (handedOver / collected).clamp(0.0, 1.0).toDouble();
    Widget figure(String label, num value, Color color) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Colors.white60,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              Formatters.money(value),
              style: theme.textTheme.titleLarge?.copyWith(
                color: color,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );

    return AppCard(
      gradient: AppColors.heroGradient,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.account_balance_wallet_rounded,
                color: AppColors.orange500,
              ),
              SizedBox(width: 8),
              Text(
                'CASH SUMMARY',
                style: TextStyle(
                  color: Colors.white70,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            'Outstanding with you',
            style: TextStyle(
              color: Colors.white70,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            Formatters.amount(outstanding),
            style: theme.textTheme.headlineMedium?.copyWith(
              color: outstanding > 0 ? AppColors.orange500 : Colors.white,
            ),
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 7,
              color: AppColors.success500,
              backgroundColor: Colors.white12,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              figure('Total collected', collected, Colors.white),
              figure('Handed over', handedOver, AppColors.success500),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            note,
            style: const TextStyle(
              color: Colors.white54,
              fontSize: 11.5,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class SettlementRow extends StatelessWidget {
  final String reference;
  final num amount;
  final dynamic collectedAt;
  final bool settled;
  final dynamic settledAt;

  const SettlementRow({
    super.key,
    required this.reference,
    required this.amount,
    required this.collectedAt,
    required this.settled,
    required this.settledAt,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderSoft),
      ),
      child: Row(
        children: [
          IconTile(
            icon: settled ? Icons.check_rounded : Icons.payments_rounded,
            tone: settled ? Tone.green : Tone.orange,
            size: 38,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(reference, style: theme.textTheme.titleSmall),
                Text(
                  settled
                      ? 'Handed over ${Formatters.friendly(settledAt)}'
                      : 'Collected ${Formatters.friendly(collectedAt)}',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                Formatters.amount(amount),
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 3),
              StatusPill(
                settled ? 'Settled' : 'Pending',
                tone: settled ? Tone.green : Tone.orange,
                dense: true,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
