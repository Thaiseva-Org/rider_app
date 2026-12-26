import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thaiseva_rider/core/maps/rider_location.dart';
import 'package:thaiseva_rider/features/auth/service/auth_provider.dart';
import 'package:thaiseva_rider/features/food_delivery/model/food_job.dart';
import 'package:thaiseva_rider/features/food_delivery/screen/food_job_screen.dart';
import 'package:thaiseva_rider/features/food_delivery/service/food_jobs_provider.dart';

class _Jobs extends FoodJobsNotifier {
  _Jobs(this.jobs);
  final List<FoodJob> jobs;
  @override
  Future<List<FoodJob>> build() async => jobs;
  @override
  Future<void> refresh() async {}
}

FoodJob _job(Map<String, dynamic> extra) => FoodJob.fromMap({
  'id': 'ORDER123456',
  'status': 'Out for Delivery',
  'stage': 'out_for_delivery',
  'restaurant': 'Baan Somtum Original',
  'pickup': 'Sukhumvit Soi 11, Khlong Toei Nuea, Watthana, Bangkok',
  'location': 'Asok Tower, 23rd floor, Sukhumvit 21',
  'customer': 'Khun Dao',
  'amount': 1250.5,
  'paymentMethod': 'thaiqr',
  'paid': false,
  ...extra,
});

void main() {
  final cases = <String, FoodJob>{
    'ThaiQR unverified, out for delivery': _job({}),
    'ThaiQR unverified, cash collected': _job({
      'codCollection': {'amount': 1250.5, 'settled': false},
    }),
    'ThaiQR unverified, accepted': _job({
      'stage': 'accepted',
      'status': 'Preparing',
    }),
    'New assignment with a prep time': _job({
      'stage': 'assigned',
      'status': 'Preparing',
      'prepMinutes': 20,
      'estimatedReadyAt': DateTime.now()
          .add(const Duration(minutes: 15))
          .millisecondsSinceEpoch,
    }),
    'COD out for delivery': _job({'cod': true, 'paymentMethod': 'cod'}),
    'ThaiQR verified': _job({'paid': true}),
  };

  for (final width in [320.0, 360.0]) {
    for (final entry in cases.entries) {
      testWidgets('order screen renders at ${width.toInt()}px: ${entry.key}', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width * 3, 800 * 3);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final job = entry.value;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              riderUidProvider.overrideWithValue(''),
              foodJobsProvider.overrideWith(() => _Jobs([job])),
              riderLocationProvider.overrideWith(
                (ref) => Stream.value(
                  const RiderLocation.unavailable(LocationIssue.denied),
                ),
              ),
            ],
            child: MaterialApp(home: FoodJobScreen(orderId: job.id)),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        // Scroll through the whole page so every section lays out.
        await tester.drag(find.byType(ListView), const Offset(0, -3000));
        await tester.pump();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
