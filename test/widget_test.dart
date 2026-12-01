import 'package:flutter_test/flutter_test.dart';
import 'package:thaiseva_rider/features/food_delivery/model/food_job.dart';
import 'package:thaiseva_rider/features/transport/model/trip.dart';

void main() {
  group('FoodJob', () {
    Map<String, dynamic> job(Map<String, dynamic> extra) => {
      'id': 'ORD1',
      'status': 'Preparing',
      'stage': 'assigned',
      'restaurant': 'Krua Thai',
      'amount': 250,
      'cod': true,
      ...extra,
    };

    test('new assignment until acknowledged', () {
      final j = FoodJob.fromMap(job({}));
      expect(j.isNewAssignment, isTrue);
      expect(j.isInProgress, isFalse);
    });

    test('food ready only when restaurant marks it', () {
      expect(FoodJob.fromMap(job({'stage': 'accepted'})).foodReady, isFalse);
      expect(
        FoodJob.fromMap(
          job({'stage': 'accepted', 'status': 'Ready for pickup'}),
        ).foodReady,
        isTrue,
      );
    });

    test('COD completion needs photo and collection', () {
      final out = {'stage': 'out_for_delivery', 'status': 'Out for Delivery'};
      expect(FoodJob.fromMap(job(out)).canComplete, isFalse);
      expect(
        FoodJob.fromMap(job({...out, 'proofPath': 'p.jpg'})).canComplete,
        isFalse,
      );
      expect(
        FoodJob.fromMap(
          job({
            ...out,
            'proofPath': 'p.jpg',
            'codCollection': {'amount': 250, 'settled': false},
          }),
        ).canComplete,
        isTrue,
      );
    });

    test('prepaid completion needs only the photo', () {
      final j = FoodJob.fromMap(
        job({'cod': false, 'stage': 'out_for_delivery', 'proofPath': 'p.jpg'}),
      );
      expect(j.canComplete, isTrue);
    });
  });

  group('Trip', () {
    test('offers only the next permitted stage', () {
      final t = Trip.fromMap({
        'id': 'B1',
        'status': 'Accepted',
        'stage': 'arrived',
        'assignmentVersion': 2,
      });
      expect(t.nextAction?.action, 'updateStage');
      expect(t.nextAction?.stage, 'trip_started');
    });

    test('no actions on inactive bookings', () {
      final t = Trip.fromMap({
        'id': 'B1',
        'status': 'Cancelled',
        'stage': 'assigned',
      });
      expect(t.nextAction, isNull);
      expect(t.canCollectCash, isFalse);
    });

    test(
      'cash only when authorised with a positive balance and not recorded',
      () {
        final base = {
          'id': 'B1',
          'status': 'Confirmed',
          'stage': 'trip_started',
          'remainingBalance': 500,
        };
        expect(Trip.fromMap(base).canCollectCash, isFalse);
        expect(
          Trip.fromMap({...base, 'cashCollectionAllowed': true}).canCollectCash,
          isTrue,
        );
        expect(
          Trip.fromMap({
            ...base,
            'cashCollectionAllowed': true,
            'cashCollection': {'amount': 500},
          }).canCollectCash,
          isFalse,
        );
      },
    );
  });
}
