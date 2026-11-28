import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/app_services.dart';
import '../../../core/network/api_client.dart';
import '../../../core/storage/pending_store.dart';
import '../../../core/utils/formatters.dart';
import '../../auth/service/auth_provider.dart';
import '../model/food_job.dart';
import 'food_jobs_provider.dart';

enum UploadPhase { idle, uploading, linking, done, failed }

@immutable
class DeliveryUiState {
  /// Action currently running ('acknowledge', 'cod', 'complete', …).
  final String? busy;
  final String? error;

  /// Delivery photo the rider picked (kept across recoverable errors).
  final Uint8List? photo;
  final UploadPhase upload;

  /// `complete` was sent but not confirmed — show Pending / Retry.
  final bool completionPending;

  /// Decline / problem report sent to Food admin through Rider Chat.
  final bool declineSent;

  const DeliveryUiState({
    this.busy,
    this.error,
    this.photo,
    this.upload = UploadPhase.idle,
    this.completionPending = false,
    this.declineSent = false,
  });

  DeliveryUiState copyWith({
    String? Function()? busy,
    String? Function()? error,
    Uint8List? Function()? photo,
    UploadPhase? upload,
    bool? completionPending,
    bool? declineSent,
  }) => DeliveryUiState(
    busy: busy != null ? busy() : this.busy,
    error: error != null ? error() : this.error,
    photo: photo != null ? photo() : this.photo,
    upload: upload ?? this.upload,
    completionPending: completionPending ?? this.completionPending,
    declineSent: declineSent ?? this.declineSent,
  );
}

/// Drives one Food order through the rider workflow:
/// Acknowledge → Food Received → Out for Delivery → COD → Photo → Acknowledge Delivery.
///
/// Every step waits for server confirmation; nothing shows success early.
final deliveryControllerProvider = NotifierProvider.autoDispose
    .family<DeliveryController, DeliveryUiState, String>(
      DeliveryController.new,
    );

class DeliveryController extends Notifier<DeliveryUiState> {
  DeliveryController(this.orderId);
  final String orderId;

  String get _uid => ref.read(riderUidProvider);
  String get _completeKey => 'food:complete:$orderId';
  String get _proofKey => 'food:proof:$orderId';
  String get _declineKey => 'food:decline:$orderId';

  @override
  DeliveryUiState build() {
    ref.watch(riderUidProvider);
    unawaited(_restore());
    return const DeliveryUiState();
  }

  /// Pending completion / decline survive app restarts.
  Future<void> _restore() async {
    final uid = _uid;
    if (uid.isEmpty) return;
    final complete = await PendingStore.get(uid, _completeKey);
    final decline = await PendingStore.get(uid, _declineKey);
    if (!ref.mounted) return;
    state = state.copyWith(
      completionPending: complete != null && complete['sent'] == true,
      declineSent: decline != null && decline['confirmed'] == true,
    );
  }

  FoodJob? get _job => ref.read(foodJobProvider(orderId));

  Future<void> _refresh() => ref.read(foodJobsProvider.notifier).refresh();

  /// Runs [body] with busy/error handling. Returns true on success.
  Future<bool> _run(String name, Future<void> Function() body) async {
    if (state.busy != null) return false;
    state = state.copyWith(busy: () => name, error: () => null);
    try {
      await body();
      if (ref.mounted) state = state.copyWith(busy: () => null);
      return true;
    } on ApiException catch (e) {
      if (!ref.mounted) return false;
      state = state.copyWith(busy: () => null, error: () => e.message);
      if (e.isUnauthenticated) {
        unawaited(ref.read(authProvider.notifier).handleUnauthenticated());
      } else if (e.isPermissionDenied || e.isStale) {
        // Reassigned / cancelled / not ready: refresh and drop stale actions.
        unawaited(_refresh());
      }
      return false;
    } catch (e) {
      if (ref.mounted) {
        state = state.copyWith(busy: () => null, error: () => e.toString());
      }
      return false;
    }
  }

  void clearError() => state = state.copyWith(error: () => null);

  // ─── 1. Assignment ──────────────────────────────────────────

  Future<bool> acknowledge() => _run('acknowledge', () async {
    // One active delivery per rider. The Food backend does not enforce
    // this yet, so the app blocks a second acknowledgement.
    final active = ref.read(activeFoodJobProvider);
    if (active != null && active.id != orderId) {
      throw ApiException(
        'Finish order ${Formatters.orderId(active.id)} before acknowledging another assignment.',
        code: 'busy',
      );
    }
    await ref.read(foodServiceProvider).setStage(orderId, 'accepted');
    await _refresh();
  });

  /// "Unable to Take Assignment". The Food backend has no decline action, so
  /// the reason goes to Food admin as an order-linked Rider Chat message;
  /// admin then reassigns from the dashboard.
  Future<bool> decline(String reason) => _run('decline', () async {
    final text = '⚠️ Unable to take assignment\nReason: $reason';
    var pending = await PendingStore.get(_uid, _declineKey);
    if (pending == null || pending['text'] != text) {
      pending = {'messageId': RiderApi.newId('decline'), 'text': text};
      await PendingStore.put(_uid, _declineKey, pending);
    }
    await ref
        .read(appServicesProvider)
        .foodChat
        .send(
          messageId: pending['messageId'] as String,
          text: pending['text'] as String,
          orderId: orderId,
        );
    await PendingStore.put(_uid, _declineKey, {...pending, 'confirmed': true});
    if (ref.mounted) state = state.copyWith(declineSent: true);
  });

