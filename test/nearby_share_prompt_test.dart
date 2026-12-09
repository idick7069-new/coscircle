import 'package:coscircle/features/current_event/presentation/nearby_share_prompt.dart';
import 'package:coscircle/core/models/venue_location.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Position fix(DateTime now, {double latitude = 25, double accuracy = 10}) =>
    Position(
      latitude: latitude,
      longitude: 121,
      timestamp: now,
      accuracy: accuracy,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
void main() {
  test('only a fresh and reliable fix within venue range qualifies', () {
    final now = DateTime(2026, 12, 9);
    const venue = VenueLocation(latitude: 25, longitude: 121);
    expect(isReliablyNearVenue(fix(now), venue, now), true);
    expect(isReliablyNearVenue(fix(now, latitude: 26), venue, now), false);
    expect(isReliablyNearVenue(fix(now, accuracy: 500), venue, now), false);
    expect(
      isReliablyNearVenue(
        fix(now.subtract(const Duration(minutes: 2))),
        venue,
        now,
      ),
      false,
    );
    expect(isReliablyNearVenue(fix(now), null, now), false);
  });
  test(
    'once per account, event day and date, including parallel claims and app restart',
    () async {
      SharedPreferences.setMockInitialValues({});
      Future<bool> claim(
        NearbySharePromptGate gate, {
        String user = '1',
        int day = 1,
        String date = '2026-12-09',
      }) =>
          gate.claim(userId: user, eventId: 'event', dayIndex: day, date: date);
      final gate = NearbySharePromptGate();
      expect(await Future.wait([claim(gate), claim(gate)]), [true, false]);
      expect(await claim(NearbySharePromptGate()), false);
      expect(await claim(gate, user: '2'), true);
      expect(await claim(gate, day: 2), true);
      expect(await claim(gate, date: '2026-12-10'), true);
    },
  );
}
