import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/models/venue_location.dart';

bool isReliablyNearVenue(
  Position position,
  VenueLocation? venue,
  DateTime now,
) {
  if (venue == null ||
      !position.latitude.isFinite ||
      !position.longitude.isFinite ||
      position.latitude.abs() > 90 ||
      position.longitude.abs() > 180 ||
      position.accuracy < 0 ||
      position.accuracy > 200 ||
      !position.accuracy.isFinite ||
      position.timestamp.isBefore(now.subtract(const Duration(seconds: 45))) ||
      position.timestamp.isAfter(now.add(const Duration(seconds: 5)))) {
    return false;
  }
  return Geolocator.distanceBetween(
            position.latitude,
            position.longitude,
            venue.latitude,
            venue.longitude,
          ) +
          position.accuracy <=
      1000;
}

class NearbySharePromptGate {
  static final _claiming = <String>{};
  Future<bool> claim({
    required String userId,
    required String eventId,
    required int dayIndex,
    required String date,
  }) async {
    final key = 'nearby-share:v1:$userId:$eventId:$dayIndex:$date';
    if (!_claiming.add(key)) return false;
    try {
      final preferences = await SharedPreferences.getInstance();
      if (preferences.getBool(key) == true) return false;
      return await preferences.setBool(key, true);
    } finally {
      _claiming.remove(key);
    }
  }
}
