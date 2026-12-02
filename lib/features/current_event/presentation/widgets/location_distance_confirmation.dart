import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../../../core/models/venue_location.dart';

const locationShareWarningDistanceMeters = 1000.0;

bool needsLocationDistanceConfirmation({
  required double latitude,
  required double longitude,
  required VenueLocation? venue,
}) {
  if (venue == null) return true;
  return Geolocator.distanceBetween(
        latitude,
        longitude,
        venue.latitude,
        venue.longitude,
      ) >
      locationShareWarningDistanceMeters;
}

Future<bool> confirmLocationDistance(
  BuildContext context, {
  required double latitude,
  required double longitude,
  required VenueLocation? venue,
}) async {
  if (!needsLocationDistanceConfirmation(
    latitude: latitude,
    longitude: longitude,
    venue: venue,
  )) {
    return true;
  }
  return await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.location_on_outlined),
          title: const Text('確認分享位置'),
          content: Text(
            venue == null
                ? '目前無法確認與活動地點的距離，是否仍要分享位置？'
                : '您現在距離活動地點有點距離，是否要分享位置？',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('仍要分享'),
            ),
          ],
        ),
      ) ==
      true;
}
