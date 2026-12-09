import 'dart:io';
import 'dart:ui' as ui;

import 'package:coscircle/core/api/api_client.dart';
import 'package:coscircle/core/models/circle.dart';
import 'package:coscircle/core/models/event.dart';
import 'package:coscircle/core/providers/event_providers.dart';
import 'package:coscircle/core/theme/app_theme.dart';
import 'package:coscircle/features/current_event/presentation/current_event_page.dart';
import 'package:coscircle/features/current_event/presentation/local_map_location.dart';
import 'package:coscircle/features/social/presentation/social_page.dart'
    show circlesProvider;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart'
    as maps;
import 'package:google_maps_flutter_android/google_maps_flutter_android.dart';
import 'package:integration_test/integration_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path_provider/path_provider.dart';

// Native Maps stays real; accounts, backend activity and GPS are isolated fixtures.
class _FixtureLocation implements LocalLocationSource {
  bool allowed = false;
  @override
  Future<bool> serviceEnabled() async => true;
  @override
  Future<LocationPermission> permission() async =>
      allowed ? LocationPermission.whileInUse : LocationPermission.denied;
  @override
  Future<LocationPermission> requestPermission() async =>
      allowed ? LocationPermission.whileInUse : LocationPermission.denied;
  @override
  Future<Position> current() =>
      throw StateError('Device GPS is not part of this isolated map fixture');
  @override
  Stream<Position> watch() => const Stream<Position>.empty();
}

class _TracingMaps extends GoogleMapsFlutterAndroid {
  final built = <int>{};
  final initialized = <int>[];
  final ready = <int>[];
  @override
  Widget buildViewWithConfiguration(
    int creationId,
    PlatformViewCreatedCallback onPlatformViewCreated, {
    required maps.MapWidgetConfiguration widgetConfiguration,
    maps.MapConfiguration mapConfiguration = const maps.MapConfiguration(),
    maps.MapObjects mapObjects = const maps.MapObjects(),
  }) {
    if (built.add(creationId)) debugPrint('[map-probe] build=$creationId');
    return super.buildViewWithConfiguration(
      creationId,
      onPlatformViewCreated,
      widgetConfiguration: widgetConfiguration,
      mapConfiguration: mapConfiguration,
      mapObjects: mapObjects,
    );
  }

  @override
  Future<void> init(int mapId) async {
    initialized.add(mapId);
    debugPrint('[map-probe] init=$mapId');
    await super.init(mapId);
    ready.add(mapId);
    debugPrint('[map-probe] ready=$mapId');
  }

  @override
  void dispose({required int mapId}) {
    debugPrint('[map-probe] dispose=$mapId');
    ready.remove(mapId);
    super.dispose(mapId: mapId);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('real map loads without GPS and survives tabs and resume', (
    tester,
  ) async {
    await initializeDateFormatting('zh_TW');
    final platform = _TracingMaps()
      ..useAndroidViewSurface = const bool.fromEnvironment('MAP_PROBE_HYBRID');
    maps.GoogleMapsFlutterPlatform.instance = platform;
    final date = DateTime.now();
    final day = DateTime(date.year, date.month, date.day);
    final directory = await getApplicationDocumentsDirectory();
    var visible = true;
    late StateSetter update;
    final event = CosEvent(
      id: 'native-map-fixture',
      name: '地圖渲染測試',
      category: '測試',
      startDate: day,
      endDate: day,
      venue: '測試',
      detailedAddress: '',
      fee: '',
      organizer: '',
      description: '',
      isJoined: true,
      joinedDayIndexes: const [1],
    );
    final location = _FixtureLocation();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(
            ApiClient(baseUrl: 'https://coscircle.app/api'),
          ),
          eventsProvider.overrideWith((ref) async => [event]),
          circlesProvider.overrideWith((ref) async => <CircleGroup>[]),
          sharedLocationsProvider.overrideWith((ref, id) async => []),
          meetupPointsProvider.overrideWith((ref, id) async => []),
          recognitionRequestsProvider.overrideWith((ref, id) async => []),
          localLocationSourceProvider.overrideWithValue(location),
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          home: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return Scaffold(
                body: IndexedStack(
                  index: visible ? 1 : 0,
                  children: [
                    const Center(child: Text('動態測試頁')),
                    TickerMode(
                      enabled: visible,
                      child: CurrentEventPage(isVisible: visible),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );

    Future<void> frames(int seconds) async {
      for (var n = 0; n < seconds * 5; n++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    Future<void> probe(String stage) async {
      for (var n = 0; n < 60 && platform.ready.isEmpty; n++) {
        await frames(1);
      }
      expect(platform.ready, isNotEmpty, reason: 'No native map became ready');
      await frames(12);
      final bytes = await maps.GoogleMapsFlutterPlatform.instance
          .takeSnapshot(mapId: platform.ready.last)
          .timeout(const Duration(seconds: 10));
      expect(
        bytes,
        isNotNull,
        reason: 'Native Maps did not produce a snapshot',
      );
      await File('${directory.path}/map-probe-$stage.png').writeAsBytes(bytes!);
      final codec = await ui.instantiateImageCodec(bytes);
      final image = (await codec.getNextFrame()).image;
      final rgba = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final bins = <int, int>{};
      for (var y = image.height ~/ 4; y < image.height * 3 ~/ 5; y += 4) {
        for (var x = image.width ~/ 4; x < image.width * 3 ~/ 4; x += 4) {
          final offset = (y * image.width + x) * 4;
          final bin =
              ((rgba.getUint8(offset) >> 4) << 8) |
              ((rgba.getUint8(offset + 1) >> 4) << 4) |
              (rgba.getUint8(offset + 2) >> 4);
          bins.update(bin, (v) => v + 1, ifAbsent: () => 1);
        }
      }
      final samples = bins.values.fold<int>(0, (a, b) => a + b);
      final maximum = bins.values.fold<int>(0, (a, b) => a > b ? a : b);
      image.dispose();
      codec.dispose();
      debugPrint(
        '[map-probe] $stage colors=${bins.length} dominant=${maximum / samples}',
      );
      await File('${directory.path}/map-probe-stage.txt').writeAsString(stage);
      // Allow the host to capture the real composed screen without altering its surface.
      await frames(8);
      expect(
        platform.initialized.length,
        1,
        reason: 'Map was recreated at $stage',
      );
      expect(
        platform.built.length,
        1,
        reason: 'A redundant native map was constructed at $stage',
      );
      expect(
        maximum / samples,
        lessThan(.98),
        reason: 'Native map center is uniformly blank at $stage',
      );
    }

    await frames(2);
    expect(platform.built, isEmpty, reason: 'Permission must gate the map');
    expect(find.text('先開啟定位，開始使用現場'), findsOneWidget);
    location.allowed = true;
    await tester.tap(find.text('允許定位'));
    await probe('initial');
    update(() => visible = false);
    await frames(2);
    update(() => visible = true);
    await probe('tab-return');
    // The host backgrounds/restores the Activity; fake pause would stop test frames.
    await File(
      '${directory.path}/map-probe-stage.txt',
    ).writeAsString('background-ready');
    await frames(5);
    await probe('resume');
    await tester.pumpWidget(const SizedBox());
  });
}
