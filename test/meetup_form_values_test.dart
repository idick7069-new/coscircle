import 'package:coscircle/core/models/venue_location.dart';
import 'package:coscircle/core/utils/error_message.dart';
import 'package:coscircle/features/current_event/presentation/meetup_form_values.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

void main() {
  test('new meetup starts at the selected event venue outside Taipei', () {
    final p = initialMeetupPosition(
      venue: const VenueLocation(latitude: 22.5992, longitude: 120.3021),
    );
    expect(p, const LatLng(22.5992, 120.3021));
  });
  test('editing and deliberate map choice retain their coordinates', () {
    const venue = VenueLocation(latitude: 22.5992, longitude: 120.3021);
    expect(
      initialMeetupPosition(
        existing: const LatLng(24, 121),
        draft: const LatLng(23, 120),
        venue: venue,
      ),
      const LatLng(24, 121),
    );
    expect(
      initialMeetupPosition(draft: const LatLng(23, 120), venue: venue),
      const LatLng(23, 120),
    );
  });
  test('missing venue never silently falls back to a fixed Taipei pin', () {
    expect(initialMeetupPosition(), isNull);
  });
  test('invalid raw venue coordinates cannot be silently clamped', () {
    expect(
      initialMeetupPosition(
        venue: const VenueLocation(latitude: 999, longitude: 120),
      ),
      isNull,
    );
    expect(
      initialMeetupPosition(
        venue: const VenueLocation(latitude: 22, longitude: double.nan),
      ),
      isNull,
    );
  });
  test('default is thirty minutes later in an ordinary time slot', () {
    final now = DateTime.parse('2026-12-02T04:00:00Z');
    expect(initialMeetupTime(now), now.add(const Duration(minutes: 30)));
  });
  test('late-night default stays visible on the same Taipei day', () {
    final now = DateTime.parse('2026-12-02T15:50:00Z');
    final value = initialMeetupTime(now)!;
    expect(value, DateTime.parse('2026-12-02T15:59:00Z'));
    expect(meetupTimeValidationMessage(value, now: now), isNull);
  });
  test('last minute cannot silently choose tomorrow or a past minute', () {
    for (final time in ['2026-12-02T15:59:00Z', '2026-12-02T15:59:59Z']) {
      expect(initialMeetupTime(DateTime.parse(time)), isNull);
    }
  });
  test('open form spanning midnight must reject yesterday before sending', () {
    final value = initialMeetupTime(DateTime.parse('2026-12-02T15:50:00Z'))!;
    expect(
      meetupTimeValidationMessage(
        value,
        now: DateTime.parse('2026-12-02T16:00:01Z'),
      ),
      contains('今天'),
    );
  });
  test(
    'new and changed times must be future; editing an unchanged time is safe',
    () {
      final now = DateTime.parse('2026-12-02T04:00:00Z');
      final old = now.subtract(const Duration(minutes: 10));
      expect(meetupTimeValidationMessage(old, now: now), contains('已過'));
      expect(meetupTimeValidationMessage(old, now: now, original: old), isNull);
      expect(
        meetupTimeValidationMessage(
          old.subtract(const Duration(minutes: 5)),
          now: now,
          original: old,
        ),
        contains('已過'),
      );
      expect(
        meetupTimeValidationMessage(
          DateTime.parse('2026-12-02T16:01:00Z'),
          now: now,
        ),
        contains('今天'),
      );
    },
  );
  test('API validation failures provide actionable messages', () {
    for (final code in [
      'invalid_meetup_time',
      'meetup_time_not_today',
      'meetup_time_in_past',
    ]) {
      final request = RequestOptions(path: '/events/1/meetups');
      final error = DioException(
        requestOptions: request,
        response: Response(
          requestOptions: request,
          statusCode: 400,
          data: {'error': code},
        ),
      );
      expect(userFacingError(error), contains('集合時間'));
      expect(userFacingError(error), isNot(contains('500')));
    }
  });
}
