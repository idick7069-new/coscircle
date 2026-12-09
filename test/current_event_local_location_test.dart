import 'dart:async';
import 'package:coscircle/core/api/api_client.dart';
import 'package:coscircle/core/models/venue_location.dart';
import 'package:coscircle/core/repositories/venue_location_repository.dart';
import 'package:coscircle/core/repositories/profile_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coscircle/core/models/event.dart';
import 'package:coscircle/core/models/circle.dart';
import 'package:coscircle/core/models/meetup_point.dart';
import 'package:coscircle/core/models/recognition_request.dart';
import 'package:coscircle/core/models/shared_location.dart';
import 'package:coscircle/core/providers/event_providers.dart';
import 'package:coscircle/core/repositories/location_repository.dart';
import 'package:coscircle/features/current_event/presentation/current_event_page.dart';
import 'package:coscircle/features/current_event/presentation/local_map_location.dart';
import 'package:coscircle/features/current_event/presentation/live_location_sharing.dart';
import 'package:coscircle/features/social/presentation/social_page.dart'
    show circlesProvider;
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart'
    as maps;
import 'package:intl/date_symbol_data_local.dart';
import 'local_map_location_test.dart' show FakeLocalSource, fix;

class _Map extends maps.GoogleMapsFlutterPlatform {
  final createdIds = <int>{};
  @override
  Widget buildViewWithConfiguration(
    int creationId,
    PlatformViewCreatedCallback onPlatformViewCreated, {
    required maps.MapWidgetConfiguration widgetConfiguration,
    maps.MapConfiguration mapConfiguration = const maps.MapConfiguration(),
    maps.MapObjects mapObjects = const maps.MapObjects(),
  }) {
    createdIds.add(creationId);
    return const SizedBox.expand();
  }
}

