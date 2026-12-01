import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Loops the new-order chime (plus a short vibration) while a new-order
/// pop-up is waiting for the rider. Safe to call [start] / [stop] repeatedly.
class OrderAlarm {
  static const _asset = 'sounds/new_order.wav';

  /// Android: plays on the ringtone stream, so it follows the rider's ring
  /// volume instead of media volume. iOS: plays even with the silent switch
  /// on, like a ringing call, and lowers other audio while it rings.
  static final _context = AudioContext(
    android: const AudioContextAndroid(
      contentType: AndroidContentType.sonification,
      usageType: AndroidUsageType.notificationRingtone,
      audioFocus: AndroidAudioFocus.gainTransientMayDuck,
    ),
    iOS: AudioContextIOS(
      category: AVAudioSessionCategory.playback,
      options: const {AVAudioSessionOptions.duckOthers},
    ),
  );

  AudioPlayer? _player;
  Timer? _buzz;
  bool _ringing = false;

  bool get isRinging => _ringing;

  Future<void> start() async {
    if (_ringing) return;
    _ringing = true;
    unawaited(HapticFeedback.vibrate());
    _buzz = Timer.periodic(
      const Duration(seconds: 2),
      (_) => HapticFeedback.vibrate(),
    );
    try {
      final player = _player ??= AudioPlayer(playerId: 'new_order_alarm');
      await player.setAudioContext(_context);
      await player.setReleaseMode(ReleaseMode.loop);
      if (!_ringing) return;
      await player.play(AssetSource(_asset), volume: 1);
      // stop() may have run while play() was starting.
      if (!_ringing) await player.stop();
    } catch (e) {
      debugPrint('Order alarm failed to play: $e');
    }
  }

  Future<void> stop() async {
    if (!_ringing) return;
    _ringing = false;
    _buzz?.cancel();
    _buzz = null;
    try {
      await _player?.stop();
    } catch (e) {
      debugPrint('Order alarm failed to stop: $e');
    }
  }

  Future<void> dispose() async {
    await stop();
    await _player?.dispose();
    _player = null;
  }
}

final orderAlarmProvider = Provider<OrderAlarm>((ref) {
  final alarm = OrderAlarm();
  ref.onDispose(alarm.dispose);
  return alarm;
});
