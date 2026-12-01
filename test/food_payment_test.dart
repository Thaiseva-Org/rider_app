import 'package:flutter_test/flutter_test.dart';
import 'package:thaiseva_rider/core/theme/app_colors.dart';
import 'package:thaiseva_rider/features/food_delivery/model/food_job.dart';

FoodJob _job(Map<String, dynamic> extra) =>
    FoodJob.fromMap({'id': 'ORDER1', 'status': 'Preparing', ...extra});

void main() {
  test('ThaiQR is unpaid until admin marks it paid', () {
    final unpaid = _job({'paymentMethod': 'thaiqr', 'paid': false});
    expect(unpaid.awaitingPayment, isTrue);
    expect(unpaid.paymentBadge.label, 'ThaiQR · Unpaid');
    expect(unpaid.paymentBadge.tone, Tone.red);

    final paid = _job({'paymentMethod': 'thaiqr', 'paid': true});
    expect(paid.awaitingPayment, isFalse);
    expect(paid.paymentBadge.label, 'ThaiQR · Paid');
    expect(paid.paymentBadge.tone, Tone.green);
  });

  test('COD stays COD whatever the paid flag says', () {
    final cod = _job({'cod': true, 'paymentMethod': 'cod', 'paid': false});
    expect(cod.awaitingPayment, isFalse);
    expect(cod.paymentBadge.label, 'COD');
  });

  test('older backend without payment fields still shows Prepaid', () {
    final legacy = _job({});
    expect(legacy.awaitingPayment, isFalse);
    expect(legacy.paymentBadge.label, 'Prepaid');
  });
}