class _Locations extends LocationRepository {
  final writes = <Symbol>[];
  final shared = <SharedLocation>[];
  @override
  Future<void> shareLocation({
    required String eventId,
    required int dayIndex,
    required double latitude,
    required double longitude,
    required String visibility,
    required int expiresInMinutes,
  }) async {
    writes.add(#shareLocation);
    shared.add(
      SharedLocation(
        userId: 'me',
        nickname: '我',
        role: 'self',
        latitude: latitude,
        longitude: longitude,
        sharedAt: DateTime.now(),
        dayIndex: dayIndex,
        isMe: true,
      ),
    );
  }

  @override
  Future<void> stopSharingLocation(String eventId) async {
    writes.add(#stopSharingLocation);
    shared.clear();
  }

  @override
  Future<List<SharedLocation>> fetchSharedLocations(String id) async =>
      List.of(shared);
  @override
  Future<List<MeetupPoint>> fetchMeetups(String id) async => [];
  @override
  Future<List<RecognitionRequest>> fetchRecognitions(String id) async => [];
  @override
  dynamic noSuchMethod(Invocation invocation) {
    writes.add(invocation.memberName);
    return Future<void>.value();
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('zh_TW'));
  for (final accept in [false, true]) {
    testWidgets(
      'nearby prompt requires consent and is not repeated after response: $accept',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final previous = maps.GoogleMapsFlutterPlatform.instance;
        maps.GoogleMapsFlutterPlatform.instance = _Map();
        addTearDown(() => maps.GoogleMapsFlutterPlatform.instance = previous);
        final repository = _Locations();
        final today = DateTime.now();
        final date = DateTime(today.year, today.month, today.day);
        final event = CosEvent(
          id: 'nearby-prompt',
          name: '今日',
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
        final sources = <FakeLocalSource>[];
        Future<void> mount() async {
          final source = FakeLocalSource()..initial.complete(fix(25.01));
          sources.add(source);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                localLocationSourceProvider.overrideWithValue(source),
                locationRepositoryProvider.overrideWithValue(repository),
                profileRepositoryProvider.overrideWithValue(
                  InMemoryProfileRepository(),
                ),
                venueLocationRepositoryProvider.overrideWithValue(_Venue()),
                eventsProvider.overrideWith((ref) async => [event]),
                circlesProvider.overrideWith((ref) async => []),
              ],
              child: const MaterialApp(home: CurrentEventPage()),
            ),
          );
          await pumpUI(tester);
          await pumpUI(tester);
        }

        await mount();
        expect(find.text('到活動附近了！'), findsOneWidget);
        expect(repository.writes, isEmpty);
        await tester.tap(find.text(accept ? '設定分享' : '暫時不要'));
        await pumpUI(tester);
        expect(find.text('到活動附近了！'), findsNothing);
        expect(repository.writes, isEmpty);
        if (accept) {
          expect(find.byType(BottomSheet), findsOneWidget);
          Navigator.of(tester.element(find.byType(BottomSheet))).pop();
          await pumpUI(tester);
        }
        await tester.pumpWidget(const SizedBox());
        await mount();
        expect(find.text('到活動附近了！'), findsNothing);
        expect(repository.writes, isEmpty);
        await tester.pumpWidget(const SizedBox());
        for (final source in sources) {
          await source.stream.close();
        }
      },
    );
  }
  testWidgets(
    'native map is not created until the current activity is resolved',
    (tester) async {
      final previous = maps.GoogleMapsFlutterPlatform.instance;
      final platform = _Map();
      maps.GoogleMapsFlutterPlatform.instance = platform;
      addTearDown(() => maps.GoogleMapsFlutterPlatform.instance = previous);
      var events = Completer<List<CosEvent>>();
      final source = FakeLocalSource()..initial.complete(fix(25.01));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            eventsProvider.overrideWith((ref) => events.future),
            circlesProvider.overrideWith((ref) async => []),
            locationRepositoryProvider.overrideWithValue(_Locations()),
            localLocationSourceProvider.overrideWithValue(source),
          ],
          child: const MaterialApp(home: CurrentEventPage()),
        ),
      );
      await pumpUI(tester);
      expect(
        platform.createdIds,
        isEmpty,
        reason: 'An unresolved event must not create then destroy a native map',
      );
      events.complete([]);
      await pumpUI(tester);
      expect(platform.createdIds.length, 1);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(CurrentEventPage)),
      );
      events = Completer<List<CosEvent>>();
      container.invalidate(eventsProvider);
      await pumpUI(tester);
      expect(
        platform.createdIds.length,
        1,
        reason: 'Refreshing activity data must keep the existing native map',
      );
      expect(find.byType(GoogleMap), findsOneWidget);
      events.complete([]);
      await pumpUI(tester);
      expect(platform.createdIds.length, 1);
      await tester.pumpWidget(const SizedBox());
      await source.stream.close();
    },
  );
  for (final permission in [
    LocationPermission.denied,
    LocationPermission.deniedForever,
    LocationPermission.unableToDetermine,
  ]) {
    testWidgets(
      'map access is gated without a granted permission: $permission',
      (tester) async {
        final previous = maps.GoogleMapsFlutterPlatform.instance;
        maps.GoogleMapsFlutterPlatform.instance = _Map();
        addTearDown(() => maps.GoogleMapsFlutterPlatform.instance = previous);
        final source = FakeLocalSource()
          ..allowed = permission
          ..initial.complete(fix(25.01));
        final repository = _Locations();
        await _mountPermissionScenario(tester, source, repository);
        expect(find.byType(GoogleMap), findsNothing);
        expect(find.text('先開啟定位，開始使用現場'), findsOneWidget);
        expect(repository.writes, isEmpty);
        expect(source.currentCalls, 0);
        expect(find.textContaining('已開啟即時分享，'), findsNothing);
        await tester.pumpWidget(const SizedBox());
        await source.stream.close();
      },
    );
  }
  testWidgets('granting permission opens the map without enabling sharing', (
    tester,
  ) async {
    final previous = maps.GoogleMapsFlutterPlatform.instance;
    maps.GoogleMapsFlutterPlatform.instance = _Map();
    addTearDown(() => maps.GoogleMapsFlutterPlatform.instance = previous);
    final source = _GrantOnSharingSource()..initial.complete(fix(25.01));
    final repository = _Locations();
    await _mountPermissionScenario(tester, source, repository);
    expect(find.byType(GoogleMap), findsNothing);
    await tester.tap(find.text('允許定位'));
    await pumpUI(tester);
    expect(find.byType(GoogleMap), findsOneWidget);
    expect(repository.writes, isEmpty);
    expect(
      tester.widget<GoogleMap>(find.byType(GoogleMap)).myLocationEnabled,
      true,
    );
    await tester.pumpWidget(const SizedBox());
    await source.stream.close();
  });
  testWidgets(
    'enter, GPS movement, refresh, background and re-entry never upload coordinates',
    (tester) async {
      final previous = maps.GoogleMapsFlutterPlatform.instance;
      maps.GoogleMapsFlutterPlatform.instance = _Map();
      addTearDown(() => maps.GoogleMapsFlutterPlatform.instance = previous);
      final source = FakeLocalSource()..initial.complete(fix(25.01));
      final repository = _Locations();
      var visible = true;
      late StateSetter setHostState;
      final today = DateTime.now();
      final date = DateTime(today.year, today.month, today.day);
      final event = CosEvent(
        id: 'local-map',
        name: '今日測試',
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
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localLocationSourceProvider.overrideWithValue(source),
            locationRepositoryProvider.overrideWithValue(repository),
            requestBackgroundSharingProvider.overrideWithValue(
              () async => false,
            ),
            liveLocationSharingProvider.overrideWith((ref) {
              final sharing = LiveLocationSharing(
                source: source,
                beginSession: () {},
                endSession: () {},
                sessionActive: () => true,
                publish: (share, position, initial) => repository.shareLocation(
                  eventId: share.eventId,
                  dayIndex: share.dayIndex,
                  latitude: position.latitude,
                  longitude: position.longitude,
                  visibility: share.visibility,
                  expiresInMinutes: share.duration.inMinutes,
                ),
                remove: repository.stopSharingLocation,
              );
              ref.onDispose(sharing.dispose);
              return sharing;
            }),
            venueLocationRepositoryProvider.overrideWithValue(_Venue()),
            eventsProvider.overrideWith((ref) async => [event]),
            circlesProvider.overrideWith(
              (ref) async => [
                const CircleGroup(
                  id: 'qa-circle',
                  name: '測試圈',
                  inviteCode: 'test',
                  inviteUrl: 'https://example.invalid',
                  memberCount: 2,
                  isOwner: true,
                ),
              ],
            ),
          ],
          child: MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return CurrentEventPage(isVisible: visible);
              },
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      GoogleMap map() => tester.widget<GoogleMap>(find.byType(GoogleMap));
      expect(map().circles.single.center.latitude, 25.01);
      expect(map().markers, isEmpty);
      expect(repository.writes, isEmpty);
      source.stream.add(fix(25.02));
      await tester.pump();
      await tester.pump();
      expect(map().circles.single.center.latitude, 25.02);
      expect(repository.writes, isEmpty);
      await tester.pump(const Duration(seconds: 31));
      expect(repository.writes, isEmpty);
      setHostState(() => visible = false);
      await tester.pump();
      expect(map().circles, isEmpty);
      expect(source.cancellations, 1);
      setHostState(() => visible = true);
      await tester.pump();
      await tester.pump();
      expect(map().circles, isNotEmpty);
      expect(repository.writes, isEmpty);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      // A paused engine need not paint a new frame; verify native GPS actually stopped.
      expect(source.cancellations, 2);
      expect(repository.writes, isEmpty);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      expect(map().circles, isNotEmpty);
      expect(repository.writes, isEmpty);
      await pumpUI(tester);
      // The explicit share confirmation is the only operation that uploads.
      await tester.tap(find.byTooltip('分享位置'));
      await pumpUI(tester);
      expect(repository.writes, isEmpty);
      await tester.tap(find.text('設定分享'));
      await pumpUI(tester);
      expect(repository.writes, isEmpty);
      await tester.tap(find.text('分享'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await pumpUI(tester);
      expect(repository.writes, [#shareLocation]);
      expect(map().markers, isNotEmpty);
      await tester.pump(const Duration(seconds: 5));
      await pumpUI(tester);
      final callsBeforeCenter = source.currentCalls;
      await tester.tap(find.byTooltip('我的即時位置（僅自己可見）'));
      await pumpUI(tester);
      expect(
        source.currentCalls,
        callsBeforeCenter,
        reason:
            'Recenter must reuse live sharing, not start a second native stream',
      );
      final live = ProviderScope.containerOf(
        tester.element(find.byType(CurrentEventPage)),
      ).read(liveLocationSharingProvider);
      expect(live.active, isNotNull, reason: live.message);
      await tester.tap(find.byTooltip('停止分享'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await pumpUI(tester);
      expect(repository.writes, [#shareLocation, #stopSharingLocation]);
      expect(map().markers, isEmpty);
      expect(map().circles, isNotEmpty);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await pumpUI(tester);
      source.stream.add(fix(25.03));
      await tester.pump();
      await tester.pump();
      expect(map().circles.single.center.latitude, 25.03);
      expect(repository.writes, [#shareLocation, #stopSharingLocation]);
      await tester.pump(const Duration(seconds: 5));
      await pumpUI(tester);
      await tester.tap(find.byTooltip('展開現場雷達'));
      await pumpUI(tester);
      final meetupButton = find.ancestor(
        of: find.text('集合點'),
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      );
      await tester.ensureVisible(meetupButton);
      await tester.tap(meetupButton);
      await pumpUI(tester);
      expect(find.text('設定集合點'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '測試關閉時的文字');
      await pumpUI(tester);
      tester.view.viewInsets = const FakeViewPadding(bottom: 250);
      addTearDown(tester.view.resetViewInsets);
      await pumpUI(tester);
      final sheet = find.byType(BottomSheet);
      await tester.dragFrom(
        tester.getTopLeft(sheet) + const Offset(200, 12),
        const Offset(0, 700),
      );
      tester.view.resetViewInsets();
      await tester.pump();
      await pumpUI(tester);
      expect(find.text('設定集合點'), findsNothing);
      expect(tester.takeException(), isNull);
      expect(repository.writes, [#shareLocation, #stopSharingLocation]);
      await tester.tap(meetupButton);
      await pumpUI(tester);
      final closingField = find.byType(TextField);
      final closingController = tester
          .widget<TextField>(closingField)
          .controller!;
      Navigator.of(tester.element(closingField)).pop();
      await tester.pump();
      // The route remains mounted during the exit animation.
      expect(closingField, findsOneWidget);
      void listener() {}
      expect(() => closingController.addListener(listener), returnsNormally);
      closingController.removeListener(listener);
      await pumpUI(tester);
      expect(tester.takeException(), isNull);
      await tester.tap(meetupButton);
      await pumpUI(tester);
      final delayedFix = Completer<Position>();
      source.nextFix = delayedFix;
      final sheetNavigator = Navigator.of(
        tester.element(find.byType(TextField)),
      );
      final callsBefore = source.currentCalls;
      await tester.ensureVisible(find.text('改用目前位置'));
      await pumpUI(tester);
      await tester.tap(find.text('改用目前位置'));
      await tester.pump();
      expect(source.currentCalls, callsBefore + 1);
      sheetNavigator.pop();
      await tester.pump();
      delayedFix.complete(fix(26));
      await tester.pump();
      await tester.pump();
      final closingMap = tester
          .widgetList<GoogleMap>(find.byType(GoogleMap))
          .last;
      expect(closingMap.markers.single.position.latitude, 25.01);
      await pumpUI(tester);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await source.stream.close();
      expect(tester.takeException(), isNull);
    },
  );
}

class _Venue extends VenueLocationRepository {
  _Venue() : super(ApiClient(baseUrl: 'https://example.invalid/api'));
  @override
  Future<VenueLocation?> fetch(String eventId) async =>
      const VenueLocation(latitude: 25.01, longitude: 121.5);
}

Future<void> pumpUI(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> _mountPermissionScenario(
  WidgetTester tester,
  FakeLocalSource source,
  _Locations repository,
) async {
  final now = DateTime.now();
  final date = DateTime(now.year, now.month, now.day);
  final event = CosEvent(
    id: 'no-permission',
    name: '今日測試',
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
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        localLocationSourceProvider.overrideWithValue(source),
        locationRepositoryProvider.overrideWithValue(repository),
        requestBackgroundSharingProvider.overrideWithValue(() async => false),
        liveLocationSharingProvider.overrideWith((ref) {
          final sharing = LiveLocationSharing(
            source: source,
            beginSession: () {},
            endSession: () {},
            sessionActive: () => true,
            publish: (share, position, initial) => repository.shareLocation(
              eventId: share.eventId,
              dayIndex: share.dayIndex,
              latitude: position.latitude,
              longitude: position.longitude,
              visibility: share.visibility,
              expiresInMinutes: share.duration.inMinutes,
            ),
            remove: repository.stopSharingLocation,
          );
          ref.onDispose(sharing.dispose);
          return sharing;
        }),
        venueLocationRepositoryProvider.overrideWithValue(_Venue()),
        eventsProvider.overrideWith((ref) async => [event]),
        circlesProvider.overrideWith((ref) async => []),
      ],
      child: const MaterialApp(home: CurrentEventPage()),
    ),
  );
  await pumpUI(tester);
  await tester.pump(const Duration(seconds: 5));
  await pumpUI(tester);
}

class _GrantOnSharingSource extends FakeLocalSource {
  _GrantOnSharingSource() {
    allowed = LocationPermission.denied;
  }
  @override
  Future<LocationPermission> requestPermission() {
    if (prompts > 0) allowed = LocationPermission.whileInUse;
    return super.requestPermission();
  }
}
