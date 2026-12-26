import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thaiseva_rider/core/network/api_client.dart';
import 'package:thaiseva_rider/core/utils/remote_image.dart';
import 'package:thaiseva_rider/features/food_delivery/service/food_jobs_provider.dart';
import 'package:thaiseva_rider/features/food_delivery/service/food_service.dart';
import 'package:thaiseva_rider/features/food_delivery/widget/delivery_sections.dart';

// 1x1 transparent PNG.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);
final _dataUrl = 'data:image/png;base64,${base64Encode(_png)}';

class _FakeFood extends FoodService {
  final String url;
  _FakeFood(this.url) : super(api: RiderApi());
  @override
  Future<({String url, int expiresAt})> imageUrl(String path) async =>
      (url: url, expiresAt: 0);
}

void main() {
  group('remoteImageProvider', () {
    test('decodes data: URLs from the server fallback', () {
      final image = remoteImageProvider(_dataUrl);
      expect(image, isA<MemoryImage>());
      expect((image as MemoryImage).bytes, Uint8List.fromList(_png));
      expect(remoteImageProvider(_dataUrl), same(image)); // cached
    });

    test('signed https URLs stay network images', () {
      expect(
        remoteImageProvider('https://storage.googleapis.com/x.jpg?sig=1'),
        isA<NetworkImage>(),
      );
    });

    test('malformed data URL does not throw', () {
      expect(remoteImageProvider('data:%%%'), isA<NetworkImage>());
    });
  });

  testWidgets('ProofImage shows a data: URL photo', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          foodServiceProvider.overrideWithValue(_FakeFood(_dataUrl)),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 200,
              height: 150,
              child: ProofImage(path: 'foodRiderFiles/r/o/a.png'),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    final image = tester.widget<Image>(find.byType(Image));
    expect(image.image, isA<MemoryImage>());
    expect(find.text('Load photo'), findsNothing);
  });
}
