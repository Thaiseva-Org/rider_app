import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thaiseva_rider/features/food_delivery/model/food_job.dart';
import 'package:thaiseva_rider/features/food_delivery/service/pickup_clock.dart';
import 'package:thaiseva_rider/features/food_delivery/widget/pickup_countdown.dart';

FoodJob _job(Map<String, dynamic> extra) =>
    FoodJob.fromMap({'id': 'ORDER1', 'status': 'Preparing', ...extra});

void main() {
  test('pickup deadline is 20 minutes after acknowledgement', () {
    final at = DateTime(2026, 12, 2, 10, 0);
    final job = _job({
      'stage': 'accepted',
      'timeline': [
        {'stage': 'accepted', 'at': at.toIso8601String()},
      ],
    });
    expect(PickupClock.deadline(job), at.add(const Duration(minutes: 20)));
  });

  test('restaurant ready time counts from assignment until pickup', () {
    final ready = DateTime.now().add(const Duration(minutes: 15));
    DateTime? at(String stage) => PickupClock.deadline(
      _job({'stage': stage, 'estimatedReadyAt': ready.millisecondsSinceEpoch}),
    );
    for (final stage in ['assigned', 'accepted']) {
      expect(
        at(stage)?.millisecondsSinceEpoch,
        ready.millisecondsSinceEpoch,
        reason: stage,
      );
    }
    expect(at('picked_up'), isNull);
    expect(at('out_for_delivery'), isNull);
  });

  testWidgets('time added by the restaurant extends the countdown', (
    tester,
  ) async {
    Future<void> pump(int minutes) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PickupCountdownPill(
            job: _job({
              'stage': 'assigned',
              'estimatedReadyAt': DateTime.now()
                  .add(Duration(minutes: minutes, seconds: 30))
                  .millisecondsSinceEpoch,
            }),
          ),
        ),
      ),
    );
    await pump(5);
    expect(find.textContaining('Pick up in 05:'), findsOneWidget);
    await pump(15);
    expect(find.textContaining('Pick up in 15:'), findsOneWidget);
  });

  test('no default timer before acknowledgement or after pickup', () {
    expect(PickupClock.deadline(_job({'stage': 'assigned'})), isNull);
    expect(
      PickupClock.deadline(
        _job({
          'stage': 'picked_up',
          'timeline': [
            {'stage': 'accepted', 'at': DateTime.now().toIso8601String()},
          ],
        }),
      ),
      isNull,
    );
  });

  test('falls back to the time acknowledged on this device', () {
    PickupClock.markAcknowledged('LOCAL1');
    final job = FoodJob.fromMap({
      'id': 'LOCAL1',
      'status': 'Preparing',
      'stage': 'accepted',
    });
    final left = PickupClock.deadline(job)!.difference(DateTime.now());
    expect(left.inMinutes, inInclusiveRange(19, 20));
  });

  testWidgets('countdown pill shows time left, then lateness', (tester) async {
    Future<void> pump(DateTime acknowledged) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PickupCountdownPill(
            job: _job({
              'stage': 'accepted',
              'timeline': [
                {'stage': 'accepted', 'at': acknowledged.toIso8601String()},
              ],
            }),
          ),
        ),
      ),
    );

    await pump(DateTime.now().subtract(const Duration(minutes: 5)));
    expect(find.textContaining('Pick up in 1'), findsOneWidget);

    await pump(DateTime.now().subtract(const Duration(minutes: 25)));
    expect(find.textContaining('Pickup late 0'), findsOneWidget);
  });
}
