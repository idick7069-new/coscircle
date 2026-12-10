import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:coscircle/features/current_event/presentation/map_heading.dart';

// Exercises the production MapHeading bridge without accounts, GPS or API calls.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'stationary native compass reaches Flutter and restarts after background',
    (tester) async {
      final directory = await getApplicationDocumentsDirectory();
      final stage = File('${directory.path}/compass-probe-stage.txt');
      final report = File('${directory.path}/compass-probe-result.json');
      final available = await const MethodChannel(
        'coscircle/heading-capability',
      ).invokeMethod<bool>('available');
      expect(available, true);
      final heading = MapHeading();
      var visibleUpdates = 0;
      double? minAccuracy, maxAccuracy;
      final reasons = <String, int>{};
      final providers = <String, int>{};
      List<Map<dynamic, dynamic>> quality = const [];
      heading.addListener(() {
        quality = heading.sourceQuality;
        final provider = heading.compassProvider;
        if (heading.degrees != null && provider != null) {
          providers.update(provider, (n) => n + 1, ifAbsent: () => 1);
        }
        final accuracy = heading.compassAccuracy;
        if (accuracy != null) {
          minAccuracy = minAccuracy == null
              ? accuracy
              : (accuracy < minAccuracy! ? accuracy : minAccuracy);
          maxAccuracy = maxAccuracy == null
              ? accuracy
              : (accuracy > maxAccuracy! ? accuracy : maxAccuracy);
        }
        if (heading.degrees != null && heading.label.startsWith('手機')) {
          visibleUpdates++;
        } else {
          // Store only unavailability reasons, never bearings or coordinates.
          final label = heading.unavailableReason ?? heading.label;
          if (heading.degrees == null) {
            reasons.update(label, (n) => n + 1, ifAbsent: () => 1);
          }
        }
      });
      var mapCreated = false;
      const origin = LatLng(25, 121);
      const routePoints = [origin, LatLng(25.001, 121.001)];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: AnimatedBuilder(
                animation: heading,
                builder: (context, _) => Stack(
                  children: [
                    GoogleMap(
                      initialCameraPosition: const CameraPosition(
                        target: origin,
                        zoom: 17,
                      ),
                      myLocationEnabled: false,
                      onMapCreated: (_) => mapCreated = true,
                      polylines: {
                        const Polyline(
                          polylineId: PolylineId('fixture-route'),
                          points: routePoints,
                        ),
                      },
                      polygons: {
                        if (heading.degrees != null)
                          Polygon(
                            polygonId: const PolygonId('private-direction'),
                            points: directionFan(
                              origin,
                              heading.degrees!,
                              halfAngle: heading.fanHalfAngle,
                            ),
                            fillColor: Colors.purple.withValues(alpha: 0.35),
                            strokeColor: Colors.purple,
                          ),
                      },
                    ),
                    Positioned(
                      top: 40,
                      left: 16,
                      child: Text('指南針測試\n${heading.label}'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      heading.start();
      try {
        Future<void> frames(int seconds) async {
          for (var i = 0; i < seconds * 5; i++) {
            await tester.pump(const Duration(milliseconds: 200));
          }
        }

        for (var attempt = 0; attempt < 15; attempt++) {
          await frames(2);
          if (visibleUpdates >= 3 && heading.degrees != null && mapCreated) {
            break;
          }
        }
        final before = visibleUpdates;
        await report.writeAsString(
          jsonEncode({
            'available': available,
            'visibleUpdates': visibleUpdates,
            'compassVisible': heading.degrees != null,
            'reasons': reasons,
            'providers': providers,
            'quality': quality,
            'minAccuracyDegrees': minAccuracy,
            'maxAccuracyDegrees': maxAccuracy,
          }),
        );
        expect(
          visibleUpdates,
          greaterThanOrEqualTo(3),
          reason: 'No reliable compass; reason counts: $reasons',
        );
        expect(heading.degrees, isNotNull);
        expect(heading.label, startsWith('手機'));
        expect(mapCreated, true);
        final map = tester.widget<GoogleMap>(find.byType(GoogleMap));
        expect(map.polygons.single.points.length, greaterThanOrEqualTo(3));
        expect(map.polylines.single.points, routePoints);
        await stage.writeAsString('background-ready');
        await frames(6);
        expect(
          visibleUpdates,
          greaterThan(before),
          reason: 'Compass did not resume',
        );
        expect(heading.degrees, isNotNull);
        final resumedMap = tester.widget<GoogleMap>(find.byType(GoogleMap));
        expect(resumedMap.polygons, hasLength(1));
        expect(resumedMap.polylines.single.points, routePoints);
        await report.writeAsString(
          jsonEncode({
            'available': available,
            'visibleUpdates': visibleUpdates,
            'compassVisible': true,
            'reasons': reasons,
            'providers': providers,
            'quality': quality,
            'minAccuracyDegrees': minAccuracy,
            'maxAccuracyDegrees': maxAccuracy,
            'resumed': true,
            'gpsUsed': false,
            'fanOnNativeMap': true,
            'fixtureRouteRetained': true,
          }),
        );
        debugPrint(
          '[compass-probe] visibleUpdates=$visibleUpdates compassVisible=true resumed=true gpsUsed=false',
        );
        await stage.writeAsString('complete');
        await frames(2);
      } finally {
        heading.stop();
        await tester.pumpWidget(const SizedBox());
        heading.dispose();
      }
    },
  );
}