  // ─── 2–3. Pickup & dispatch ─────────────────────────────────

  Future<bool> foodReceived() => _run('picked_up', () async {
    await ref.read(foodServiceProvider).setStage(orderId, 'picked_up');
    await _refresh();
  });

  Future<bool> outForDelivery() => _run('out_for_delivery', () async {
    await ref.read(foodServiceProvider).setStage(orderId, 'out_for_delivery');
    await _refresh();
  });

  // ─── 4. COD ─────────────────────────────────────────────────

  /// Idempotent on the server (`alreadyApplied`), so a retry never records
  /// a second collection. The amount always comes from the backend.
  Future<bool> collectCod() => _run('cod', () async {
    final job = _job;
    if (job == null || !job.cod) {
      throw const ApiException('This order is not cash on delivery.');
    }
    await ref.read(foodServiceProvider).collectCod(orderId, job.amount);
    await _refresh();
  });

  // ─── 5. Delivery photo ──────────────────────────────────────

  void setPhoto(Uint8List bytes) {
    // A new photo replaces any earlier upload that was never attached.
    unawaited(PendingStore.remove(_uid, _proofKey));
    state = state.copyWith(
      photo: () => bytes,
      upload: UploadPhase.idle,
      error: () => null,
    );
  }

  void clearPhoto() =>
      state = state.copyWith(photo: () => null, upload: UploadPhase.idle);

  /// Upload → attach. An uploaded-but-unattached path is persisted so a
  /// retry only re-runs `attachProof` instead of uploading again.
  Future<bool> uploadProof() async {
    if (state.busy != null) return false;
    final uid = _uid;
    final photo = state.photo;
    final saved = await PendingStore.get(uid, _proofKey);
    if (photo == null && saved == null) {
      state = state.copyWith(
        error: () => 'Take or choose a delivery photo first.',
      );
      return false;
    }
    state = state.copyWith(
      busy: () => 'upload',
      error: () => null,
      upload: UploadPhase.uploading,
    );
    try {
      final service = ref.read(foodServiceProvider);
      var path = saved?['path'] as String?;
      if (path == null) {
        path = await service.uploadProof(orderId, photo!);
        await PendingStore.put(uid, _proofKey, {'path': path});
      }
      if (ref.mounted) state = state.copyWith(upload: UploadPhase.linking);
      await service.attachProof(orderId, path);
      await PendingStore.remove(uid, _proofKey);
      await _refresh();
      if (ref.mounted) {
        state = state.copyWith(busy: () => null, upload: UploadPhase.done);
      }
      return true;
    } on ApiException catch (e) {
      // A rejected path (e.g. order closed) cannot be reused.
      if (e.isPermissionDenied) await PendingStore.remove(uid, _proofKey);
      if (ref.mounted) {
        state = state.copyWith(
          busy: () => null,
          upload: UploadPhase.failed,
          error: () => e.message,
        );
      }
      if (e.isPermissionDenied || e.isStale) unawaited(_refresh());
      return false;
    }
  }

  // ─── 6. Final acknowledgement ───────────────────────────────

  /// `complete` with a persisted idempotency key: retries after a timeout
  /// or restart reuse the same key, so delivery is never completed twice.
  Future<bool> acknowledgeDelivery() async {
    final ok = await _run('complete', () async {
      final uid = _uid;
      final pending = await PendingStore.getOrCreate(
        uid,
        _completeKey,
        () => {'idempotencyKey': RiderApi.newId('deliver')},
      );
      await PendingStore.put(uid, _completeKey, {...pending, 'sent': true});
      if (ref.mounted) state = state.copyWith(completionPending: true);
      try {
        await ref
            .read(foodServiceProvider)
            .complete(orderId, pending['idempotencyKey'] as String);
      } on ApiException catch (e) {
        // Definitive rejections (missing photo/COD, order closed) need a new
        // intentional attempt; transient failures keep the same key.
        if (!e.isTransient) {
          await PendingStore.remove(uid, _completeKey);
          if (ref.mounted) state = state.copyWith(completionPending: false);
        }
        rethrow;
      }
      await PendingStore.remove(uid, _completeKey);
      await PendingStore.remove(uid, _proofKey);
      if (ref.mounted) state = state.copyWith(completionPending: false);
      await _refresh();
    });
    return ok;
  }

  // ─── Report problem ─────────────────────────────────────────

  /// Operations alert through order-linked Rider Chat; never finalises the
  /// delivery (customer unavailable, COD refusal …).
  Future<bool> reportProblem(String reason) => _run('report', () async {
    final key = 'food:issue:$orderId';
    final text = '🚩 Problem reported\n$reason';
    var pending = await PendingStore.get(_uid, key);
    if (pending == null || pending['text'] != text) {
      pending = {'messageId': RiderApi.newId('issue'), 'text': text};
      await PendingStore.put(_uid, key, pending);
    }
    await ref
        .read(appServicesProvider)
        .foodChat
        .send(
          messageId: pending['messageId'] as String,
          text: text,
          orderId: orderId,
        );
    await PendingStore.remove(_uid, key);
  });
}
