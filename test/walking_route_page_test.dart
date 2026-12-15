import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart'
    as maps;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:coscircle/core/api/api_client.dart';
import 'package:coscircle/core/models/event.dart';
import 'package:coscircle/core/models/meetup_point.dart';
import 'package:coscircle/core/models/recognition_request.dart';
import 'package:coscircle/core/models/shared_location.dart';
import 'package:coscircle/core/providers/event_providers.dart';
import 'package:coscircle/core/repositories/walking_route_repository.dart';
import 'package:coscircle/features/current_event/presentation/current_event_page.dart';
import 'package:coscircle/features/current_event/presentation/local_map_location.dart';
import 'package:coscircle/features/current_event/presentation/map_heading.dart';
import 'package:coscircle/features/current_event/presentation/map_person_display.dart';
import 'package:coscircle/features/social/presentation/social_page.dart'
    show circlesProvider;
import 'local_map_location_test.dart' show FakeLocalSource, fix;

class _Map extends maps.GoogleMapsFlutterPlatform {
  @override
  Widget buildViewWithConfiguration(
    int id,
    PlatformViewCreatedCallback onCreated, {
    required maps.MapWidgetConfiguration widgetConfiguration,
    maps.MapConfiguration mapConfiguration = const maps.MapConfiguration(),
    maps.MapObjects mapObjects = const maps.MapObjects(),
  }) => const SizedBox.expand();
}

class _Heading extends MapHeading {
  bool enabled = false;
  @override
  void start() {
    if (enabled) return;
    enabled = true;
    showNorth();
  }

  void showNorth() => acceptCompass({
    'reliable': true,
    'degrees': 0,
    'accuracy': 10,
    'source': 'magnetic',
  });
  @override
  void stop() {
    enabled = false;
    super.stop();
  }
}

class _Routes extends WalkingRouteRepository {
  _Routes(super.api);
  final result = Completer<WalkingRoute>();
  int calls = 0;
  @override
  Future<WalkingRoute> fetch(
    WalkingTarget target,
    LatLng origin,
    ApiSession session,
  ) {
    calls++;
    return result.future;
  }
}

