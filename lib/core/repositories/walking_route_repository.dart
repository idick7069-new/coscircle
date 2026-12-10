import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../api/api_client.dart';

final walkingRouteRepositoryProvider = Provider(
  (ref) => WalkingRouteRepository(ref.watch(apiClientProvider)),
);

class WalkingTarget {
  const WalkingTarget({
    required this.eventId,
    required this.dayIndex,
    required this.kind,
    required this.id,
    required this.label,
  });
  final String eventId, kind, id, label;
  final int dayIndex;
}

class WalkingRoute {
  WalkingRoute({
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.destination,
    required this.warnings,
  });
  final List<LatLng> points;
  final double distanceMeters, durationSeconds;
  final LatLng destination;
  final List<String> warnings;
  factory WalkingRoute.fromJson(Map<String, dynamic> json) => WalkingRoute(
    points: decodeWalkingPolyline(json['encodedPolyline'] as String),
    distanceMeters: (json['distanceMeters'] as num).toDouble(),
    durationSeconds: (json['durationSeconds'] as num).toDouble(),
    destination: LatLng(
      (json['destination']['latitude'] as num).toDouble(),
      (json['destination']['longitude'] as num).toDouble(),
    ),
    warnings: (json['warnings'] as List? ?? []).cast<String>(),
  );
}

List<LatLng> decodeWalkingPolyline(String encoded) {
  if (encoded.length > 200000) throw const FormatException('Route too long');
  var index = 0, lat = 0, lng = 0;
  int read() {
    var result = 0, shift = 0;
    while (true) {
      if (index >= encoded.length || shift > 30) {
        throw const FormatException('Invalid route');
      }
      final b = encoded.codeUnitAt(index++) - 63;
      if (b < 0 || b > 63) throw const FormatException('Invalid route');
      result |= (b & 31) << shift;
      shift += 5;
      if (b < 32) break;
    }
    return (result & 1) != 0 ? ~(result >> 1) : result >> 1;
  }

  final points = <LatLng>[];
  while (index < encoded.length) {
    lat += read();
    lng += read();
    if (lat.abs() > 9000000 || lng.abs() > 18000000) {
      throw const FormatException('Invalid coordinate');
    }
    points.add(LatLng(lat / 1e5, lng / 1e5));
  }
  if (points.length < 2) throw const FormatException('Empty route');
  return points;
}

class WalkingRouteRepository {
  WalkingRouteRepository(this._api);
  final ApiClient _api;
  Future<WalkingRoute> fetch(
    WalkingTarget target,
    LatLng origin,
    ApiSession session,
  ) async {
    final response = await _api.post(
      '/events/${target.eventId}/walking-route',
      session: session,
      data: {
        'dayIndex': target.dayIndex,
        'origin': {'latitude': origin.latitude, 'longitude': origin.longitude},
        'target': {'kind': target.kind, 'id': target.id},
      },
    );
    session.checkActive();
    return WalkingRoute.fromJson(response.data as Map<String, dynamic>);
  }
}
