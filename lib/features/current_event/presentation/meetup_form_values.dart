import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../core/models/meetup_point.dart';
import '../../../core/models/venue_location.dart';

LatLng? initialMeetupPosition({
  LatLng? existing,
  LatLng? draft,
  VenueLocation? venue,
}) {
  if (existing == null &&
      draft == null &&
      venue != null &&
      (!venue.latitude.isFinite ||
          !venue.longitude.isFinite ||
          venue.latitude.abs() > 90 ||
          venue.longitude.abs() > 180)) {
    return null;
  }
  final position =
      existing ??
      draft ??
      (venue == null ? null : LatLng(venue.latitude, venue.longitude));
  if (position == null ||
      !position.latitude.isFinite ||
      !position.longitude.isFinite ||
      position.latitude.abs() > 90 ||
      position.longitude.abs() > 180) {
    return null;
  }
  return position;
}

/// Defaults remain within today in Taipei; never silently create tomorrow's pin.
DateTime? initialMeetupTime(DateTime now) {
  final local = taipeiDateTime(now);
  final lastMinute = DateTime.utc(local.year, local.month, local.day, 15, 59);
  if (!lastMinute.isAfter(now)) return null;
  final suggested = now.toUtc().add(const Duration(minutes: 30));
  return suggested.isAfter(lastMinute) ? lastMinute : suggested;
}

String? meetupTimeValidationMessage(
  DateTime value, {
  required DateTime now,
  DateTime? original,
}) {
  final day = taipeiDateTime(value);
  final today = taipeiDateTime(now);
  if (day.year != today.year ||
      day.month != today.month ||
      day.day != today.day) {
    return '集合時間必須是今天，請重新選擇';
  }
  if (!value.isAfter(now) &&
      (original == null || !value.isAtSameMomentAs(original))) {
    return '集合時間已過，請選擇今天稍後的時間';
  }
  return null;
}
