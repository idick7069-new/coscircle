import 'dart:async';
import 'package:coscircle/features/current_event/presentation/local_map_location.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'local_map_location_test.dart' show fix;

class _BrowserGeo extends GeolocatorPlatform {
  int cancellations = 0;
  LocationSettings? settings;
  late final positions = StreamController<Position>.broadcast(
    onCancel: () => cancellations++,
  );
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;
  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    settings = locationSettings;
    return positions.stream;
  }

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) =>
      throw StateError('Browser acquisition must use a cancellable watch');
}

void main() {
  test(
    'browser allows slow fixes without lowering accuracy; native remains unchanged',
    () {
      final settings =
          DeviceLocationSource(isBrowser: true).currentSettings as WebSettings;
      expect(settings.timeLimit, webLocationTimeLimit);
      expect(settings.maximumAge, const Duration(seconds: 10));
      expect(settings.accuracy, LocationAccuracy.high);
      expect(
        DeviceLocationSource(isBrowser: false).currentSettings.timeLimit,
        nativeLocationTimeLimit,
      );
    },
  );
  testWidgets('browser sharing accepts a fix arriving after twenty seconds', (
    tester,
  ) async {
    final previous = GeolocatorPlatform.instance;
    final geo = _BrowserGeo();
    GeolocatorPlatform.instance = geo;
    addTearDown(() => GeolocatorPlatform.instance = previous);
    Object? error;
    Position? result;
    final operation =
        currentSharingPosition(
          DeviceLocationSource(isBrowser: true),
          timeLimit: webLocationTimeLimit,
        ).then<void>(
          (position) => result = position,
          onError: (Object e) {
            error = e;
          },
        );
    await tester.pump();
    await tester.pump(const Duration(seconds: 20));
    expect(error, isNull);
    expect(result, isNull);
    geo.positions.add(fix(25));
    await tester.pump();
    await operation;
    expect(error, isNull);
    expect(result?.latitude, 25);
    expect(geo.cancellations, 1);
    unawaited(geo.positions.close());
    await tester.pump();
  });
  testWidgets('browser timeout cancels the temporary watch and allows retry', (
    tester,
  ) async {
    final previous = GeolocatorPlatform.instance;
    final geo = _BrowserGeo();
    GeolocatorPlatform.instance = geo;
    addTearDown(() => GeolocatorPlatform.instance = previous);
    Object? error;
    final operation =
        currentSharingPosition(
          DeviceLocationSource(isBrowser: true),
          timeLimit: webLocationTimeLimit,
        ).then<void>(
          (_) {},
          onError: (Object e) {
            error = e;
          },
        );
    await tester.pump();
    await tester.pump(const Duration(seconds: 46));
    await operation;
    expect(error.toString(), contains('定位服務未及時回傳位置'));
    expect(geo.cancellations, 1);
    unawaited(geo.positions.close());
    await tester.pump();
  });
}
