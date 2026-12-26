import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/launchers.dart';
import '../../../core/utils/photo_picker.dart';
import '../../../core/utils/remote_image.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/feedback_views.dart';
import '../../../core/widgets/status_pill.dart';
import '../model/food_job.dart';
import '../service/delivery_controller.dart';
import '../service/food_jobs_provider.dart';
import 'stage_tracker.dart';

// ─── Pickup ─────────────────────────────────────────────────────

class PickupSection extends StatelessWidget {
  final FoodJob job;
  const PickupSection({super.key, required this.job});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SectionCard(
      icon: Icons.storefront_rounded,
      title: 'Pickup',
      trailing: FoodReadyPill(job: job),
      children: [
        Text(job.restaurant, style: theme.textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(
          job.pickupAddress.isEmpty
              ? 'Address not provided'
              : job.pickupAddress,
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            ActionTile(
              icon: Icons.call_rounded,
              label: 'Call',
              tone: job.restaurantPhone.isEmpty ? Tone.grey : Tone.green,
              onTap: job.restaurantPhone.isEmpty
                  ? () => showAppSnack(
                      context,
                      'Restaurant phone isn\'t shared — use Rider Chat to reach operations.',
                    )
                  : () => Launchers.call(context, job.restaurantPhone),
            ),
            const SizedBox(width: 10),
            ActionTile(
              icon: Icons.near_me_rounded,
              label: 'Open in Maps',
              onTap: () => Launchers.navigate(
                context,
                address: '${job.restaurant} ${job.pickupAddress}',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class FoodReadyPill extends StatelessWidget {
  final FoodJob job;
  const FoodReadyPill({super.key, required this.job});

  @override
  Widget build(BuildContext context) => job.foodReady
      ? const StatusPill(
          'Food ready',
          tone: Tone.green,
          icon: Icons.check_circle_rounded,
        )
      : const StatusPill(
          'Preparing',
          tone: Tone.amber,
          icon: Icons.soup_kitchen_rounded,
        );
}

/// Items + quantities for package verification.
class OrderItemsSection extends StatelessWidget {
  final FoodJob job;
  const OrderItemsSection({super.key, required this.job});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SectionCard(
      icon: Icons.receipt_long_rounded,
      title: 'Verify package',
      tone: Tone.violet,
      trailing: Text('#${job.shortId}', style: theme.textTheme.titleSmall),
      children: [
        if (job.items.isEmpty)
          Text(
            'Match the order number #${job.shortId} on the bag with the restaurant before collecting.',
            style: theme.textTheme.bodySmall,
          )
        else
          for (final item in job.items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.navy50,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${item.quantity}×',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (item.note != null)
                          Text(item.note!, style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

// ─── Delivery ───────────────────────────────────────────────────

class CustomerSection extends StatelessWidget {
  final FoodJob job;
  const CustomerSection({super.key, required this.job});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final coords = latLngOf(job.destination);
    return SectionCard(
      icon: Icons.person_pin_circle_rounded,
      title: 'Deliver to',
      tone: Tone.orange,
      children: [
        Text(job.customer, style: theme.textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(
          job.deliveryAddress.isEmpty
              ? 'Address not provided'
              : job.deliveryAddress,
          style: theme.textTheme.bodyMedium,
        ),
        if (job.deliveryInstructions.isNotEmpty) ...[
          const SizedBox(height: 12),
          MessageBanner(
            job.deliveryInstructions,
            kind: MessageKind.info,
            title: 'Delivery instructions',
            icon: Icons.sticky_note_2_rounded,
          ),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            ActionTile(
              icon: Icons.call_rounded,
              label: 'Call customer',
              tone: Tone.green,
              onTap: () => Launchers.call(context, job.customerPhone),
            ),
            const SizedBox(width: 10),
            ActionTile(
              icon: Icons.near_me_rounded,
              label: 'Open in Maps',
              onTap: () => Launchers.navigate(
                context,
                address: job.deliveryAddress,
                lat: coords?.lat,
                lng: coords?.lng,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ─── Payment ────────────────────────────────────────────────────

/// COD: exact backend amount, read-only, Payment Received → acknowledgement.
/// Prepaid: "Already Paid — Do Not Collect Cash", no collection action.
/// ThaiQR not yet verified by admin: "ThaiQR — Not Paid Yet", no action.
class PaymentSection extends ConsumerWidget {
  final FoodJob job;
  final bool allowCollect;
  const PaymentSection({
    super.key,
    required this.job,
    required this.allowCollect,
  });

  Future<void> _collect(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => _CodAckDialog(amount: job.amount),
    );
    if (confirmed != true || !context.mounted) return;
    final ok = await ref
        .read(deliveryControllerProvider(job.id).notifier)
        .collectCod();
    if (context.mounted) {
      showAppSnack(
        context,
        ok
            ? 'Cash collection recorded.'
            : (ref.read(deliveryControllerProvider(job.id)).error ?? 'Failed'),
        error: !ok,
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final ui = ref.watch(deliveryControllerProvider(job.id));

    if (job.awaitingPayment && !job.cashDue) {
      final method = job.isThaiQr ? 'ThaiQR' : 'Online payment';
      return AppCard(
        color: AppColors.danger50,
        border: const BorderSide(color: AppColors.danger100),
        child: Row(
          children: [
            const IconTile(icon: Icons.qr_code_2_rounded, tone: Tone.red),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$method — Unpaid',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: AppColors.danger700,
                    ),
                  ),
                  Text(
                    '${Formatters.amount(job.amount)} not confirmed yet. '
                    'Operations will mark it paid once the payment is '
                    'verified.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: AppColors.danger700,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (!job.cashDue) {
      final paidBy = switch (job.paymentMethod) {
        'thaiqr' => 'Paid by ThaiQR',
        'card' => 'Paid by card',
        _ => 'Already Paid',
      };
      return AppCard(
        color: AppColors.success50,
        border: const BorderSide(color: AppColors.success100),
        child: Row(
          children: [
            const IconTile(icon: Icons.verified_rounded, tone: Tone.green),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    paidBy,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: AppColors.success700,
                    ),
                  ),
                  Text(
                    'Do not collect cash from the customer.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: AppColors.success700,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final collected = job.codCollection;
    final qrFallback = job.thaiQrCashFallback;
    return AppCard(
      color: collected == null ? AppColors.orange50 : AppColors.success50,
      border: BorderSide(
        color: collected == null ? AppColors.orange100 : AppColors.success100,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (qrFallback && collected == null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.danger50,
                border: Border.all(color: AppColors.danger100),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.qr_code_2_rounded,
                    color: AppColors.danger700,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'ThaiQR payment is not verified by operations yet. '
                      'Collect the amount in cash and record it to complete '
                      'the delivery, or wait until operations verify the '
                      'payment.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.danger700,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              IconTile(
                icon: Icons.payments_rounded,
                tone: collected == null ? Tone.orange : Tone.green,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      collected == null
                          ? (qrFallback
                                ? 'Cash to collect (ThaiQR unverified)'
                                : 'Cash to collect')
                          : 'Cash collected',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      Formatters.amount(collected?.amount ?? job.amount),
                      style: theme.textTheme.headlineMedium?.copyWith(
                        color: collected == null
                            ? AppColors.orange600
                            : AppColors.success700,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.lock_outline_rounded,
                size: 18,
                color: AppColors.inkSubtle,
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (collected != null)
            Text(
              'Recorded ${Formatters.friendly(collected.collectedAt)}'
              '${collected.settled ? ' · handed over to operations' : ' · hand this cash to operations'}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.success700,
              ),
            )
          else ...[
            Text(
              'Collect exactly this amount. You can\'t change it — contact operations if the customer disputes it.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: !allowCollect || ui.busy != null
                    ? null
                    : () => _collect(context, ref),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.orange600,
                ),
                icon: ui.busy == 'cod'
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.price_check_rounded),
                label: Text(
                  allowCollect
                      ? (qrFallback ? 'Cash received' : 'Payment received')
                      : 'Collect after Out for Delivery',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CodAckDialog extends StatefulWidget {
  final num amount;
  const _CodAckDialog({required this.amount});

  @override
  State<_CodAckDialog> createState() => _CodAckDialogState();
}

class _CodAckDialogState extends State<_CodAckDialog> {
  bool _checked = false;

  @override
  Widget build(BuildContext context) {
    final amount = Formatters.amount(widget.amount);
    return AlertDialog(
      icon: const Icon(
        Icons.payments_rounded,
        color: AppColors.orange600,
        size: 34,
      ),
      title: const Text('Confirm cash collection', textAlign: TextAlign.center),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            amount,
            style: Theme.of(context).textTheme.displaySmall
                ?.copyWith(color: AppColors.orange600, fontSize: 34),
          ),
          const SizedBox(height: 12),
          CheckboxListTile(
            value: _checked,
            onChanged: (v) => setState(() => _checked = v ?? false),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(
              'I acknowledge that I collected $amount.',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
          onPressed: _checked ? () => Navigator.pop(context, true) : null,
          child: const Text('Confirm'),
        ),
      ],
    );
  }
}

// ─── Delivery photo ─────────────────────────────────────────────

class ProofPhotoSection extends ConsumerWidget {
  final FoodJob job;
  const ProofPhotoSection({super.key, required this.job});

  Future<void> _pick(BuildContext context, WidgetRef ref) async {
    try {
      final photo = await PhotoPicker.pick(context, title: 'Delivery photo');
      if (photo != null) {
        ref
            .read(deliveryControllerProvider(job.id).notifier)
            .setPhoto(photo.bytes);
      }
    } catch (e) {
      if (context.mounted) showAppSnack(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final ui = ref.watch(deliveryControllerProvider(job.id));
    final controller = ref.read(deliveryControllerProvider(job.id).notifier);
    final uploading = ui.busy == 'upload';

    return SectionCard(
      icon: Icons.photo_camera_rounded,
      title: 'Delivery photo',
      tone: job.proofAttached ? Tone.green : Tone.navy,
      trailing: job.proofAttached
          ? const StatusPill(
              'Uploaded',
              tone: Tone.green,
              icon: Icons.cloud_done_rounded,
            )
          : const StatusPill('Required', tone: Tone.red),
      children: [
        Text(
          'Photograph the package at the handover spot. No faces or private documents.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 14),
        if (ui.photo != null)
          _PhotoFrame(
            overlay: uploading
                ? _UploadOverlay(phase: ui.upload)
                : ui.upload == UploadPhase.done
                ? const _DoneOverlay()
                : null,
            child: Image.memory(ui.photo!, fit: BoxFit.cover),
          )
        else if (job.proofAttached)
          _PhotoFrame(
            overlay: const _DoneOverlay(),
            child: ProofImage(path: job.proofPath!),
          )
        else
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => _pick(context, ref),
            child: Container(
              height: 150,
              decoration: BoxDecoration(
                color: AppColors.navy50,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.navy100, width: 1.5),
              ),
              child: const Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.add_a_photo_rounded,
                    size: 34,
                    color: AppColors.navy700,
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Take or choose photo',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy800,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (ui.upload == UploadPhase.failed && ui.error != null) ...[
          const SizedBox(height: 10),
          MessageBanner(
            'Upload failed: ${ui.error}. Your photo is kept — tap Retry.',
            kind: MessageKind.warning,
          ),
        ],
        if (ui.photo != null && ui.upload != UploadPhase.done) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: uploading ? null : () => _pick(context, ref),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Replace'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: uploading ? null : controller.uploadProof,
                  icon: Icon(
                    ui.upload == UploadPhase.failed
                        ? Icons.replay_rounded
                        : Icons.cloud_upload_rounded,
                    size: 18,
                  ),
                  label: Text(
                    ui.upload == UploadPhase.failed ? 'Retry upload' : 'Upload',
                  ),
                ),
              ),
            ],
          ),
        ] else if (job.proofAttached) ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _pick(context, ref),
              icon: const Icon(Icons.swap_horiz_rounded, size: 18),
              label: const Text('Replace photo'),
            ),
          ),
        ],
      ],
    );
  }
}

class _PhotoFrame extends StatelessWidget {
  final Widget child;
  final Widget? overlay;
  const _PhotoFrame({required this.child, this.overlay});

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(18),
    child: AspectRatio(
      aspectRatio: 4 / 3,
      child: Stack(fit: StackFit.expand, children: [child, ?overlay]),
    ),
  );
}

class _UploadOverlay extends StatelessWidget {
  final UploadPhase phase;
  const _UploadOverlay({required this.phase});

  @override
  Widget build(BuildContext context) => Container(
    color: Colors.black45,
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(
          width: 120,
          child: LinearProgressIndicator(
            value: phase == UploadPhase.linking ? 0.85 : null,
            color: AppColors.orange500,
            backgroundColor: Colors.white24,
            minHeight: 5,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          phase == UploadPhase.linking
              ? 'Linking to order…'
              : 'Uploading securely…',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}

class _DoneOverlay extends StatelessWidget {
  const _DoneOverlay();

  @override
  Widget build(BuildContext context) => const Align(
    alignment: Alignment.topRight,
    child: Padding(
      padding: EdgeInsets.all(10),
      child: StatusPill(
        'Verified upload',
        tone: Tone.green,
        icon: Icons.check_circle_rounded,
      ),
    ),
  );
}

/// Loads a private proof photo through a five-minute signed URL.
class ProofImage extends ConsumerStatefulWidget {
  final String path;
  const ProofImage({super.key, required this.path});

  @override
  ConsumerState<ProofImage> createState() => _ProofImageState();
}

class _ProofImageState extends ConsumerState<ProofImage> {
  late Future<String> _url = _load();

  Future<String> _load() async =>
      (await ref.read(foodServiceProvider).imageUrl(widget.path)).url;

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: _url,
    builder: (context, snap) {
      if (snap.hasError) {
        return _Placeholder(onRetry: () => setState(() => _url = _load()));
      }
      if (!snap.hasData) {
        return const ColoredBox(color: AppColors.navy50, child: LoadingView());
      }
      return Image(
        image: remoteImageProvider(snap.data!),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) =>
            _Placeholder(onRetry: () => setState(() => _url = _load())),
      );
    },
  );
}

class _Placeholder extends StatelessWidget {
  final VoidCallback onRetry;
  const _Placeholder({required this.onRetry});

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppColors.navy50,
    child: Center(
      child: TextButton.icon(
        onPressed: onRetry,
        icon: const Icon(Icons.refresh_rounded),
        label: const Text('Load photo'),
      ),
    ),
  );
}

// ─── Review before final acknowledgement ────────────────────────

Future<bool> showDeliveryReview(
  BuildContext context,
  FoodJob job,
  Uint8List? localPhoto,
) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (context) {
      final theme = Theme.of(context);
      Widget row(String label, Widget value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppColors.inkMuted,
                ),
              ),
            ),
            value,
          ],
        ),
      );
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Review delivery', style: theme.textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text(
                'Check everything before you acknowledge. This can\'t be undone.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              row(
                'Order',
                Text('#${job.shortId}', style: theme.textTheme.titleMedium),
              ),
              row(
                'Customer',
                Text(job.customer, style: theme.textTheme.titleSmall),
              ),
              row(
                'Payment',
                job.cod
                    ? StatusPill(
                        'COD collected · ${Formatters.amount(job.codCollection?.amount ?? job.amount)}',
                        tone: Tone.green,
                      )
                    : PaymentPill(job: job),
              ),
              row(
                'Delivery photo',
                const StatusPill(
                  'Uploaded',
                  tone: Tone.green,
                  icon: Icons.check_rounded,
                ),
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: SizedBox(
                  height: 150,
                  child: localPhoto != null
                      ? Image.memory(localPhoto, fit: BoxFit.cover)
                      : (job.proofPath != null
                            ? ProofImage(path: job.proofPath!)
                            : const SizedBox()),
                ),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: () => Navigator.pop(context, true),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.success600,
                ),
                icon: const Icon(Icons.task_alt_rounded),
                label: const Text('Acknowledge delivery'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Go back'),
              ),
            ],
          ),
        ),
      );
    },
  );
  return result ?? false;
}
