import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../models/venue_location.dart';

final venueLocationRepositoryProvider = Provider<VenueLocationRepository>((
  ref,
) {
  return VenueLocationRepository(ref.watch(apiClientProvider));
});

class VenueLocationRepository {
  VenueLocationRepository(this._api);
  final ApiClient _api;

  Future<VenueLocation?> fetch(String eventId) async {
    final response = await _api.get('/events/$eventId/venue-location');
    return VenueLocation.fromJson(response.data as Map<String, dynamic>);
  }

  /// A distance warning is optional context, never a long blocker to sharing.
  Future<VenueLocation?> fetchForSharing(String eventId) async {
    try {
      return await fetch(
        eventId,
      ).timeout(const Duration(seconds: 3), onTimeout: () => null);
    } catch (_) {
      return null;
    }
  }
}