Future<void> frames(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('zh_TW'));
  for (final cancel in [false, true]) {
    testWidgets(
      'in-app meetup route can ${cancel ? 'cancel pending result' : 'display, then revoke'} without sharing',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final previous = maps.GoogleMapsFlutterPlatform.instance;
        maps.GoogleMapsFlutterPlatform.instance = _Map();
        addTearDown(() => maps.GoogleMapsFlutterPlatform.instance = previous);
        final api = ApiClient(baseUrl: 'https://example.invalid/api')
          ..setAuthToken('synthetic-fixture');
        final routes = _Routes(api);
        final heading = _Heading();
        final source = FakeLocalSource()..initial.complete(fix(25));
        final now = DateTime.now(), date = DateUtils.dateOnly(DateTime.now());
        final event = CosEvent(
          id: '1',
          name: '隔離測試',
          category: '測試',
          startDate: date,
          endDate: date,
          venue: '測試',
          detailedAddress: '',
          fee: '',
          organizer: '',
          description: '',
          isJoined: true,
          joinedDayIndexes: const [1],
        );
        Completer<List<MeetupPoint>>? refreshingMeetups;
        Completer<List<SharedLocation>>? refreshingLocations;
        var meetups = [
          MeetupPoint(
            id: '2',
            eventId: '1',
            circleId: '3',
            circleName: '小圈圈',
            creatorUserId: '4',
            creatorNickname: 'fixture',
            latitude: 25.001,
            longitude: 121.001,
            description: '集合',
            meetAt: now.add(const Duration(minutes: 5)),
            createdAt: now,
            isMine: false,
          ),
        ];
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              apiClientProvider.overrideWithValue(api),
              mapHeadingFactoryProvider.overrideWithValue(() => heading),
              walkingRouteRepositoryProvider.overrideWithValue(routes),
              localLocationSourceProvider.overrideWithValue(source),
              eventsProvider.overrideWith((ref) async => [event]),
              circlesProvider.overrideWith((ref) async => []),
              sharedLocationsProvider.overrideWith(
                (ref, scope) async => refreshingLocations == null
                    ? <SharedLocation>[]
                    : await refreshingLocations.future,
              ),
              meetupPointsProvider.overrideWith(
                (ref, id) async => refreshingMeetups == null
                    ? meetups
                    : await refreshingMeetups.future,
              ),
              recognitionRequestsProvider.overrideWith(
                (ref, id) async => <RecognitionRequest>[],
              ),
            ],
            child: const MaterialApp(home: CurrentEventPage()),
          ),
        );
        await frames(tester);
        if (find.text('暫時不要').evaluate().isNotEmpty) {
          await tester.tap(find.text('暫時不要'));
          await frames(tester);
        }
        await tester.tap(find.byTooltip('地圖人物顯示'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(
            CheckedPopupMenuItem<MapPersonDisplayMode>,
            '出角圖片',
          ),
        );
        await frames(tester);
        expect(find.byIcon(Icons.theater_comedy_outlined), findsOneWidget);
        await tester.tap(find.byTooltip('地圖人物顯示'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(
            CheckedPopupMenuItem<MapPersonDisplayMode>,
            '同好頭像',
          ),
        );
        await frames(tester);
        expect(find.byIcon(Icons.account_circle_outlined), findsOneWidget);
        final map = tester.widget<GoogleMap>(find.byType(GoogleMap));
        expect(map.polygons.length, 1);
        final originalFan = map.polygons.single.points;
        map.onCameraMove!(
          const CameraPosition(target: LatLng(25, 121), zoom: 19),
        );
        await frames(tester);
        final zoomedFan = tester
            .widget<GoogleMap>(find.byType(GoogleMap))
            .polygons
            .single
            .points;
        final originalExtent = (originalFan[3].latitude - 25).abs();
        expect(
          (zoomedFan[3].latitude - 25).abs(),
          closeTo(originalExtent / 4, 0.000001),
        );
        heading.acceptCompass({'reliable': false, 'reason': 'interference'});
        await frames(tester);
        expect(
          tester.widget<GoogleMap>(find.byType(GoogleMap)).polygons,
          isEmpty,
        );
        expect(find.text('指南針訊號不穩'), findsNothing);
        expect(find.byIcon(Icons.explore_off_outlined), findsOneWidget);
        heading.showNorth();
        await frames(tester);

        map.markers.firstWhere((m) => m.markerId.value == 'meetup-2').onTap!();
        await frames(tester);
        await tester.tap(find.text('導航').last);
        await frames(tester);
        await tester.tap(find.text('查看路線'));
        await frames(tester);
        expect(routes.calls, 1);
        expect(find.text('正在規劃步行路線…'), findsOneWidget);
        if (cancel) {
          await tester.tap(find.byTooltip('結束路線'));
          await frames(tester);
        }
        routes.result.complete(
          WalkingRoute(
            points: const [LatLng(25, 121), LatLng(25.001, 121.001)],
            distanceMeters: 100,
            durationSeconds: 90,
            destination: const LatLng(25.001, 121.001),
            warnings: const [],
          ),
        );
        await frames(tester);
        expect(
          tester.widget<GoogleMap>(find.byType(GoogleMap)).polylines.length,
          cancel ? 0 : 1,
        );
        expect(find.textContaining('已開啟即時分享'), findsNothing);
        if (!cancel) {
          expect(
            find.text('路線由 Google 提供，可能未涵蓋部分人行道或步道，請依現場路況行走。'),
            findsOneWidget,
          );
          final container = ProviderScope.containerOf(
            tester.element(find.byType(CurrentEventPage)),
          );
          final points = tester
              .widget<GoogleMap>(find.byType(GoogleMap))
              .polylines
              .single
              .points;
          void expectRoute() => expect(
            tester
                .widget<GoogleMap>(find.byType(GoogleMap))
                .polylines
                .single
                .points,
            points,
          );
          heading.acceptCompass({'reliable': false, 'reason': 'interference'});
          await frames(tester);
          expectRoute();
          expect(
            tester.widget<GoogleMap>(find.byType(GoogleMap)).polygons,
            isEmpty,
          );
          expect(find.text('指南針訊號不穩；路線仍可使用'), findsNothing);
          expect(find.byIcon(Icons.explore_off_outlined), findsOneWidget);
          // A pending refresh must retain the last authorized route, even as
          // compass events rebuild the map. The completed response still revokes it.
          refreshingMeetups = Completer<List<MeetupPoint>>();
          refreshingLocations = Completer<List<SharedLocation>>();
          container.invalidate(meetupPointsProvider('1'));
          container.invalidate(sharedLocationsProvider);
          await frames(tester);
          expectRoute();
          heading.showNorth();
          await frames(tester);
          expectRoute();
          expect(
            tester.widget<GoogleMap>(find.byType(GoogleMap)).polygons,
            isNotEmpty,
          );
          refreshingMeetups.complete(meetups);
          refreshingLocations.complete([]);
          await frames(tester);
          expectRoute();
          refreshingMeetups = null;
          refreshingLocations = null;
          meetups = [];
          container.invalidate(meetupPointsProvider('1'));
          await frames(tester);
          expect(
            tester.widget<GoogleMap>(find.byType(GoogleMap)).polylines,
            isEmpty,
          );
          expect(find.byTooltip('結束路線'), findsNothing);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await source.stream.close();
      },
    );
  }
}
