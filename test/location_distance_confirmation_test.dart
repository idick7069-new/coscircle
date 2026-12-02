import 'package:coscircle/core/models/venue_location.dart';
import 'package:coscircle/features/current_event/presentation/widgets/location_distance_confirmation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const venue = VenueLocation(latitude: 25, longitude: 121);
  test(
    'near venue passes; over one kilometer and unknown venue need consent',
    () {
      expect(
        needsLocationDistanceConfirmation(
          latitude: 25.001,
          longitude: 121,
          venue: venue,
        ),
        false,
      );
      expect(
        needsLocationDistanceConfirmation(
          latitude: 25.02,
          longitude: 121,
          venue: venue,
        ),
        true,
      );
      expect(
        needsLocationDistanceConfirmation(
          latitude: 25,
          longitude: 121,
          venue: null,
        ),
        true,
      );
      expect(
        VenueLocation.fromJson({
          'status': 'success',
          'latitude': 200,
          'longitude': 121,
        }),
        isNull,
      );
      expect(
        VenueLocation.fromJson({
          'status': 'unavailable',
          'latitude': 25,
          'longitude': 121,
        }),
        isNull,
      );
    },
  );

  for (final action in ['取消', '仍要分享', 'dismiss', 'near', 'unknown']) {
    testWidgets('consent gates location upload: $action', (tester) async {
      var uploads = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () async {
                  if (await confirmLocationDistance(
                    context,
                    latitude: action == 'near' ? 25 : 25.02,
                    longitude: 121,
                    venue: action == 'unknown' ? null : venue,
                  )) {
                    uploads++;
                  }
                },
                child: const Text('分享'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('分享'));
      await tester.pumpAndSettle();
      if (action == 'near') {
        expect(find.byType(AlertDialog), findsNothing);
        expect(uploads, 1);
        return;
      }
      expect(uploads, 0);
      expect(
        find.text(
          action == 'unknown'
              ? '目前無法確認與活動地點的距離，是否仍要分享位置？'
              : '您現在距離活動地點有點距離，是否要分享位置？',
        ),
        findsOneWidget,
      );
      if (action == 'dismiss') {
        await tester.tapAt(const Offset(2, 2));
      } else {
        await tester.tap(find.text(action == 'unknown' ? '仍要分享' : action));
      }
      await tester.pumpAndSettle();
      expect(uploads, action == '仍要分享' || action == 'unknown' ? 1 : 0);
    });
  }
}
