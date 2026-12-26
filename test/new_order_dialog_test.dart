import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thaiseva_rider/features/auth/service/auth_provider.dart';
import 'package:thaiseva_rider/features/food_delivery/model/food_job.dart';
import 'package:thaiseva_rider/features/notifications/service/new_order_alerts_provider.dart';
import 'package:thaiseva_rider/features/notifications/service/order_alarm.dart';
import 'package:thaiseva_rider/features/notifications/widget/new_order_dialog.dart';

class _FakeAlarm extends OrderAlarm {
  int stops = 0;
  @override
  Future<void> start() async {}
  @override
  Future<void> stop() async => stops++;
}

void main() {
  final job = FoodJob.fromMap({
    'id': 'ORDER123456',
    'status': 'Preparing',
    'stage': 'assigned',
    'restaurant': 'Baan Somtum',
    'pickup': 'Sukhumvit 11',
    'location': 'Asok Tower',
    'customer': 'Khun Dao',
    'amount': 250,
    'cod': true,
    'estimatedReadyAt': DateTime.now()
        .add(const Duration(minutes: 14, seconds: 30))
        .millisecondsSinceEpoch,
  });

  testWidgets('new order pop-up shows details and closes with ✕', (
    tester,
  ) async {
    final alarm = _FakeAlarm();
    var closed = false;
    NewOrderAlert? result;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          riderUidProvider.overrideWithValue('rider-1'),
          orderAlarmProvider.overrideWithValue(alarm),
          pendingOrderAlertsProvider.overrideWith((ref) {
            final dismissed = ref.watch(dismissedOrderAlertsProvider);
            return [NewOrderAlert.food(job)]
                .where((a) => !dismissed.contains(a.key))
                .toList();
          }),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showNewOrderDialog(
                    context,
                    NewOrderAlert.food(job),
                  );
                  closed = true;
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    // The ringing icon animates forever, so pump instead of settling.
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('NEW FOOD ORDER'), findsOneWidget);
    expect(find.text('Baan Somtum'), findsOneWidget);
    expect(find.textContaining('Pick up in 14:'), findsOneWidget);
    expect(find.text('Acknowledge'), findsOneWidget);
    expect(find.byTooltip('Close'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    expect(find.text('NEW FOOD ORDER'), findsNothing);
    expect(closed, isTrue);
    expect(result, isNull);
    expect(alarm.stops, 1);
  });
}
