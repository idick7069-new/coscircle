import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../../../core/models/shared_location.dart';
import '../../../core/models/meetup_point.dart';
import '../../../core/repositories/walking_route_repository.dart';

LatLng? visibleWalkingDestination(
  WalkingTarget target,
  List<SharedLocation> people,
  List<MeetupPoint> meetups,
  DateTime now,
) {
  if (target.kind == 'user') {
    final person = people
        .where(
          (p) =>
              p.userId == target.id &&
              p.dayIndex == target.dayIndex &&
              !p.isMe &&
              (p.expiresAt == null || p.expiresAt!.isAfter(now)),
        )
        .firstOrNull;
    return person == null ? null : LatLng(person.latitude, person.longitude);
  }
  final meetup = meetups
      .where(
        (p) =>
            p.id == target.id &&
            p.eventId == target.eventId &&
            p.isActiveAt(now),
      )
      .firstOrNull;
  return meetup == null ? null : LatLng(meetup.latitude, meetup.longitude);
}
