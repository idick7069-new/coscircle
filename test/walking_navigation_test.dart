import 'package:flutter_test/flutter_test.dart';
import 'package:coscircle/core/repositories/walking_route_repository.dart';
import 'package:coscircle/features/current_event/presentation/map_heading.dart';
import 'package:coscircle/features/current_event/presentation/walking_navigation.dart';
import 'package:coscircle/features/current_event/presentation/widgets/walking_route_panel.dart';
import 'package:coscircle/core/models/shared_location.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

void main() {
  test(
    'polyline decodes known route and rejects truncated/bad coordinates',
    () {
      final points = decodeWalkingPolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@');
      expect(points.length, 3);
      expect(points.first, const LatLng(38.5, -120.2));
      expect(points.last, const LatLng(43.252, -126.453));
      for (final invalid in [
        '',
        '_p~iF',
        '\u0000',
        '~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~',
      ]) {
        expect(() => decodeWalkingPolyline(invalid), throwsFormatException);
      }
    },
  );
  test(
    'bounded 30 degree uncertainty displays a wider approximate heading',
    () {
      final heading = MapHeading();
      addTearDown(heading.dispose);
      heading.acceptCompass({
        'reliable': true,
        'degrees': 90,
        'accuracy': 30,
        'source': 'magnetic',
      });
      expect(heading.degrees, 90);
      expect(heading.approximate, isTrue);
      expect(heading.fanHalfAngle, 30);
      expect(heading.label, '手機大致朝向（磁北） · 東');
      heading.acceptCompass({
        'reliable': true,
        'degrees': 90,
        'accuracy': 45,
        'source': 'fused',
      });
      expect(heading.degrees, 90);
      expect(heading.fanHalfAngle, 45);
      const origin = LatLng(25, 121);
      final narrow = directionFan(origin, 0);
      final wide = directionFan(origin, 0, halfAngle: heading.fanHalfAngle);
      expect(
        (wide[1].longitude - origin.longitude).abs(),
        greaterThan((narrow[1].longitude - origin.longitude).abs()),
      );
      heading.acceptCompass({
        'reliable': true,
        'degrees': 90,
        'accuracy': 46,
        'source': 'fused',
      });
      expect(heading.degrees, isNull);
    },
  );

  test('unknown, low accuracy and stale direction never become north', () {
    var now = DateTime.utc(2026, 12, 10);
    final heading = MapHeading(now: () => now);
    addTearDown(heading.dispose);
    expect(heading.degrees, isNull);
    heading.acceptCompass({
      'reliable': true,
      'degrees': 0,
      'accuracy': 10,
      'source': 'true',
    });
    expect(heading.degrees, 0);
    heading.acceptCompass({'reliable': true, 'degrees': 180, 'accuracy': 60});
    expect(heading.degrees, isNull);
    heading.acceptCompass({'reliable': true, 'degrees': 90, 'accuracy': 10});
    now = now.add(const Duration(seconds: 6));
    expect(heading.degrees, isNull);
    heading.acceptCompass({'reliable': false, 'degrees': 0, 'accuracy': 0});
    expect(heading.degrees, isNull);
  });
  test(
    'stationary high-confidence native compass does not require GPS speed or a fabricated precision',
    () {
      final heading = MapHeading();
      addTearDown(heading.dispose);
      heading.acceptCompass({
        'reliable': true,
        'degrees': 90,
        'accuracy': null,
        'confidence': 'high',
        'source': 'magnetic',
      });
      expect(heading.degrees, 90);
      expect(heading.label, '手機朝向（磁北） · 東');
      heading.acceptCompass({
        'reliable': true,
        'degrees': 90,
        'accuracy': null,
        'confidence': 'medium',
        'source': 'magnetic',
      });
      expect(heading.degrees, isNull);
      heading.acceptCompass({
        'reliable': true,
        'degrees': 90,
        'accuracy': 60,
        'confidence': 'high',
        'source': 'magnetic',
      });
      expect(heading.degrees, isNull);
    },
  );
  test(
    'unreliable samples show a useful reason and never reuse the previous arrow',
    () {
      final heading = MapHeading();
      addTearDown(heading.dispose);
      heading.acceptCompass({
        'reliable': true,
        'degrees': 90,
        'accuracy': 10,
        'source': 'magnetic',
      });
      heading.acceptCompass({'reliable': false, 'reason': 'calibrating'});
      expect(heading.degrees, isNull);
      expect(heading.label, '指南針校正中');
      heading.acceptCompass({'reliable': false, 'reason': 'interference'});
      expect(heading.degrees, isNull);
      expect(heading.label, '指南針訊號不穩');
      heading.acceptCompass({
        'reliable': true,
        'degrees': 90,
        'accuracy': null,
        'confidence': 'high',
        'source': 'magnetic',
      });
      expect(heading.degrees, 90);
      expect(heading.label, '手機朝向（磁北） · 東');
    },
  );
  test('course requires real movement, bounded accuracy and freshness', () {
    final now = DateTime.utc(2026, 12, 10);
    final heading = MapHeading(now: () => now);
    addTearDown(heading.dispose);
    Position fix({double speed = 2, double accuracy = 10, DateTime? time}) =>
        Position(
          latitude: 25,
          longitude: 121,
          timestamp: time ?? now,
          accuracy: 5,
          altitude: 0,
          altitudeAccuracy: 0,
          heading: 80,
          headingAccuracy: accuracy,
          speed: speed,
          speedAccuracy: 0.2,
        );
    heading.acceptPosition(fix(speed: 0));
    expect(heading.degrees, isNull);
    heading.acceptPosition(fix(accuracy: 0));
    expect(heading.degrees, isNull);
    heading.acceptPosition(
      fix(time: now.subtract(const Duration(seconds: 10))),
    );
    expect(heading.degrees, isNull);
    heading.acceptPosition(fix());
    expect(heading.degrees, 80);
    expect(heading.label, '移動方向 · 東');
    heading.stop();
    expect(heading.degrees, isNull);
  });
  test(
    'direction fan extends beyond the 80 pixel avatar at activity-map zoom levels',
    () {
      const origin = LatLng(25, 121);
      for (final zoom in [15.0, 17.0, 19.0]) {
        final radius = headingFanRadius(origin, zoom);
        final metresPerPixel = 156543.03392 * 0.906307787 / (1 << zoom.toInt());
        expect(radius / metresPerPixel, closeTo(96, 0.1));
        final fan = directionFan(origin, 0, zoom: zoom);
        final distance = Geolocator.distanceBetween(
          origin.latitude,
          origin.longitude,
          fan[3].latitude,
          fan[3].longitude,
        );
        expect(distance / metresPerPixel, greaterThan(90));
      }
    },
  );
  test(
    'cached source age is preserved and future samples do not become north',
    () {
      var now = DateTime.utc(2026, 12, 10);
      final heading = MapHeading(now: () => now);
      addTearDown(heading.dispose);
      heading.acceptCompass({
        'reliable': true,
        'degrees': 90,
        'accuracy': 10,
        'ageMillis': 1900,
      });
      now = now.add(const Duration(seconds: 4));
      expect(heading.degrees, isNull);
      heading.acceptCompass({
        'reliable': true,
        'degrees': 0,
        'accuracy': 10,
        'ageMillis': -1,
      });
      expect(heading.degrees, isNull);
    },
  );
  test('walking targets disappear after filtering, expiry or changing day', () {
    final now = DateTime.utc(2026, 12, 10);
    const target = WalkingTarget(
      eventId: '1',
      dayIndex: 1,
      kind: 'user',
      id: '2',
      label: 'fixture',
    );
    SharedLocation person({DateTime? expiry, int day = 1}) => SharedLocation(
      userId: '2',
      nickname: 'fixture',
      role: 'coser',
      latitude: 25,
      longitude: 121,
      sharedAt: now,
      dayIndex: day,
      visibility: 'public',
      expiresAt: expiry,
    );
    expect(
      visibleWalkingDestination(target, [person()], [], now),
      const LatLng(25, 121),
    );
    expect(visibleWalkingDestination(target, [], [], now), isNull);
    expect(
      visibleWalkingDestination(target, [person(expiry: now)], [], now),
      isNull,
    );
    expect(
      visibleWalkingDestination(target, [person(day: 2)], [], now),
      isNull,
    );
  });
  test(
    'geographical direction wedge points north/east without rotating avatar',
    () {
      const origin = LatLng(25, 121);
      expect(directionFan(origin, 0)[2].latitude, greaterThan(25));
      expect(directionFan(origin, 90)[2].longitude, greaterThan(121));
    },
  );
  testWidgets(
    'route panel supports narrow screen large text with usable close/refresh',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var closed = false, refreshed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Scaffold(
              body: SingleChildScrollView(
                child: WalkingRoutePanel(
                  label: '集合：測試的小圈圈長名稱',
                  route: WalkingRoute(
                    points: const [LatLng(25, 121), LatLng(25.001, 121.001)],
                    distanceMeters: 150,
                    durationSeconds: 120,
                    destination: const LatLng(25.001, 121.001),
                    warnings: const ['請依現場指示行走'],
                  ),
                  loading: false,
                  issue: null,
                  onClose: () => closed = true,
                  onRefresh: () => refreshed = true,
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('結束路線'));
      expect(closed, true);
      await tester.ensureVisible(find.text('重新規劃'));
      await tester.tap(find.text('重新規劃'));
      expect(refreshed, true);
    },
  );
}
