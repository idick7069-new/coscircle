class VenueLocation {
  const VenueLocation({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;

  static VenueLocation? fromJson(Map<String, dynamic> json) {
    final lat = double.tryParse('${json['latitude']}');
    final lng = double.tryParse('${json['longitude']}');
    if (json['status'] != 'success' ||
        lat == null ||
        lng == null ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat.abs() > 90 ||
        lng.abs() > 180) {
      return null;
    }
    return VenueLocation(latitude: lat, longitude: lng);
  }
}
