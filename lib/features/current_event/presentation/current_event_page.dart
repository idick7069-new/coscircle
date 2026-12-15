import '../../../shared/widgets/photo_preview.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:intl/intl.dart';
import '../../../core/repositories/walking_route_repository.dart';
import 'map_heading.dart';
import 'walking_navigation.dart';
import 'widgets/walking_route_panel.dart';

import '../../../core/models/circle.dart';
import '../../../core/providers/theme_mode_provider.dart';
import 'pixel_map_visuals.dart';
import 'map_person_display.dart';
import '../../../core/api/api_client.dart';
import '../../../core/models/event.dart';
import '../../../core/models/venue_location.dart';
import '../../../core/repositories/venue_location_repository.dart';
import 'widgets/location_distance_confirmation.dart';
import 'meetup_form_values.dart';
import 'local_map_location.dart';
import 'live_location_sharing.dart';
import 'widgets/background_location_disclosure.dart';
import 'event_share_prompt.dart';
import 'web_maps.dart';
import '../../../core/models/event_day_item.dart';
import '../../../core/models/meetup_point.dart';
import '../../../core/models/recognition_request.dart';
import '../../../core/models/shared_location.dart';
import '../../../core/providers/event_providers.dart';
import '../../../core/repositories/location_repository.dart';
import '../../../core/repositories/profile_repository.dart';
import '../../../core/services/local_notification_service.dart';
import '../../../core/utils/event_day_display.dart';
import '../../../core/utils/error_message.dart';
import '../../../core/utils/picked_image_provider.dart';
import '../../../core/utils/participant_role_style.dart';
import '../../../shared/widgets/cos_ui.dart';
import '../../../shared/widgets/mimi_mascot.dart';
import '../../social/presentation/social_page.dart' show circlesProvider;
import '../../social/presentation/friendship_widgets.dart'
    show refreshFriendships;
import 'widgets/current_event_overlays.dart';

final sharedLocationsProvider = FutureProvider.autoDispose
    .family<List<SharedLocation>, (String, int, String)>((ref, scope) {
      return ref
          .watch(locationRepositoryProvider)
          .fetchMapLocations(scope.$1, scope.$2, scope.$3);
    });

final meetupPointsProvider = FutureProvider.autoDispose
    .family<List<MeetupPoint>, String>((ref, eventId) {
      return ref.watch(locationRepositoryProvider).fetchMeetups(eventId);
    });

final recognitionRequestsProvider = FutureProvider.autoDispose
    .family<List<RecognitionRequest>, String>((ref, eventId) {
      return ref.watch(locationRepositoryProvider).fetchRecognitions(eventId);
    });

enum LocationFilter { all, followed, circle, friends }

EventDayItem? resolveCurrentEventDay(
  List<CosEvent> events,
  CurrentEventTarget? target,
  DateTime now,
) {
  final today = taipeiDateTime(now);
  final active = expandEventDays(events)
      .where((day) => day.isJoined && day.status(today) == EventStatus.active)
      .toList();
  return active
          .where(
            (day) =>
                day.event.id == target?.eventId &&
                day.dayIndex == target?.dayIndex,
          )
          .firstOrNull ??
      active.firstOrNull;
}

RecognitionRequest? selectRecognitionNotice(
  List<RecognitionRequest> requests, {
  required int dayIndex,
  required DateTime now,
  Set<String> dismissed = const {},
}) {
  final eligible = requests
      .where(
        (request) =>
            !dismissed.contains(request.id) &&
            request.isNoticeAt(now, dayIndex),
      )
      .toList();
  eligible.sort(
    (a, b) =>
        (b.respondedAt ?? b.createdAt).compareTo(a.respondedAt ?? a.createdAt),
  );
  return eligible
          .where((request) => request.status == RecognitionStatus.pending)
          .firstOrNull ??
      eligible.firstOrNull;
}

class _LocationShareSettings {
  const _LocationShareSettings({
    required this.visibility,
    required this.expiresInMinutes,
    this.background = true,
  });

  final String visibility;
  final int expiresInMinutes;
  final bool background;
}

class CurrentEventPage extends ConsumerStatefulWidget {
  const CurrentEventPage({
    super.key,
    this.eventId,
    this.dayIndex = 1,
    this.onOpenEvents,
    this.isVisible = true,
  });

  final String? eventId;
  final int dayIndex;
  final VoidCallback? onOpenEvents;
  final bool isVisible;

  @override
  ConsumerState<CurrentEventPage> createState() => _CurrentEventPageState();
}

class _CurrentEventPageState extends ConsumerState<CurrentEventPage>
    with WidgetsBindingObserver {
  static const _defaultPosition = LatLng(25.033964, 121.564468);
  LocationFilter _filter = LocationFilter.all;
  MapPersonDisplayMode _personDisplayMode = MapPersonDisplayMode.avatar;
  Set<String> _desiredMarkerIconKeys = {};
  late final MapHeading _heading;
  double _mapZoom = 17;
  double _mapBearing = 0;
  WalkingTarget? _walkingTarget;
  WalkingRoute? _walkingRoute;
  ApiSession? _walkingSession;
  DateTime? _walkingCalculatedAt;
  bool _loadingRoute = false;
  String? _routeIssue;
  int _routeGeneration = 0;
  bool _routeDisclosureAccepted = false;
  bool _isSharing = false;
  String? _sharingProgress;
  bool _checkingSharePrompt = false;
  DateTime? _sharePromptCheckedAt;
  final _sharePromptGate = EventSharePromptGate();
  bool _preparingMeetup = false;
  late final LocalMapLocation _localLocation;
  bool _askedLocalPermission = false;
  bool _needsLocationPermission = true;
  late final LiveLocationSharing _liveSharing;
  bool _usingLiveLocation = false;
  DateTime? _lastLiveUpload;
  bool _centeredOnLocalPosition = false;
  bool _hasConfirmedLocationSharing = false;
  final LatLng _initialPosition = _defaultPosition;
  LatLng? _draftMeetupPosition;
  CurrentEventTarget? _selectedTarget;
  GoogleMapController? _mapController;
  Timer? _refreshTimer;
  MeetupSnapshot _meetupSnapshot = MeetupSnapshot();
  String? _snapshotScope;
  SharedLocation? _lastSelfVisual;
  int? _selfVisualSession;
  final Set<String> _dismissedRecognitions = {};
  final Map<String, BitmapDescriptor> _markerIcons = {};
  final Set<String> _loadingMarkerIcons = {};

  @override
  void initState() {
    super.initState();
    _heading = ref.read(mapHeadingFactoryProvider)();
    WidgetsBinding.instance.addObserver(this);
    _localLocation = LocalMapLocation(ref.read(localLocationSourceProvider));
    _localLocation.addListener(_onLocalLocationChanged);
    _heading.addListener(_onHeadingChanged);
    _liveSharing = ref.read(liveLocationSharingProvider);
    _liveSharing.addListener(_onLiveSharingChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncLocalLocation();
    });
    _updateRefreshTimer();
  }

  void _syncLocalLocation({AppLifecycleState? lifecycle}) {
    final state = lifecycle ?? WidgetsBinding.instance.lifecycleState;
    if (!widget.isVisible ||
        (state != null && state != AppLifecycleState.resumed)) {
      _localLocation.stop(preservePosition: widget.isVisible);
      _heading.stop();
      _clearWalkingRoute();
      if (mounted) setState(() {});
      return;
    }
    final live = _liveSharing.active;
    final fix = _liveSharing.lastPosition;
    if (live != null) {
      _usingLiveLocation = true;
      if (fix != null) _localLocation.showExternal(fix);
      return;
    }
    if (_usingLiveLocation || _liveSharing.busy) return;
    final prompt = !_askedLocalPermission;
    _askedLocalPermission = true;
    unawaited(_localLocation.start(requestPermission: prompt));
  }

  void _onLiveSharingChanged() {
    if (!mounted) return;
    setState(() {});
    final share = _liveSharing.active;
    final visible =
        widget.isVisible &&
        (WidgetsBinding.instance.lifecycleState == null ||
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed);
    if (share != null) {
      _usingLiveLocation = true;
      final fix = _liveSharing.lastPosition;
      if (visible && fix != null) _localLocation.showExternal(fix);
      if (_lastLiveUpload != _liveSharing.lastUploadedAt && visible) {
        _lastLiveUpload = _liveSharing.lastUploadedAt;
        ref.invalidate(sharedLocationsProvider);
      }
    } else if (_usingLiveLocation && !_liveSharing.busy) {
      _usingLiveLocation = false;
      unawaited(_resumeLocalAfterSharing());
    }
  }

  Future<void> _resumeLocalAfterSharing() async {
    try {
      await _liveSharing.released;
    } catch (_) {}
    if (mounted) _syncLocalLocation();
  }

  void _onHeadingChanged() {
    if (mounted) setState(() {});
  }

  void _onLocalLocationChanged() {
    if (!mounted) return;
    setState(() {
      if (_localLocation.enabled) _needsLocationPermission = false;
      if (_localLocation.issue != null) _needsLocationPermission = true;
    });
    final position = _localLocation.position;
    if (_localLocation.enabled &&
        widget.isVisible &&
        (WidgetsBinding.instance.lifecycleState == null ||
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed)) {
      _heading.start();
      _heading.acceptPosition(position);
    } else {
      _heading.stop();
    }
    if (position != null &&
        !_centeredOnLocalPosition &&
        _mapController != null) {
      _centeredOnLocalPosition = true;
      unawaited(
        _mapController!
            .animateCamera(
              CameraUpdate.newLatLngZoom(
                LatLng(position.latitude, position.longitude),
                17,
              ),
            )
            .catchError((Object _) {
              _centeredOnLocalPosition = false;
            }),
      );
    }
  }

  Future<void> _showMyLocalPosition() async {
    if (_liveSharing.active != null) {
      final fix = _liveSharing.lastPosition;
      _centeredOnLocalPosition = false;
      if (fix != null) _localLocation.showExternal(fix);
      return;
    }
    _localLocation.stop();
    _centeredOnLocalPosition = false;
    await _localLocation.start();
    if (!mounted || !widget.isVisible) return;
    final issue = _localLocation.issue;
    if (issue == null) return;
    final message = switch (issue) {
      LocalLocationIssue.serviceDisabled => '請開啟手機定位服務；位置只會顯示給自己。',
      LocalLocationIssue.denied => '尚未允許定位，請先授權以使用現場頁；不會分享你的位置。',
      LocalLocationIssue.deniedForever =>
        kIsWeb ? '請在瀏覽器的網站設定允許定位；位置只會顯示給自己。' : '請到系統設定允許定位；位置只會顯示給自己。',
      LocalLocationIssue.unavailable => '目前無法取得定位，請稍後再試。',
    };
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        action: !kIsWeb && issue == LocalLocationIssue.deniedForever
            ? SnackBarAction(
                label: '開啟設定',
                onPressed: Geolocator.openAppSettings,
              )
            : !kIsWeb && issue == LocalLocationIssue.serviceDisabled
            ? SnackBarAction(
                label: '開啟定位',
                onPressed: Geolocator.openLocationSettings,
              )
            : null,
      ),
    );
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _clearWalkingRoute();
    _heading.removeListener(_onHeadingChanged);
    _heading.dispose();
    _liveSharing.removeListener(_onLiveSharingChanged);
    _localLocation.removeListener(_onLocalLocationChanged);
    _localLocation.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant CurrentEventPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isVisible != widget.isVisible) {
      _updateRefreshTimer();
      _syncLocalLocation();
    }
    if (oldWidget.eventId != widget.eventId ||
        oldWidget.dayIndex != widget.dayIndex) {
      _selectedTarget = null;
      _resetEventScopedState();
    }
  }

  void _updateRefreshTimer() {
    _refreshTimer?.cancel();
    if (!widget.isVisible ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
      return;
    }
    var ticks = 0;
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _refreshCurrentEventData(locationsOnly: ++ticks % 2 != 0),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _syncLocalLocation(lifecycle: state);
    if (state == AppLifecycleState.resumed) {
      _updateRefreshTimer();
      if (widget.isVisible) _refreshCurrentEventData();
    } else {
      _refreshTimer?.cancel();
    }
  }

  @override
  Widget build(BuildContext context) {
    final mode = ref.watch(appThemeModeProvider);
    final palette = PixelMapPalette.forMode(mode);
    final mapIcons = ref.watch(pixelMapIconsProvider(mode)).value;
    final events = ref.watch(eventsProvider);
    final eventItems = events.whenOrNull(data: (items) => items);
    final switchTargets = _currentEventTargets(eventItems);
    final widgetTarget = widget.eventId == null
        ? null
        : CurrentEventTarget(
            eventId: widget.eventId!,
            dayIndex: widget.dayIndex,
          );
    final effectiveTarget = _selectedTarget ?? widgetTarget;
    final event = _currentEvent(eventItems, effectiveTarget);
    final eventId = event?.id;
    final dayIndex = event == null
        ? 1
        : _currentDayIndex(event, effectiveTarget);
    final snapshotScope = eventId == null ? null : '$eventId:$dayIndex';
    if (_snapshotScope != snapshotScope) {
      _resetEventScopedState();
      _snapshotScope = snapshotScope;
    }
    final isResolvingEvent = events.isLoading && !events.hasValue;
    final locations = event == null
        ? const AsyncData(<SharedLocation>[])
        : ref.watch(
            sharedLocationsProvider((event.id, dayIndex, _filter.name)),
          );
    if (event != null && locations.hasValue) {
      _scheduleEventSharePrompt(event, dayIndex, locations.value!);
    }
    final meetups = event == null
        ? const AsyncData(<MeetupPoint>[])
        : ref.watch(meetupPointsProvider(event.id));
    final recognitions = event == null
        ? const AsyncData(<RecognitionRequest>[])
        : ref.watch(recognitionRequestsProvider(event.id));
    final circles = ref.watch(circlesProvider);
    final circleItems =
        circles.whenOrNull(data: (items) => items) ?? const <CircleGroup>[];

    if (events.hasError && !events.hasValue) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: _CurrentEventStateCard(
                icon: Icons.wifi_off_outlined,
                title: '活動載入失敗',
                subtitle: userFacingError(events.error!),
                accentColor: Theme.of(context).colorScheme.error,
                child: FilledButton.icon(
                  onPressed: () => ref.invalidate(eventsProvider),
                  icon: const Icon(Icons.refresh),
                  label: const Text('重新載入活動'),
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (_needsLocationPermission) {
      final issue = _localLocation.issue;
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: CosCard(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.location_on_outlined, size: 40),
                    const SizedBox(height: 16),
                    Text(
                      issue == LocalLocationIssue.unavailable
                          ? '暫時無法取得位置'
                          : '先開啟定位，開始使用現場',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      issue == LocalLocationIssue.serviceDisabled
                          ? '請開啟裝置定位服務，才能查看自己的位置與使用現場功能。'
                          : issue == LocalLocationIssue.unavailable
                          ? '若已允許網站定位，請確認系統定位服務可用，並保持這個分頁開啟後重試。'
                          : '定位用來顯示你的位置。只有開啟「即時分享位置」後，選定的對象才看得到你。',
                      textAlign: TextAlign.center,
                    ),
                    if (issue == null)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: CircularProgressIndicator(),
                      ),
                    if (issue != null)
                      FilledButton.icon(
                        onPressed: () async {
                          if (issue == LocalLocationIssue.deniedForever) {
                            if (!kIsWeb) await Geolocator.openAppSettings();
                          } else if (issue ==
                              LocalLocationIssue.serviceDisabled) {
                            if (!kIsWeb) {
                              await Geolocator.openLocationSettings();
                            }
                          } else {
                            _localLocation.stop();
                            await _localLocation.start(requestPermission: true);
                          }
                        },
                        icon: const Icon(Icons.my_location),
                        label: Text(
                          issue == LocalLocationIssue.deniedForever ||
                                  issue == LocalLocationIssue.serviceDisabled
                              ? '開啟設定'
                              : issue == LocalLocationIssue.unavailable
                              ? '重新取得位置'
                              : '允許定位',
                        ),
                      ),
                    if (kIsWeb && issue == LocalLocationIssue.deniedForever)
                      const Text('請在瀏覽器的網站設定中允許定位。'),
                    if (widget.onOpenEvents != null)
                      TextButton(
                        onPressed: widget.onOpenEvents,
                        child: const Text('前往活動'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (isResolvingEvent) {
      return Scaffold(
        body: SafeArea(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const _CurrentEventLoadingCard(),
              TextButton.icon(
                onPressed: () => ref.invalidate(eventsProvider),
                icon: const Icon(Icons.refresh),
                label: const Text('重新載入活動'),
              ),
            ],
          ),
        ),
      );
    }

    final mapSdk = kIsWeb
        ? ref.watch(webMapsSdkProvider)
        : const AsyncData(true);
    // Preserve the platform view during a scope change, clearing old markers.
    final displayedLocations = locations.isLoading && !locations.hasValue
        ? const AsyncData<List<SharedLocation>>([])
        : locations;
    return Scaffold(
      appBar: null,
      body: SafeArea(
        child: displayedLocations.when(
          data: (items) {
            final dayLocations = items
                .where((item) => item.dayIndex == dayIndex)
                .toList();
            final live = _liveSharing.active;
            final fix = _liveSharing.lastPosition;
            final mySharedLocation =
                dayLocations.where((item) => item.isMe).firstOrNull ??
                (live?.eventId == eventId &&
                        live?.dayIndex == dayIndex &&
                        fix != null
                    ? SharedLocation(
                        userId: 'me',
                        nickname: '我',
                        role: 'self',
                        latitude: fix.latitude,
                        longitude: fix.longitude,
                        sharedAt: _liveSharing.lastUploadedAt ?? DateTime.now(),
                        dayIndex: dayIndex,
                        visibility: live!.visibility,
                        expiresAt: live.expiresAt,
                        isMe: true,
                      )
                    : null);
            final session = ref.read(apiClientProvider).sessionVersion;
            if (_selfVisualSession != session) _lastSelfVisual = null;
            _selfVisualSession = session;
            final own = dayLocations.where((item) => item.isMe).firstOrNull;
            if (!locations.isLoading || own != null) _lastSelfVisual = own;
            final selfVisual =
                own ?? (locations.isLoading ? _lastSelfVisual : null);
            _warmMarkerIcons([
              ...dayLocations,
              if (own == null && selfVisual != null) selfVisual,
            ]);
            _detectMeetupNotifications(
              meetups.hasError || meetups.isLoading
                  ? null
                  : meetups.whenOrNull(data: (items) => items),
            );
            final meetupItems = _meetupSnapshot.items
                .where((item) => item.isActiveAt(DateTime.now()))
                .toList();
            final recognitionItems =
                recognitions.whenOrNull(data: (items) => items) ??
                const <RecognitionRequest>[];
            final noticeRecognition = selectRecognitionNotice(
              recognitionItems,
              dayIndex: dayIndex,
              now: DateTime.now(),
              dismissed: _dismissedRecognitions,
            );
            final activeMeetup = _activeMeetup(meetupItems);
            final destination = _walkingTarget == null
                ? null
                : visibleWalkingDestination(
                    _walkingTarget!,
                    _filtered(dayLocations),
                    meetups.value ?? const [],
                    DateTime.now(),
                  );
            final routeAllowed =
                widget.isVisible &&
                _walkingSession?.isActive == true &&
                destination != null &&
                !locations.hasError &&
                !meetups.hasError &&
                (_walkingCalculatedAt == null ||
                    DateTime.now().difference(_walkingCalculatedAt!) <
                        const Duration(minutes: 15));
            final routeMoved =
                _walkingRoute != null &&
                destination != null &&
                Geolocator.distanceBetween(
                      destination.latitude,
                      destination.longitude,
                      _walkingRoute!.destination.latitude,
                      _walkingRoute!.destination.longitude,
                    ) >
                    10;
            final visibleRoute = routeAllowed && !routeMoved
                ? _walkingRoute
                : null;
            if (_walkingTarget != null &&
                (!routeAllowed || routeMoved) &&
                !_loadingRoute) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) setState(_clearWalkingRoute);
              });
            }
            final direction = widget.isVisible && _localLocation.enabled
                ? _heading.degrees
                : null;
            return Stack(
              children: [
                if (mapSdk.value == true)
                  GoogleMap(
                    style: palette.style,
                    // Keep provider attribution above the floating radar panel.
                    padding: EdgeInsets.fromLTRB(
                      12,
                      _walkingTarget == null
                          ? 86
                          : 86 + MediaQuery.sizeOf(context).height * 0.30,
                      12,
                      100,
                    ),
                    initialCameraPosition: CameraPosition(
                      target: _localLocation.position == null
                          ? _initialPosition
                          : LatLng(
                              _localLocation.position!.latitude,
                              _localLocation.position!.longitude,
                            ),
                      zoom: _localLocation.position == null ? 15 : 17,
                    ),
                    onMapCreated: (controller) {
                      _mapController = controller;
                      _centeredOnLocalPosition = false;
                      if (visibleRoute != null) {
                        _centeredOnLocalPosition = true;
                        unawaited(_fitWalkingRoute(visibleRoute));
                      } else {
                        _onLocalLocationChanged();
                      }
                    },
                    onCameraMove: (camera) {
                      if ((camera.zoom - _mapZoom).abs() > 0.05 ||
                          (camera.bearing - _mapBearing).abs() > 0.5) {
                        setState(() {
                          _mapZoom = camera.zoom;
                          _mapBearing = camera.bearing;
                        });
                      }
                    },
                    myLocationButtonEnabled: false,
                    myLocationEnabled: false,
                    polylines: {
                      if (visibleRoute != null)
                        Polyline(
                          polylineId: const PolylineId('walking-route'),
                          points: visibleRoute.points,
                          color: palette.primary,
                          width: 6,
                          zIndex: 20,
                        ),
                    },
                    polygons: {
                      if (direction != null && _localLocation.position != null)
                        Polygon(
                          polygonId: const PolygonId('private-direction'),
                          points: directionFan(
                            LatLng(
                              _localLocation.position!.latitude,
                              _localLocation.position!.longitude,
                            ),
                            direction,
                            zoom: _mapZoom,
                            halfAngle: _heading.fanHalfAngle,
                          ),
                          fillColor: palette.primary.withValues(
                            alpha: _heading.approximate ? 0.12 : 0.18,
                          ),
                          strokeColor: Colors.transparent,
                          strokeWidth: 0,
                          zIndex: 999,
                        ),
                    },
                    circles: {
                      if (widget.isVisible && _localLocation.position != null)
                        Circle(
                          circleId: const CircleId('local-device-position'),
                          center: LatLng(
                            _localLocation.position!.latitude,
                            _localLocation.position!.longitude,
                          ),
                          radius: 5,
                          fillColor: palette.primary,
                          strokeColor: palette.panel,
                          strokeWidth: 2,
                          zIndex: 1000,
                        ),
                    },
                    onLongPress: (position) {
                      setState(() => _draftMeetupPosition = position);
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(const SnackBar(content: Text('已放置集合點草稿')));
                    },
                    markers: _markersFor(
                      dayLocations,
                      meetupItems,
                      eventId,
                      mapIcons,
                      selfVisual: selfVisual,
                    ),
                  ),
                if (mapSdk.value != true)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.map_outlined, size: 40),
                          const SizedBox(height: 12),
                          Text(
                            mapSdk.isLoading
                                ? '地圖載入中…'
                                : '網頁地圖暫時無法載入，請重試或使用手機 App。',
                            textAlign: TextAlign.center,
                          ),
                          if (!mapSdk.isLoading)
                            TextButton(
                              onPressed: () =>
                                  ref.invalidate(webMapsSdkProvider),
                              child: const Text('重新載入地圖'),
                            ),
                        ],
                      ),
                    ),
                  ),
                Positioned(
                  left: 16,
                  right: 16,
                  top: 12,
                  child: _EventMapHeader(
                    event: event,
                    dayIndex: dayIndex,
                    filter: _filter,
                    personDisplayMode: _personDisplayMode,
                    onPersonDisplayChanged: (mode) =>
                        setState(() => _personDisplayMode = mode),
                    visibleCount: _filtered(dayLocations).length,
                    totalCount: dayLocations.length,
                    switchTargets: switchTargets,
                    selectedTarget: CurrentEventTarget(
                      eventId: event?.id ?? '',
                      dayIndex: dayIndex,
                    ),
                    onTargetChanged: _selectCurrentTarget,
                    onFilterChanged: (value) => setState(() => _filter = value),
                    onRefresh: _refreshCurrentEventData,
                    localLocationEnabled: _localLocation.enabled,
                    heading: direction,
                    mapBearing: _mapBearing,
                    headingLabel: _heading.label,
                    onMyLocation: _showMyLocalPosition,
                  ),
                ),
                if (_walkingTarget != null)
                  Positioned(
                    left: 16,
                    right: 16,
                    top: 86,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * 0.30,
                      ),
                      child: SingleChildScrollView(
                        child: WalkingRoutePanel(
                          label: _walkingTarget!.label,
                          route: visibleRoute,
                          loading: _loadingRoute,
                          issue: _routeIssue,
                          onRefresh: () => _navigateTo(_walkingTarget!),
                          onClose: () => setState(_clearWalkingRoute),
                        ),
                      ),
                    ),
                  )
                else if (noticeRecognition != null)
                  Positioned(
                    left: 16,
                    right: 16,
                    top: 86,
                    child: RecognitionNoticeCard(
                      request: noticeRecognition,
                      onDismiss: () => setState(() {
                        _dismissedRecognitions.add(noticeRecognition.id);
                      }),
                      onCome: () => _respondRecognition(
                        noticeRecognition,
                        RecognitionStatus.accepted,
                      ),
                      onBusy: () => _respondRecognition(
                        noticeRecognition,
                        RecognitionStatus.declined,
                      ),
                    ),
                  )
                else if (activeMeetup != null && eventId != null)
                  Positioned(
                    left: 16,
                    right: 16,
                    top: 86,
                    child: MeetupNoticeCard(
                      meetup: activeMeetup,
                      onNavigate: () =>
                          _navigateTo(_meetupTarget(activeMeetup)),
                      onEdit: activeMeetup.isMine && circleItems.isNotEmpty
                          ? () => _showMeetupSheet(
                              eventId,
                              circleItems,
                              meetup: activeMeetup,
                            )
                          : null,
                      onCancel: activeMeetup.isMine
                          ? () => _confirmDeleteMeetup(eventId, activeMeetup)
                          : null,
                    ),
                  ),
                if (event == null)
                  Positioned.fill(
                    child: LayoutBuilder(
                      builder: (context, constraints) => Padding(
                        padding: EdgeInsets.fromLTRB(
                          24,
                          (constraints.maxHeight * 0.3).clamp(88.0, 166.0),
                          24,
                          16,
                        ),
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: SingleChildScrollView(
                            child: _CurrentEventEmptyCard(
                              onOpenEvents: widget.onOpenEvents,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (meetups.hasError && eventId != null)
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 90,
                    child: MaterialBanner(
                      content: const Text('集合點更新失敗，保留上次資料'),
                      actions: [
                        TextButton(
                          onPressed: () =>
                              ref.invalidate(meetupPointsProvider(eventId)),
                          child: const Text('重試'),
                        ),
                      ],
                    ),
                  ),
                if (eventId != null)
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 16,
                    child: _MapActionDock(
                      circleItems: circleItems,
                      visibleCount: _filtered(dayLocations).length,
                      totalCount: dayLocations.length,
                      activeMeetup: activeMeetup,
                      isSharing: _isSharing,
                      pendingMessage: _sharingProgress,
                      mySharedLocation: mySharedLocation,
                      liveSharing:
                          _liveSharing.active?.eventId == eventId &&
                          _liveSharing.active?.dayIndex == dayIndex,
                      liveBackground: _liveSharing.active?.background == true,
                      liveMessage: _liveSharing.message,
                      onMeetup: circleItems.isEmpty
                          ? null
                          : () => _showMeetupSheet(eventId, circleItems),
                      onShareLocation: _isSharing
                          ? null
                          : () => _shareLocation(eventId, dayIndex),
                      onUpdateLocation: mySharedLocation == null || _isSharing
                          ? null
                          : () => _updateSharedLocation(eventId, dayIndex),
                      onStopSharing: mySharedLocation == null || _isSharing
                          ? null
                          : () => _stopSharingLocation(eventId),
                      onStealthMode: _isSharing
                          ? null
                          : () => _enableStealthMode(eventId),
                    ),
                  ),
              ],
            );
          },
          error: (error, stack) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: _CurrentEventErrorCard(message: '位置載入失敗：$error'),
              ),
            ),
          ),
          loading: () => LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight - 32).clamp(
                    0.0,
                    double.infinity,
                  ),
                ),
                child: const Center(child: _CurrentEventLoadingCard()),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _refreshCurrentEventData({bool locationsOnly = false}) {
    if (!mounted) return;
    setState(() {});
    final events = ref.read(eventsProvider).whenOrNull(data: (items) => items);
    final event = _currentEvent(events, _effectiveTarget);
    if (event == null) return;
    ref.invalidate(sharedLocationsProvider);
    if (locationsOnly) return;
    ref.invalidate(meetupPointsProvider(event.id));
    ref.invalidate(recognitionRequestsProvider(event.id));
  }

  void _selectCurrentTarget(CurrentEventTarget target) {
    setState(() {
      _selectedTarget = target;
      _resetEventScopedState();
    });
    ref
        .read(selectedCurrentEventTargetProvider.notifier)
        .select(target.eventId, dayIndex: target.dayIndex);
  }

  void _resetEventScopedState() {
    _lastSelfVisual = null;
    _selfVisualSession = null;
    _clearWalkingRoute();
    _draftMeetupPosition = null;
    _meetupSnapshot = MeetupSnapshot();
    _sharePromptCheckedAt = null;
  }

  CurrentEventTarget? get _effectiveTarget {
    if (_selectedTarget != null) return _selectedTarget;
    final eventId = widget.eventId;
    if (eventId == null) return null;
    return CurrentEventTarget(eventId: eventId, dayIndex: widget.dayIndex);
  }

  void _detectMeetupNotifications(List<MeetupPoint>? meetups) {
    for (final message in _meetupSnapshot.update(meetups, DateTime.now())) {
      final api = ref.read(apiClientProvider);
      final version = api.sessionVersion;
      final scope = _snapshotScope;
      unawaited(
        LocalNotificationService.instance
            .showMeetupChanged(
              message,
              canDeliver: () =>
                  mounted &&
                  widget.isVisible &&
                  api.sessionVersion == version &&
                  _snapshotScope == scope,
            )
            .catchError((Object _) {}),
      );
    }
  }

  List<EventDayItem> _currentEventTargets(List<CosEvent>? events) {
    if (events == null) return const [];
    final now = taipeiDateTime(DateTime.now());
    final targets = expandEventDays(events)
        .where(
          (item) => item.isJoined && item.status(now) == EventStatus.active,
        )
        .toList();
    targets.sort((a, b) => a.date.compareTo(b.date));
    return targets;
  }

  CosEvent? _currentEvent(List<CosEvent>? events, CurrentEventTarget? target) {
    if (events == null) return null;
    return resolveCurrentEventDay(events, target, DateTime.now())?.event;
  }

  int _currentDayIndex(CosEvent event, CurrentEventTarget? target) {
    return resolveCurrentEventDay([event], target, DateTime.now())?.dayIndex ??
        1;
  }

  Set<Marker> _markersFor(
    List<SharedLocation> items,
    List<MeetupPoint> meetups,
    String? eventId,
    PixelMapIcons? icons, {
    SharedLocation? selfVisual,
  }) {
    final local = widget.isVisible ? _localLocation.position : null;
    final locationMarkers = _filtered(items)
        .where((location) => !location.isMe || local == null)
        .map((location) {
          final markerIconKey = _markerIconKey(location);
          return Marker(
            markerId: MarkerId('user-${location.userId}'),
            anchor: _personMarkerAnchor(location),
            position: LatLng(location.latitude, location.longitude),
            icon:
                _markerIcons[markerIconKey] ??
                (location.isMe ? icons?.self : icons?.peer) ??
                BitmapDescriptor.defaultMarkerWithHue(
                  location.isMe
                      ? BitmapDescriptor.hueAzure
                      : BitmapDescriptor.hueRose,
                ),
            infoWindow: InfoWindow(
              title: location.isMe
                  ? '我：${location.nickname}'
                  : location.nickname,
              snippet:
                  '${location.isCircleMember ? '小圈圈成員 · ' : ''}${_roleText(location)} · ${_elapsedText(location)}',
            ),
            onTap: () {
              if (eventId != null) {
                _showLocationSheet(location, eventId);
              }
            },
          );
        });
    final meetupMarkers = meetups.map((meetup) {
      return Marker(
        markerId: MarkerId('meetup-${meetup.id}'),
        anchor: const Offset(0.5, 0.9),
        position: LatLng(meetup.latitude, meetup.longitude),
        icon:
            icons?.meeting ??
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
        infoWindow: InfoWindow(
          title: '集合：${meetup.circleName}',
          snippet:
              '${DateFormat('MM/dd HH:mm').format(taipeiDateTime(meetup.meetAt))} · ${meetup.description}',
        ),
        draggable: eventId != null && meetup.isMine,
        onDragEnd: eventId != null && meetup.isMine
            ? (position) => _updateMeetupPosition(eventId, meetup, position)
            : null,
        onTap: () => eventId == null
            ? _navigateTo(_meetupTarget(meetup))
            : _showMeetupDetailSheet(eventId, meetup),
      );
    });
    final draftMarker = _draftMeetupPosition == null
        ? const <Marker>[]
        : [
            Marker(
              markerId: const MarkerId('meetup-draft'),
              anchor: const Offset(0.5, 0.9),
              position: _draftMeetupPosition!,
              icon:
                  icons?.draft ??
                  BitmapDescriptor.defaultMarkerWithHue(
                    BitmapDescriptor.hueYellow,
                  ),
              draggable: true,
              onDragEnd: (position) =>
                  setState(() => _draftMeetupPosition = position),
              infoWindow: const InfoWindow(title: '集合點草稿'),
            ),
          ];
    final mine = items.where((item) => item.isMe).firstOrNull;
    final localVisual = mine ?? selfVisual;
    return {
      ...locationMarkers,
      ...meetupMarkers,
      ...draftMarker,
      if (local != null)
        Marker(
          markerId: const MarkerId('local-device-avatar'),
          anchor: localVisual == null
              ? const Offset(0.5, 0.9)
              : _personMarkerAnchor(localVisual),
          position: LatLng(local.latitude, local.longitude),
          icon:
              (localVisual == null
                  ? null
                  : _markerIcons[_markerIconKey(localVisual)]) ??
              icons?.self ??
              BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
          zIndexInt: 1000,
          infoWindow: InfoWindow(
            title: '我的即時位置',
            snippet:
                mine != null ||
                    (_liveSharing.active != null &&
                        _snapshotScope ==
                            '${_liveSharing.active!.eventId}:${_liveSharing.active!.dayIndex}')
                ? '分享中 · 可隨時停止'
                : '僅自己可見 · 尚未分享',
          ),
          onTap: mine != null && eventId != null
              ? () => _showLocationSheet(mine, eventId)
              : null,
        ),
    };
  }

  Offset _personMarkerAnchor(SharedLocation person) =>
      _markerIcons.containsKey(_markerIconKey(person)) &&
          mapPersonVisual(person, _personDisplayMode).characterName.isNotEmpty
      ? const Offset(0.5, 98 / 106)
      : const Offset(0.5, 0.9);

  List<SharedLocation> _filtered(List<SharedLocation> items) {
    return switch (_filter) {
      LocationFilter.followed =>
        items.where((item) => item.isFollowed || item.isMe).toList(),
      LocationFilter.circle =>
        items.where((item) => item.isCircleMember || item.isMe).toList(),
      LocationFilter.friends =>
        items.where((item) => item.isFriend || item.isMe).toList(),
      LocationFilter.all => items,
    };
  }

  void _warmMarkerIcons(List<SharedLocation> items) {
    final keys = items.map(_markerIconKey).toSet();
    _desiredMarkerIconKeys = keys;
    _markerIcons.removeWhere((key, _) => !keys.contains(key));
    for (final location in items) {
      final key = _markerIconKey(location);
      if (_markerIcons.containsKey(key) || _loadingMarkerIcons.contains(key)) {
        continue;
      }
      final palette = PixelMapPalette.forMode(ref.read(appThemeModeProvider));
      final session = ref.read(apiClientProvider).sessionVersion;
      _loadingMarkerIcons.add(key);
      _buildAvatarMarker(location, palette)
          .then((icon) {
            if (!mounted) return;
            _loadingMarkerIcons.remove(key);
            // Old theme/session completions must never repopulate the current map.
            if (session != ref.read(apiClientProvider).sessionVersion ||
                key != _markerIconKey(location) ||
                !_desiredMarkerIconKeys.contains(key)) {
              return;
            }
            setState(() => _markerIcons[key] = icon);
          })
          .catchError((Object _) {
            _loadingMarkerIcons.remove(key);
            // The generic pixel icon remains usable if decoding fails.
          });
    }
  }

  String _markerIconKey(SharedLocation location) =>
      '${ref.read(appThemeModeProvider).name}:${ref.read(apiClientProvider).sessionVersion}:'
      '$_snapshotScope:${_personDisplayMode.name}:${location.dayIndex}:'
      '${location.userId}:${location.nickname}:${location.avatarUrl}:${location.role}:${location.isMe}:${location.isCircleMember}:'
      '${mapPersonVisual(location, _personDisplayMode)}';

  Future<BitmapDescriptor> _buildAvatarMarker(
    SharedLocation location,
    PixelMapPalette palette,
  ) async {
    final visual = mapPersonVisual(location, _personDisplayMode);
    final image = await resolveMarkerAvatar(
      pickedImageProvider(visual.imageUrl),
    );
    try {
      return await pixelPersonMarker(
        palette,
        avatar: image,
        isSelf: location.isMe,
        circleMember: location.isCircleMember,
        nickname: location.nickname,
        characterName: visual.characterName,
        roleMark: mapPersonRoleMark(location.role),
      );
    } finally {
      image?.dispose();
    }
  }

  MeetupPoint? _activeMeetup(List<MeetupPoint> meetups) {
    if (meetups.isEmpty) return null;
    final now = DateTime.now();
    final upcoming = meetups
        .where(
          (meetup) =>
              meetup.meetAt.isAfter(now.subtract(const Duration(minutes: 10))),
        )
        .toList();
    if (upcoming.isEmpty) return null;
    upcoming.sort((a, b) => a.meetAt.compareTo(b.meetAt));
    return upcoming.first;
  }

  void _clearWalkingRoute() {
    _routeGeneration++;
    _walkingSession?.cancel();
    _walkingSession = null;
    _walkingTarget = null;
    _walkingRoute = null;
    _walkingCalculatedAt = null;
    _loadingRoute = false;
    _routeIssue = null;
  }

  WalkingTarget _meetupTarget(MeetupPoint point) => WalkingTarget(
    eventId: point.eventId,
    dayIndex: int.tryParse(_snapshotScope?.split(':').last ?? '') ?? 1,
    kind: 'meetup',
    id: point.id,
    label: '集合：${point.circleName}',
  );
  WalkingTarget _personTarget(String eventId, SharedLocation person) =>
      WalkingTarget(
        eventId: eventId,
        dayIndex: person.dayIndex,
        kind: 'user',
        id: person.userId,
        label: person.nickname,
      );

  Future<void> _navigateTo(WalkingTarget target) async {
    if (!_routeDisclosureAccepted) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('在 App 內查看步行路線'),
          content: const Text(
            '計算時會將這次的位置與目的地交由 Google 規劃路線，不會開啟位置分享。路線由 Google 提供，可能未涵蓋部分人行道或步道，請依現場路況行走。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('查看路線'),
            ),
          ],
        ),
      );
      if (!mounted || accepted != true) return;
      _routeDisclosureAccepted = true;
    }
    if (!widget.isVisible ||
        _snapshotScope != '${target.eventId}:${target.dayIndex}') {
      return;
    }
    _clearWalkingRoute();
    final generation = _routeGeneration;
    setState(() {
      _walkingTarget = target;
      _loadingRoute = true;
    });
    try {
      final session = ref.read(apiClientProvider).captureSession();
      _walkingSession = session;
      final fix = await currentSharingPosition(
        ref.read(localLocationSourceProvider),
        recentPosition: _localLocation.position,
      );
      session.checkActive();
      if (!mounted || generation != _routeGeneration) return;
      if (!fix.accuracy.isFinite || fix.accuracy > 100) {
        throw Exception('目前定位不夠精確，請移至訊號較好的地方重試');
      }
      final route = await ref
          .read(walkingRouteRepositoryProvider)
          .fetch(target, LatLng(fix.latitude, fix.longitude), session);
      if (!mounted || generation != _routeGeneration || !session.isActive) {
        return;
      }
      setState(() {
        _walkingRoute = route;
        _walkingCalculatedAt = DateTime.now();
        _loadingRoute = false;
      });
      await WidgetsBinding.instance.endOfFrame;
      if (mounted && generation == _routeGeneration && session.isActive) {
        await _fitWalkingRoute(route);
      }
    } catch (error) {
      if (mounted && generation == _routeGeneration) {
        setState(() {
          _loadingRoute = false;
          _walkingRoute = null;
          _routeIssue = userFacingError(error);
        });
      }
    }
  }

  Future<void> _fitWalkingRoute(WalkingRoute route) async {
    final controller = _mapController;
    if (controller == null || !mounted) return;
    final latitudes = route.points.map((p) => p.latitude),
        longitudes = route.points.map((p) => p.longitude);
    final south = latitudes.reduce((a, b) => a < b ? a : b),
        north = latitudes.reduce((a, b) => a > b ? a : b);
    final west = longitudes.reduce((a, b) => a < b ? a : b),
        east = longitudes.reduce((a, b) => a > b ? a : b);
    try {
      await controller.animateCamera(
        CameraUpdate.newLatLngBounds(
          LatLngBounds(
            southwest: LatLng(south - 0.0001, west - 0.0001),
            northeast: LatLng(north + 0.0001, east + 0.0001),
          ),
          MediaQuery.sizeOf(context).height < 640 ? 48 : 70,
        ),
      );
    } catch (_) {}
  }

  Future<void> _respondRecognition(
    RecognitionRequest request,
    RecognitionStatus status,
  ) async {
    try {
      await ref
          .read(locationRepositoryProvider)
          .respondRecognition(requestId: request.id, status: status);
      ref.invalidate(recognitionRequestsProvider(request.eventId));
      if (!mounted) return;
      setState(() => _dismissedRecognitions.add(request.id));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '已回覆：${status == RecognitionStatus.accepted ? '快來' : '當前不方便'}',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      final message = userFacingError(error);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('回覆失敗：$message')));
    }
  }

  Future<void> _requestRecognition(
    String eventId,
    SharedLocation location,
  ) async {
    try {
      await ref
          .read(locationRepositoryProvider)
          .requestRecognition(
            eventId: eventId,
            dayIndex: location.dayIndex,
            targetUserId: location.userId,
          );
      ref.invalidate(recognitionRequestsProvider(eventId));
      if (!mounted) return;
      Navigator.of(context).pop();
      await _navigateTo(_personTarget(eventId, location));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已通知 ${location.nickname} 你要過去認親')),
      );
    } catch (error) {
      if (!mounted) return;
      final message = userFacingError(error);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('認親通知失敗：$message')));
    }
  }

  Future<void> _updateMeetupPosition(
    String eventId,
    MeetupPoint meetup,
    LatLng position,
  ) async {
    try {
      await ref
          .read(locationRepositoryProvider)
          .updateMeetup(
            eventId: eventId,
            meetupId: meetup.id,
            circleId: meetup.circleId,
            latitude: position.latitude,
            longitude: position.longitude,
            description: meetup.description,
            meetAt: meetup.meetAt,
          );
      ref.invalidate(meetupPointsProvider(eventId));
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已更新集合位置並通知成員')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('更新集合位置失敗：${userFacingError(error)}')),
      );
    }
  }

  void _showMeetupDetailSheet(String eventId, MeetupPoint meetup) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: CosGradientPanel(
              icon: Icons.flag_circle_outlined,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CosSectionHeader(
                    title: '${meetup.circleName} 集合',
                    subtitle: meetup.description.isEmpty
                        ? '集合點已設定'
                        : meetup.description,
                    icon: Icons.flag_circle_outlined,
                    trailing: CosBadge(
                      label: DateFormat(
                        'MM/dd HH:mm',
                      ).format(taipeiDateTime(meetup.meetAt)),
                      icon: Icons.schedule,
                      highlighted: true,
                      color: scheme.tertiary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: CosMetricTile(
                          icon: Icons.place_outlined,
                          label: '集合座標',
                          value:
                              '${meetup.latitude.toStringAsFixed(4)}, ${meetup.longitude.toStringAsFixed(4)}',
                          color: scheme.primary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: CosMetricTile(
                          icon: Icons.groups_2_outlined,
                          label: '通知對象',
                          value: meetup.circleName,
                          color: scheme.secondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(context).pop();
                            _navigateTo(_meetupTarget(meetup));
                          },
                          icon: const Icon(Icons.navigation),
                          label: const Text('導航'),
                        ),
                      ),
                      if (meetup.isMine) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () {
                              Navigator.of(context).pop();
                              final circles =
                                  ref
                                      .read(circlesProvider)
                                      .whenOrNull(data: (items) => items) ??
                                  const <CircleGroup>[];
                              if (circles.isEmpty) return;
                              _showMeetupSheet(
                                eventId,
                                circles,
                                meetup: meetup,
                              );
                            },
                            icon: const Icon(Icons.edit_location_alt_outlined),
                            label: const Text('編輯'),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (meetup.isMine) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: TextButton.icon(
                        onPressed: () {
                          Navigator.of(context).pop();
                          _confirmDeleteMeetup(eventId, meetup);
                        },
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('取消集合'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmDeleteMeetup(String eventId, MeetupPoint meetup) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => _RadarConfirmDialog(
        icon: Icons.delete_outline,
        title: '取消集合',
        message: '確定要取消「${meetup.circleName}」的集合通知？小圈圈成員會看不到這個集合點。',
        cancelLabel: '保留',
        confirmLabel: '取消集合',
        confirmIcon: Icons.delete_outline,
      ),
    );
    if (confirmed != true) return;
    try {
      await ref
          .read(locationRepositoryProvider)
          .deleteMeetup(eventId: eventId, meetupId: meetup.id);
      ref.invalidate(meetupPointsProvider(eventId));
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已取消集合點')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('取消集合失敗：$error')));
    }
  }

  Future<void> _showMeetupSheet(
    String eventId,
    List<CircleGroup> circles, {
    MeetupPoint? meetup,
  }) async {
    if (_preparingMeetup || circles.isEmpty) return;
    final scope = _snapshotScope;
    _preparingMeetup = true;
    LatLng? position;
    try {
      VenueLocation? venue;
      if (meetup == null && _draftMeetupPosition == null) {
        venue = await ref.read(venueLocationRepositoryProvider).fetch(eventId);
      }
      position = initialMeetupPosition(
        existing: meetup == null
            ? null
            : LatLng(meetup.latitude, meetup.longitude),
        draft: _draftMeetupPosition,
        venue: venue,
      );
    } catch (_) {
      // Do not substitute unrelated coordinates when venue lookup fails.
    } finally {
      _preparingMeetup = false;
    }
    if (!mounted || scope != _snapshotScope) return;
    if (position == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('無法取得活動地點座標，請先在地圖長按選擇集合位置，或稍後再試')),
      );
      return;
    }
    final initialTime = meetup?.meetAt ?? initialMeetupTime(DateTime.now());
    if (initialTime == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('今天已無可用的集合時間，請明天再建立集合點')));
      return;
    }
    var description = meetup?.description ?? '';
    final initialCircleId = meetup?.circleId;
    var selectedCircleId =
        initialCircleId != null &&
            circles.any((circle) => circle.id == initialCircleId)
        ? initialCircleId
        : circles.first.id;
    var selectedPosition = position;
    var meetAt = initialTime;
    var isSaving = false;
    GoogleMapController? pickerMapController;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final scheme = Theme.of(context).colorScheme;
            Future<void> useCurrentLocation() async {
              try {
                final position = await _currentPosition();
                if (!context.mounted ||
                    ModalRoute.of(context)?.isCurrent != true) {
                  return;
                }
                setSheetState(() {
                  selectedPosition = LatLng(
                    position.latitude,
                    position.longitude,
                  );
                });
                await pickerMapController?.animateCamera(
                  CameraUpdate.newLatLngZoom(selectedPosition, 17),
                );
              } catch (error) {
                if (!context.mounted ||
                    ModalRoute.of(context)?.isCurrent != true) {
                  return;
                }
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text('定位失敗：$error')));
              }
            }

            Future<void> saveMeetup() async {
              if (isSaving) return;
              final timeError = meetupTimeValidationMessage(
                meetAt,
                now: DateTime.now(),
                original: meetup?.meetAt,
              );
              if (timeError != null) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(timeError)));
                return;
              }
              setSheetState(() => isSaving = true);
              try {
                if (meetup == null) {
                  await ref
                      .read(locationRepositoryProvider)
                      .createMeetup(
                        eventId: eventId,
                        circleId: selectedCircleId,
                        latitude: selectedPosition.latitude,
                        longitude: selectedPosition.longitude,
                        description: description.trim(),
                        meetAt: meetAt,
                      );
                } else {
                  await ref
                      .read(locationRepositoryProvider)
                      .updateMeetup(
                        eventId: eventId,
                        meetupId: meetup.id,
                        circleId: selectedCircleId,
                        latitude: selectedPosition.latitude,
                        longitude: selectedPosition.longitude,
                        description: description.trim(),
                        meetAt: meetAt,
                      );
                }
                if (!mounted) return;
                ref.invalidate(meetupPointsProvider(eventId));
                if (_snapshotScope == scope) {
                  setState(() => _draftMeetupPosition = null);
                }
                if (!context.mounted ||
                    ModalRoute.of(context)?.isCurrent != true) {
                  return;
                }
                final messenger = ScaffoldMessenger.of(context);
                Navigator.of(context).pop();
                messenger.showSnackBar(
                  SnackBar(content: Text(meetup == null ? '已建立集合點' : '已更新集合點')),
                );
              } catch (error) {
                if (!context.mounted ||
                    ModalRoute.of(context)?.isCurrent != true) {
                  return;
                }
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('儲存集合失敗：${userFacingError(error)}')),
                );
              } finally {
                if (context.mounted &&
                    ModalRoute.of(context)?.isCurrent == true) {
                  setSheetState(() => isSaving = false);
                }
              }
            }

            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.88,
                ),
                child: ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.fromLTRB(
                    16,
                    16,
                    16,
                    16 + MediaQuery.of(context).viewInsets.bottom,
                  ),
                  children: [
                    CosReveal(
                      child: CosGradientPanel(
                        icon: Icons.flag_circle_outlined,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CosSectionHeader(
                              title: meetup == null ? '設定集合點' : '編輯集合點',
                              subtitle: '把小圈圈要集合的位置、時間和提示一次講清楚',
                              icon: Icons.flag_circle_outlined,
                              trailing: CosBadge(
                                label: DateFormat(
                                  'MM/dd HH:mm',
                                ).format(taipeiDateTime(meetAt)),
                                icon: Icons.schedule,
                                highlighted: true,
                                color: scheme.tertiary,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                Expanded(
                                  child: CosMetricTile(
                                    icon: Icons.groups_2_outlined,
                                    label: '呼叫小圈圈',
                                    value:
                                        circles
                                            .where(
                                              (circle) =>
                                                  circle.id == selectedCircleId,
                                            )
                                            .map((circle) => circle.name)
                                            .firstOrNull ??
                                        '未選擇',
                                    color: scheme.primary,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: CosMetricTile(
                                    icon: Icons.place_outlined,
                                    label: '集合座標',
                                    value:
                                        '${selectedPosition.latitude.toStringAsFixed(4)}, ${selectedPosition.longitude.toStringAsFixed(4)}',
                                    color: scheme.secondary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    CosReveal(
                      delay: const Duration(milliseconds: 60),
                      child: CosCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const CosSectionHeader(
                              title: '通知內容',
                              subtitle: '選擇要呼叫的小圈圈，補上一句現場提示',
                              icon: Icons.campaign_outlined,
                            ),
                            const SizedBox(height: 12),
                            _MeetupCircleSelector(
                              circles: circles,
                              selectedCircleId: selectedCircleId,
                              onChanged: (value) =>
                                  setSheetState(() => selectedCircleId = value),
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              initialValue: meetup?.description ?? '',
                              onChanged: (value) => description = value,
                              decoration: const InputDecoration(
                                labelText: '集合點描述',
                                hintText: '例如：大門口左邊樹下',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    CosReveal(
                      delay: const Duration(milliseconds: 110),
                      child: CosCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const CosSectionHeader(
                              title: '集合位置',
                              subtitle: '拖動圖釘或點地圖即可變更集合座標',
                              icon: Icons.map_outlined,
                            ),
                            const SizedBox(height: 12),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(
                                CosUi.radiusLg,
                              ),
                              child: SizedBox(
                                height: 220,
                                child: Consumer(
                                  builder: (context, mapRef, _) => GoogleMap(
                                    style: PixelMapPalette.forMode(
                                      mapRef.watch(appThemeModeProvider),
                                    ).style,
                                    initialCameraPosition: CameraPosition(
                                      target: selectedPosition,
                                      zoom: 17,
                                    ),
                                    onMapCreated: (controller) {
                                      pickerMapController = controller;
                                    },
                                    myLocationButtonEnabled: false,
                                    zoomControlsEnabled: false,
                                    mapToolbarEnabled: false,
                                    gestureRecognizers: {
                                      Factory<OneSequenceGestureRecognizer>(
                                        () => EagerGestureRecognizer(),
                                      ),
                                    },
                                    onTap: (position) {
                                      setSheetState(() {
                                        selectedPosition = position;
                                      });
                                    },
                                    markers: {
                                      Marker(
                                        markerId: const MarkerId(
                                          'meetup-picker',
                                        ),
                                        position: selectedPosition,
                                        draggable: true,
                                        icon:
                                            ref
                                                .watch(
                                                  pixelMapIconsProvider(
                                                    mapRef.watch(
                                                      appThemeModeProvider,
                                                    ),
                                                  ),
                                                )
                                                .value
                                                ?.draft ??
                                            BitmapDescriptor.defaultMarkerWithHue(
                                              BitmapDescriptor.hueYellow,
                                            ),
                                        onDragEnd: (position) {
                                          setSheetState(() {
                                            selectedPosition = position;
                                          });
                                        },
                                      ),
                                    },
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            InkWell(
                              borderRadius: BorderRadius.circular(
                                CosUi.radiusMd,
                              ),
                              onTap: () async {
                                final picked = await showTimePicker(
                                  context: context,
                                  initialTime: TimeOfDay.fromDateTime(
                                    taipeiDateTime(meetAt),
                                  ),
                                );
                                if (picked == null ||
                                    !context.mounted ||
                                    ModalRoute.of(context)?.isCurrent != true) {
                                  return;
                                }
                                final base = taipeiDateTime(meetAt);
                                final chosen = DateTime.utc(
                                  base.year,
                                  base.month,
                                  base.day,
                                  picked.hour - 8,
                                  picked.minute,
                                );
                                final timeError = meetupTimeValidationMessage(
                                  chosen,
                                  now: DateTime.now(),
                                  original: meetup?.meetAt,
                                );
                                if (timeError != null) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(timeError)),
                                  );
                                  return;
                                }
                                setSheetState(() => meetAt = chosen);
                              },
                              child: CosInfoTile(
                                icon: Icons.schedule,
                                label: '集合時間（今天）',
                                value: DateFormat(
                                  'MM/dd HH:mm',
                                ).format(taipeiDateTime(meetAt)),
                                color: scheme.tertiary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            CosInfoTile(
                              icon: Icons.place,
                              label: '集合座標',
                              value:
                                  '${selectedPosition.latitude.toStringAsFixed(5)}, ${selectedPosition.longitude.toStringAsFixed(5)}',
                              color: scheme.secondary,
                            ),
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: useCurrentLocation,
                                icon: const Icon(Icons.my_location),
                                label: const Text('改用目前位置'),
                              ),
                            ),
                            if (_draftMeetupPosition != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  '已使用地圖上長按放置的圖釘；可以拖動草稿旗標調整，也可以改用目前位置。',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    _MeetupSubmitBar(
                      isSaving: isSaving,
                      editing: meetup != null,
                      onSubmit: saveMeetup,
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _scheduleEventSharePrompt(
    CosEvent event,
    int dayIndex,
    List<SharedLocation> rows,
  ) {
    final now = DateTime.now();
    final own = rows.where((row) => row.isMe).firstOrNull;
    if (own != null) {
      final date = taipeiDateTime(now);
      unawaited(
        _sharePromptGate
            .rememberShared(
              userId: own.userId,
              eventId: event.id,
              dayIndex: dayIndex,
              date: '${date.year}-${date.month}-${date.day}',
            )
            .catchError((Object _) {}),
      );
      return;
    }
    if (!widget.isVisible ||
        _checkingSharePrompt ||
        _isSharing ||
        _preparingMeetup ||
        _liveSharing.active != null ||
        rows.any((r) => r.isMe) ||
        (!_localLocation.enabled && _localLocation.issue == null) ||
        ModalRoute.of(context)?.isCurrent != true ||
        (_sharePromptCheckedAt != null &&
            now.difference(_sharePromptCheckedAt!) <
                const Duration(seconds: 30)) ||
        resolveCurrentEventDay(
              [event],
              CurrentEventTarget(eventId: event.id, dayIndex: dayIndex),
              now,
            )?.dayIndex !=
            dayIndex) {
      return;
    }
    _checkingSharePrompt = true;
    _sharePromptCheckedAt = now;
    final sessionVersion = ref.read(apiClientProvider).sessionVersion;
    bool current() =>
        mounted &&
        widget.isVisible &&
        ref.read(apiClientProvider).sessionVersion == sessionVersion &&
        _snapshotScope == '${event.id}:$dayIndex' &&
        ModalRoute.of(context)?.isCurrent == true &&
        _liveSharing.active == null &&
        !_isSharing &&
        !_preparingMeetup;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (!current()) return;
        final profile = await ref
            .read(profileRepositoryProvider)
            .currentProfile();
        if (!current() || profile == null) return;
        final date = taipeiDateTime(DateTime.now());
        if (!await _sharePromptGate.claim(
              userId: profile.id,
              eventId: event.id,
              dayIndex: dayIndex,
              date: '${date.year}-${date.month}-${date.day}',
            ) ||
            !current()) {
          return;
        }
        if (!mounted) return;
        final dialog = DialogRoute<bool>(
          context: context,
          builder: (context) => AlertDialog(
            icon: const Icon(Icons.location_on_outlined),
            title: const Text('要開啟位置分享嗎？'),
            content: Text(
              '你今天參加的「${event.name}」正在進行。要分享位置，讓同好更容易找到你嗎？你可以選擇分享對象與時間，僅保留最新位置，也能隨時停止。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('暫時不要'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('設定分享'),
              ),
            ],
          ),
        );
        final agreed = await Navigator.of(context).push(dialog);
        await dialog.completed;
        if (agreed == true && current()) {
          _hasConfirmedLocationSharing = true;
          await _shareLocation(event.id, dayIndex);
        }
      } catch (_) {
        // Suggestions must never block the map or trigger a location upload.
      } finally {
        _checkingSharePrompt = false;
      }
    });
  }

  void _setSharingProgress(String message) {
    if (mounted) setState(() => _sharingProgress = message);
  }

  Future<void> _shareLocation(String eventId, int dayIndex) async {
    if (_isSharing) return;
    final sessionVersion = ref.read(apiClientProvider).sessionVersion;
    setState(() => _isSharing = true);
    try {
      final settings = await _showLocationSharingSheet();
      if (settings == null || !mounted) return;
      var background = settings.background && !kIsWeb;
      if (background) {
        final agreed = await confirmBackgroundLocationDisclosure(context);
        if (!mounted) return;
        background =
            agreed && await ref.read(requestBackgroundSharingProvider)();
        if (!mounted) return;
      }
      if (ref.read(apiClientProvider).sessionVersion != sessionVersion) return;
      _setSharingProgress(kIsWeb ? '取得定位中，最多 45 秒…' : '正在取得定位…');
      final venueLookup = ref
          .read(venueLocationRepositoryProvider)
          .fetchForSharing(eventId);
      final position = await _currentPosition(reuseRecent: true);
      _setSharingProgress('正在確認活動距離…');
      if (!await _confirmPositionForEvent(
        eventId,
        dayIndex,
        position,
        venueLookup: venueLookup,
      )) {
        return;
      }
      _setSharingProgress('正在送出位置…');
      await ensureLocationAccess(ref.read(localLocationSourceProvider));
      if (!mounted ||
          ref.read(apiClientProvider).sessionVersion != sessionVersion ||
          _snapshotScope != '$eventId:$dayIndex') {
        return;
      }
      _usingLiveLocation = true;
      await _localLocation.stopAndWait();
      if (!mounted ||
          ref.read(apiClientProvider).sessionVersion != sessionVersion) {
        return;
      }
      await _liveSharing.start(
        LiveShare(
          eventId: eventId,
          dayIndex: dayIndex,
          visibility: settings.visibility,
          background: background,
          duration: Duration(minutes: settings.expiresInMinutes),
          expiresAt: DateTime.now().add(
            Duration(minutes: settings.expiresInMinutes),
          ),
        ),
        position,
      );
      unawaited(_rememberSuccessfulShare(eventId, dayIndex));
      if (!mounted) return;
      ref.invalidate(sharedLocationsProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 140),
          content: Text(
            background
                ? '已開啟即時分享，${settings.expiresInMinutes} 分鐘後自動停止'
                : '已開啟前景分享；切換 App 時停止，最長 ${settings.expiresInMinutes} 分鐘',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      final message = userFacingError(error);
      final permanentlyDenied = '$error'.contains('永久拒絕');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('分享位置失敗：$message'),
          action: permanentlyDenied
              ? SnackBarAction(
                  label: '開啟設定',
                  onPressed: Geolocator.openAppSettings,
                )
              : null,
        ),
      );
    } finally {
      if (mounted) {
        if (_liveSharing.active == null) {
          _usingLiveLocation = false;
          unawaited(_resumeLocalAfterSharing());
        }
        setState(() {
          _isSharing = false;
          _sharingProgress = null;
        });
      }
    }
  }

  Future<void> _rememberSuccessfulShare(String eventId, int dayIndex) async {
    ProfileOperation? operation;
    final gate = _sharePromptGate;
    final date = taipeiDateTime(DateTime.now());
    try {
      operation = ref.read(profileRepositoryProvider).beginOperation();
      final profile = await operation.currentProfile();
      operation.checkActive();
      if (profile != null) {
        await gate.rememberShared(
          userId: profile.id,
          eventId: eventId,
          dayIndex: dayIndex,
          date: '${date.year}-${date.month}-${date.day}',
        );
      }
    } catch (_) {
      // A reminder preference failure must not turn a successful share into an error.
    } finally {
      operation?.cancel();
    }
  }

  Future<void> _stopSharingLocation(String eventId) async {
    try {
      if (_liveSharing.active?.eventId == eventId) {
        await _liveSharing.stop();
      } else {
        await ref.read(locationRepositoryProvider).stopSharingLocation(eventId);
      }
      ref.invalidate(sharedLocationsProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已停止分享位置')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('停止分享失敗：${userFacingError(error)}')),
      );
    }
  }

  Future<bool> _confirmPositionForEvent(
    String eventId,
    int dayIndex,
    Position position, {
    Future<VenueLocation?>? venueLookup,
  }) async {
    final scope = '$eventId:$dayIndex';
    VenueLocation? venue;
    try {
      venue =
          await (venueLookup ??
              ref
                  .read(venueLocationRepositoryProvider)
                  .fetchForSharing(eventId));
    } catch (_) {
      // An unavailable venue lookup still requires explicit consent to share.
    }
    if (!mounted || _snapshotScope != scope) return false;
    final confirmed = await confirmLocationDistance(
      context,
      latitude: position.latitude,
      longitude: position.longitude,
      venue: venue,
    );
    return mounted && _snapshotScope == scope && confirmed;
  }

  Future<void> _updateSharedLocation(String eventId, int dayIndex) async {
    if (_isSharing) return;
    setState(() => _isSharing = true);
    try {
      final position = await _currentPosition();
      if (!await _confirmPositionForEvent(eventId, dayIndex, position)) return;
      await ensureLocationAccess(ref.read(localLocationSourceProvider));
      if (!mounted) return;
      await ref
          .read(locationRepositoryProvider)
          .updateSharedLocation(
            eventId: eventId,
            dayIndex: dayIndex,
            latitude: position.latitude,
            longitude: position.longitude,
          );
      if (!mounted) return;
      ref.invalidate(sharedLocationsProvider);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('位置已更新，原分享範圍與到期時間不變')));
    } catch (error) {
      if (!mounted) return;
      ref.invalidate(sharedLocationsProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('更新位置失敗：${userFacingError(error)}'),
          action: '$error'.contains('永久拒絕')
              ? SnackBarAction(
                  label: '開啟設定',
                  onPressed: Geolocator.openAppSettings,
                )
              : null,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  Future<void> _enableStealthMode(String eventId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => _RadarConfirmDialog(
        icon: Icons.visibility_off_outlined,
        title: '啟動緊急隱身',
        message: '會立即停止分享目前活動的位置，並把你的活動預訂可見範圍改成小圈圈。你之後可以在個人頁改回公開。',
        cancelLabel: '取消',
        confirmLabel: '啟動',
        confirmIcon: Icons.visibility_off_outlined,
      ),
    );
    if (confirmed != true) return;
    setState(() => _isSharing = true);
    try {
      if (_liveSharing.active?.eventId == eventId) {
        await _liveSharing.stop();
      } else {
        await ref.read(locationRepositoryProvider).stopSharingLocation(eventId);
      }
      final profile = await ref
          .read(profileRepositoryProvider)
          .currentProfile();
      if (profile != null && profile.bookingVisibility != 'circle') {
        await ref
            .read(profileRepositoryProvider)
            .saveProfile(profile.copyWith(bookingVisibility: 'circle'));
      }
      ref.invalidate(sharedLocationsProvider);
      ref.invalidate(eventsProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已啟動緊急隱身')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('啟動隱身失敗：${userFacingError(error)}')),
      );
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  Future<_LocationShareSettings?> _showLocationSharingSheet() async {
    if (!_hasConfirmedLocationSharing) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => _RadarConfirmDialog(
          icon: Icons.verified_user_outlined,
          title: '先確認隱私設定',
          message: '你可以選擇誰看得到位置，也可以設定自動停止時間。位置只保留最新一筆，不會顯示移動路線。',
          cancelLabel: '先不要',
          confirmLabel: '設定分享',
          confirmIcon: Icons.tune,
          onConfirm: () {
            _hasConfirmedLocationSharing = true;
            Navigator.pop(context, true);
          },
        ),
      );
      if (confirmed != true) return null;
      if (!mounted) return null;
    }

    var visibility = 'circle';
    var expiresInMinutes = 30;
    var background = false;
    return showModalBottomSheet<_LocationShareSettings>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final scheme = Theme.of(context).colorScheme;
            return SafeArea(
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: CosGradientPanel(
                    icon: Icons.share_location,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const CosSectionHeader(
                          title: '即時分享位置',
                          subtitle: '移動時自動更新；選擇分享對象與停止時間',
                          icon: Icons.share_location,
                        ),
                        const SizedBox(height: 14),
                        Text(
                          '可見範圍',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 8),
                        SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(
                              value: 'circle',
                              label: Text('小圈圈'),
                              icon: Icon(Icons.groups_2_outlined),
                            ),
                            ButtonSegment(
                              value: 'followed',
                              label: Text('關注者'),
                              icon: Icon(Icons.favorite_border),
                            ),
                            ButtonSegment(
                              value: 'public',
                              label: Text('活動參加者'),
                              icon: Icon(Icons.event_available_outlined),
                            ),
                          ],
                          selected: {visibility},
                          onSelectionChanged: (value) =>
                              setSheetState(() => visibility = value.first),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          '自動停止',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final minutes in const [15, 30, 60])
                              ChoiceChip(
                                label: Text('$minutes 分鐘'),
                                selected: expiresInMinutes == minutes,
                                onSelected: (_) => setSheetState(
                                  () => expiresInMinutes = minutes,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        if (!kIsWeb)
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('離開 App 後繼續更新'),
                            subtitle: const Text('需另行允許背景定位；拒絕時改為前景分享'),
                            value: background,
                            onChanged: (value) =>
                                setSheetState(() => background = value),
                          ),
                        if (!kIsWeb && background)
                          TextButton.icon(
                            onPressed: Geolocator.openAppSettings,
                            icon: const Icon(Icons.settings_outlined),
                            label: const Text('背景定位設定'),
                          ),
                        CosInfoTile(
                          icon: Icons.privacy_tip_outlined,
                          label: '安全提醒',
                          value: kIsWeb
                              ? '只在瀏覽器允許定位時更新；背景分頁可能暫停。可隨時關閉。'
                              : '允許背景更新後，切換 App 或鎖定螢幕仍會更新給選定的對象。只保留最新位置，不記錄路線，可隨時關閉。',
                          color: scheme.tertiary,
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => Navigator.pop(context),
                                child: const Text('取消'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: () => Navigator.pop(
                                  context,
                                  _LocationShareSettings(
                                    visibility: visibility,
                                    expiresInMinutes: expiresInMinutes,
                                    background: background,
                                  ),
                                ),
                                icon: const Icon(Icons.share_location),
                                label: const Text('分享'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<Position> _currentPosition({bool reuseRecent = false}) async {
    final position = await currentSharingPosition(
      ref.read(localLocationSourceProvider),
      recentPosition: reuseRecent && _localLocation.enabled
          ? _localLocation.position
          : null,
    );
    if (mounted) _syncLocalLocation();
    return position;
  }

  void _showLocationSheet(SharedLocation location, String eventId) {
    final now = DateTime.now();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        final roleColor = participantRoleColorForScheme(location.role, scheme);
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.86,
            ),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(16),
              children: [
                CosReveal(
                  child: CosGradientPanel(
                    icon: Icons.person_pin_circle_outlined,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: roleColor,
                                borderRadius: BorderRadius.circular(
                                  CosUi.radiusLg,
                                ),
                                boxShadow: [CosUi.softShadow(roleColor)],
                              ),
                              child: MimiAvatar(
                                radius: 34,
                                image: pickedImageProvider(location.avatarUrl),
                                label: location.nickname,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      CosBadge(
                                        label: _roleText(location),
                                        icon: Icons.badge_outlined,
                                        highlighted: true,
                                        color: roleColor,
                                      ),
                                      if (location.isCircleMember)
                                        CosBadge(
                                          label: '小圈圈成員',
                                          icon: Icons.groups_2_outlined,
                                          color: scheme.tertiary,
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    location.nickname,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall
                                        ?.copyWith(
                                          fontWeight: FontWeight.w900,
                                          height: 1.02,
                                        ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${_statusText(location.presenceStatus)} · ${_elapsedText(location, now: now)}',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: CosMetricTile(
                                icon: Icons.schedule,
                                label: '出沒時間',
                                value: location.availableTime.isEmpty
                                    ? '未填寫'
                                    : location.availableTime,
                                color: scheme.primary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: CosMetricTile(
                                icon: Icons.waving_hand_outlined,
                                label: '互動方式',
                                value: location.interactionTags.isEmpty
                                    ? '未設定'
                                    : '${location.interactionTags.length} 種',
                                color: scheme.secondary,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                if (location.interactionTags.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  CosReveal(
                    delay: const Duration(milliseconds: 70),
                    child: CosCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const CosSectionHeader(
                            title: '歡迎互動方式',
                            subtitle: '先看對方開放的互動，再決定怎麼打招呼',
                            icon: Icons.forum_outlined,
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final tag in location.interactionTags)
                                CosBadge(
                                  label: tag,
                                  icon: Icons.auto_awesome,
                                  color: scheme.secondary,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (location.characterName.isNotEmpty ||
                    location.outfitImageUrl.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  CosReveal(
                    delay: const Duration(milliseconds: 110),
                    child: CosCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const CosSectionHeader(
                            title: '今日角色',
                            subtitle: '現場辨識用的小提示',
                            icon: Icons.theater_comedy_outlined,
                          ),
                          if (location.characterName.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            CosInfoTile(
                              icon: Icons.auto_awesome,
                              label: '角色',
                              value: location.characterName,
                              color: roleColor,
                            ),
                          ],
                          if (location.outfitImageUrl.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(
                                CosUi.radiusLg,
                              ),
                              child: PhotoPreview(
                                image: pickedImageProvider(
                                  location.outfitImageUrl,
                                )!,
                                height: 220,
                                width: double.infinity,
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) =>
                                    Text('當天出的角：${location.outfitImageUrl}'),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
                if (!location.isMe) ...[
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(context).pop();
                            _navigateTo(_personTarget(eventId, location));
                          },
                          icon: const Icon(Icons.navigation),
                          label: const Text('導航'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () =>
                              _requestRecognition(eventId, location),
                          icon: const Icon(Icons.waving_hand),
                          label: const Text('我要認親'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: TextButton.icon(
                      onPressed: () => _confirmBlockUser(location, eventId),
                      icon: const Icon(Icons.block_outlined),
                      label: const Text('封鎖這位使用者'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmBlockUser(
    SharedLocation location,
    String eventId,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => _RadarConfirmDialog(
        icon: Icons.block_outlined,
        title: '封鎖 ${location.nickname}',
        message: '封鎖後，對方將看不到你的個人資料、活動預訂與位置；你也不會再看到對方的現場位置。',
        cancelLabel: '取消',
        confirmLabel: '封鎖',
        confirmIcon: Icons.block_outlined,
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(profileRepositoryProvider).blockUser(location.userId);
      if (!mounted) return;
      refreshFriendships(ref);
      Navigator.of(context).pop();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已封鎖 ${location.nickname}')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('封鎖失敗：${userFacingError(error)}')));
    }
  }

  String _elapsedText(SharedLocation location, {DateTime? now}) {
    final seconds = (now ?? DateTime.now())
        .difference(location.sharedAt)
        .inSeconds
        .clamp(0, 999999)
        .toInt();
    if (seconds < 60) return '$seconds 秒前';
    final minutes = seconds ~/ 60;
    if (minutes < 60) return '$minutes 分鐘前';
    final hours = minutes ~/ 60;
    return '$hours 小時前';
  }

  String _roleText(SharedLocation location) {
    final label = participantRoleLabel(location.role);
    if (location.role != 'coser') {
      return label;
    }
    final details = [
      if (location.workName.isNotEmpty) location.workName,
      if (location.characterName.isNotEmpty) location.characterName,
    ];
    if (details.isEmpty) return label;
    return '$label / ${details.join(' / ')}';
  }

  String _statusText(String status) {
    return switch (status) {
      'moving' => '移動中',
      'resting' => '休息中',
      'quiet' => '暫不互動',
      'left' => '已離場',
      _ => '可來找我',
    };
  }
}

class _RadarConfirmDialog extends StatelessWidget {
  const _RadarConfirmDialog({
    required this.icon,
    required this.title,
    required this.message,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.confirmIcon,
    this.onConfirm,
  });

  final IconData icon;
  final String title;
  final String message;
  final String cancelLabel;
  final String confirmLabel;
  final IconData confirmIcon;
  final VoidCallback? onConfirm;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      clipBehavior: Clip.antiAlias,
      child: CosGradientPanel(
        icon: icon,
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CosSectionHeader(title: title, subtitle: message, icon: icon),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(cancelLabel),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onConfirm ?? () => Navigator.pop(context, true),
                    icon: Icon(confirmIcon),
                    label: Text(confirmLabel),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MeetupCircleSelector extends StatelessWidget {
  const _MeetupCircleSelector({
    required this.circles,
    required this.selectedCircleId,
    required this.onChanged,
  });

  final List<CircleGroup> circles;
  final String selectedCircleId;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 380;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final circle in circles)
              SizedBox(
                width: narrow
                    ? constraints.maxWidth
                    : (constraints.maxWidth - 8) / 2,
                child: _MeetupCircleOption(
                  circle: circle,
                  selected: circle.id == selectedCircleId,
                  onTap: () => onChanged(circle.id),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _MeetupCircleOption extends StatelessWidget {
  const _MeetupCircleOption({
    required this.circle,
    required this.selected,
    required this.onTap,
  });

  final CircleGroup circle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final accent = circle.isOwner ? scheme.primary : scheme.secondary;
    return InkWell(
      borderRadius: BorderRadius.circular(CosUi.radiusMd),
      onTap: onTap,
      child: AnimatedContainer(
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: 0.14)
              : scheme.surfaceContainerHighest.withValues(alpha: 0.36),
          borderRadius: BorderRadius.circular(CosUi.radiusMd),
          border: Border.all(
            color: selected
                ? accent.withValues(alpha: 0.48)
                : scheme.outlineVariant.withValues(alpha: 0.55),
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Row(
          children: [
            CosIconBubble(
              icon: Icons.groups_2_outlined,
              color: accent,
              size: 36,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    circle.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    '${circle.memberCount} 位成員',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              selected ? Icons.check_circle : Icons.circle_outlined,
              color: selected ? accent : scheme.outline,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }
}

class _MeetupSubmitBar extends StatelessWidget {
  const _MeetupSubmitBar({
    required this.isSaving,
    required this.editing,
    required this.onSubmit,
  });

  final bool isSaving;
  final bool editing;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(CosUi.radiusLg),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.7)),
        boxShadow: [CosUi.softShadow(scheme.shadow)],
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: FilledButton.icon(
          onPressed: isSaving ? null : onSubmit,
          icon: isSaving
              ? CosLoadingPulse(color: scheme.onPrimary, size: 20)
              : const Icon(Icons.notifications_active_outlined),
          label: Text(
            isSaving
                ? '同步集合訊號'
                : editing
                ? '更新集合通知'
                : '通知小圈圈集合',
          ),
        ),
      ),
    );
  }
}

class _CurrentEventLoadingCard extends StatelessWidget {
  const _CurrentEventLoadingCard();

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: CosCard(
        child: MimiLoading(
          scene: MimiScene.map,
          label: '希希正在查看場次地圖…',
          compact: MediaQuery.sizeOf(context).height < 600,
        ),
      ),
    );
  }
}

class _CurrentEventEmptyCard extends StatelessWidget {
  const _CurrentEventEmptyCard({required this.onOpenEvents});

  final VoidCallback? onOpenEvents;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return CosReveal(
      child: _CurrentEventStateCard(
        icon: Icons.event_available_outlined,
        title: '目前無當前活動',
        subtitle: '先加入今天或即將參加的場次，再回來分享位置、集合與認親',
        accentColor: scheme.secondary,
        child: Row(
          children: [
            const MimiMascot(scene: MimiScene.map, size: 48, animate: false),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                onPressed: onOpenEvents,
                icon: const Icon(Icons.event_available),
                label: const Text('去活動清單'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CurrentEventErrorCard extends StatelessWidget {
  const _CurrentEventErrorCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return CosReveal(
      child: _CurrentEventStateCard(
        icon: Icons.wifi_off_outlined,
        title: '現場訊號沒有接上',
        subtitle: message,
        accentColor: scheme.error,
      ),
    );
  }
}

class _CurrentEventStateCard extends StatelessWidget {
  const _CurrentEventStateCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accentColor,
    this.child,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color accentColor;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(CosUi.radiusXl),
        color: scheme.surfaceContainerLowest,
        border: Border.all(color: accentColor.withValues(alpha: 0.28)),
        boxShadow: [CosUi.softShadow(scheme.shadow)],
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                CosIconBubble(icon: icon, color: accentColor, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (child != null) ...[const SizedBox(height: 16), child!],
          ],
        ),
      ),
    );
  }
}

class _EventMapHeader extends StatelessWidget {
  const _EventMapHeader({
    required this.event,
    required this.dayIndex,
    required this.filter,
    required this.personDisplayMode,
    required this.onPersonDisplayChanged,
    required this.visibleCount,
    required this.totalCount,
    required this.switchTargets,
    required this.selectedTarget,
    required this.onTargetChanged,
    required this.onFilterChanged,
    required this.onRefresh,
    required this.localLocationEnabled,
    required this.heading,
    required this.mapBearing,
    required this.headingLabel,
    required this.onMyLocation,
  });

  final CosEvent? event;
  final int dayIndex;
  final LocationFilter filter;
  final MapPersonDisplayMode personDisplayMode;
  final ValueChanged<MapPersonDisplayMode> onPersonDisplayChanged;
  final int visibleCount;
  final int totalCount;
  final List<EventDayItem> switchTargets;
  final CurrentEventTarget selectedTarget;
  final ValueChanged<CurrentEventTarget> onTargetChanged;
  final ValueChanged<LocationFilter> onFilterChanged;
  final VoidCallback? onRefresh;
  final bool localLocationEnabled;
  final double? heading;
  final double mapBearing;
  final String headingLabel;
  final VoidCallback onMyLocation;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final filterLabel = switch (filter) {
      LocationFilter.all => '全部',
      LocationFilter.followed => '關注',
      LocationFilter.circle => '小圈圈',
      LocationFilter.friends => '戳友',
    };
    final eventTitle = event == null
        ? '目前無當前活動'
        : currentEventTitle(event!, dayIndex);
    final countText = event == null
        ? '加入場次後顯示現場'
        : '$visibleCount / $totalCount 位可見';

    return CosReveal(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(CosUi.radiusLg),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(CosUi.radiusLg),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.7),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: localLocationEnabled
                        ? '我的即時位置（僅自己可見）'
                        : '開啟我的定位（僅自己可見）',
                    onPressed: onMyLocation,
                    icon: Semantics(
                      label: headingLabel,
                      child: heading == null
                          ? Icon(
                              localLocationEnabled
                                  ? Icons.explore_off_outlined
                                  : Icons.location_disabled,
                            )
                          : Transform.rotate(
                              angle:
                                  (heading! - mapBearing - 45) * math.pi / 180,
                              child: const Icon(Icons.explore_outlined),
                            ),
                    ),
                    color: scheme.secondary,
                    visualDensity: VisualDensity.compact,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          eventTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          '$countText · $filterLabel · D$dayIndex',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ],
                    ),
                  ),
                  if (switchTargets.length > 1)
                    _HeaderIconMenu<CurrentEventTarget>(
                      tooltip: '切換當前活動',
                      icon: Icons.swap_horiz,
                      onSelected: onTargetChanged,
                      itemBuilder: (context) => [
                        for (final item in switchTargets)
                          PopupMenuItem(
                            value: CurrentEventTarget(
                              eventId: item.event.id,
                              dayIndex: item.dayIndex,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  _sameTarget(item, selectedTarget)
                                      ? Icons.radio_button_checked
                                      : Icons.radio_button_unchecked,
                                  size: 18,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    '${item.title} · ${DateFormat('MM/dd E', 'zh_TW').format(item.date)}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  if (onRefresh != null)
                    IconButton(
                      tooltip: '重新整理',
                      visualDensity: VisualDensity.compact,
                      onPressed: onRefresh,
                      icon: const Icon(Icons.refresh),
                    ),
                  _HeaderIconMenu<MapPersonDisplayMode>(
                    tooltip: '地圖人物顯示',
                    icon: personDisplayMode == MapPersonDisplayMode.avatar
                        ? Icons.account_circle_outlined
                        : Icons.theater_comedy_outlined,
                    initialValue: personDisplayMode,
                    onSelected: onPersonDisplayChanged,
                    itemBuilder: (context) => [
                      for (final mode in MapPersonDisplayMode.values)
                        CheckedPopupMenuItem(
                          value: mode,
                          checked: personDisplayMode == mode,
                          child: Text(mode.label),
                        ),
                    ],
                  ),
                  _HeaderIconMenu<LocationFilter>(
                    tooltip: '篩選',
                    icon: Icons.tune_outlined,
                    initialValue: filter,
                    onSelected: onFilterChanged,
                    itemBuilder: (context) => const [
                      PopupMenuItem(
                        value: LocationFilter.all,
                        child: Text('全部'),
                      ),
                      PopupMenuItem(
                        value: LocationFilter.followed,
                        child: Text('僅顯示關注'),
                      ),
                      PopupMenuItem(
                        value: LocationFilter.circle,
                        child: Text('僅顯示小圈圈'),
                      ),
                      PopupMenuItem(
                        value: LocationFilter.friends,
                        child: Text('僅顯示戳友'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  bool _sameTarget(EventDayItem item, CurrentEventTarget target) {
    return item.event.id == target.eventId && item.dayIndex == target.dayIndex;
  }
}

class _HeaderIconMenu<T> extends StatelessWidget {
  const _HeaderIconMenu({
    required this.tooltip,
    required this.icon,
    required this.itemBuilder,
    required this.onSelected,
    this.initialValue,
  });

  final String tooltip;
  final IconData icon;
  final T? initialValue;
  final PopupMenuItemBuilder<T> itemBuilder;
  final PopupMenuItemSelected<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<T>(
      tooltip: tooltip,
      initialValue: initialValue,
      icon: Icon(icon),
      onSelected: onSelected,
      itemBuilder: itemBuilder,
    );
  }
}

class _MapActionDock extends StatefulWidget {
  const _MapActionDock({
    required this.circleItems,
    required this.visibleCount,
    required this.totalCount,
    required this.activeMeetup,
    required this.isSharing,
    required this.mySharedLocation,
    this.liveSharing = false,
    this.liveBackground = false,
    this.liveMessage,
    this.pendingMessage,
    required this.onMeetup,
    required this.onShareLocation,
    required this.onUpdateLocation,
    required this.onStopSharing,
    required this.onStealthMode,
  });

  final List<CircleGroup> circleItems;
  final int visibleCount;
  final int totalCount;
  final MeetupPoint? activeMeetup;
  final bool isSharing;
  final SharedLocation? mySharedLocation;
  final bool liveSharing;
  final bool liveBackground;
  final String? liveMessage;
  final String? pendingMessage;
  final VoidCallback? onMeetup;
  final VoidCallback? onShareLocation;
  final VoidCallback? onUpdateLocation;
  final VoidCallback? onStopSharing;
  final VoidCallback? onStealthMode;

  @override
  State<_MapActionDock> createState() => _MapActionDockState();
}

class _MapActionDockState extends State<_MapActionDock> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final meetupLabel = widget.activeMeetup == null
        ? '尚未設定'
        : widget.activeMeetup!.circleName;
    final sharingLocation = widget.mySharedLocation;
    final sharingLabel = sharingLocation == null
        ? '未分享'
        : _shareVisibilityLabel(sharingLocation.visibility);
    final expiryMinutes = sharingLocation?.minutesUntilExpiry(DateTime.now());
    final sharingSubtitle =
        widget.pendingMessage ??
        widget.liveMessage ??
        (widget.liveSharing
            ? '即時更新中，約 ${expiryMinutes ?? 0} 分鐘後停止。'
            : sharingLocation == null
            ? '目前沒有公開你的現場位置。'
            : expiryMinutes == null
            ? '位置目前分享中，可隨時停止。'
            : '位置分享中，約 $expiryMinutes 分鐘後自動停止。');
    return CosReveal(
      delay: const Duration(milliseconds: 110),
      offset: const Offset(0, 18),
      child: SafeArea(
        top: false,
        child: CosCard(
          padding: const EdgeInsets.all(8),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: _expanded
                    ? (MediaQuery.sizeOf(context).height * 0.42).clamp(
                        220.0,
                        360.0,
                      )
                    : ((MediaQuery.textScalerOf(context).scale(14) +
                                      MediaQuery.textScalerOf(
                                        context,
                                      ).scale(12)) *
                                  1.5 +
                              16)
                          .clamp(64.0, 140.0),
              ),
              child: SingleChildScrollView(
                physics: _expanded
                    ? const BouncingScrollPhysics()
                    : const NeverScrollableScrollPhysics(),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _MapActionDockHeader(
                      sharingLocation: sharingLocation,
                      sharingLabel: sharingLabel,
                      sharingSubtitle: sharingSubtitle,
                      visibleCount: widget.visibleCount,
                      totalCount: widget.totalCount,
                      expanded: _expanded,
                      isSharing: widget.isSharing,
                      onPrimaryAction: sharingLocation == null
                          ? widget.onShareLocation
                          : widget.onStopSharing,
                      onUpdateLocation: widget.onUpdateLocation,
                      onExpandedChanged: (value) =>
                          setState(() => _expanded = value),
                    ),
                    if (_expanded) ...[
                      SwitchListTile.adaptive(
                        title: const Text('即時分享位置'),
                        subtitle: Text(
                          widget.liveSharing
                              ? (widget.liveBackground
                                    ? '移動時自動更新，背景仍持續'
                                    : '僅在 App 開啟時更新，離開即停止')
                              : '關閉時不會自動更新位置',
                        ),
                        value: widget.liveSharing,
                        onChanged: widget.isSharing
                            ? null
                            : (enabled) {
                                if (enabled) {
                                  widget.onShareLocation?.call();
                                } else {
                                  widget.onStopSharing?.call();
                                }
                              },
                      ),
                      const SizedBox(height: 12),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final compact = constraints.maxWidth < 380;
                          final metricTiles = [
                            CosMetricTile(
                              icon: Icons.location_on_outlined,
                              label: '現場同好',
                              value:
                                  '${widget.visibleCount} / ${widget.totalCount}',
                              color: scheme.primary,
                            ),
                            CosMetricTile(
                              icon: Icons.flag_outlined,
                              label: '集合點',
                              value: meetupLabel,
                              color: scheme.secondary,
                            ),
                            CosMetricTile(
                              icon: Icons.privacy_tip_outlined,
                              label: '位置可見',
                              value: sharingLabel,
                              color: scheme.tertiary,
                            ),
                          ];
                          final actionButtons = [
                            FilledButton.icon(
                              onPressed: widget.onMeetup,
                              icon: const Icon(Icons.flag_outlined),
                              label: const Text('集合點'),
                            ),
                            OutlinedButton.icon(
                              onPressed: sharingLocation == null
                                  ? widget.onShareLocation
                                  : widget.onUpdateLocation,
                              icon: widget.isSharing
                                  ? CosLoadingPulse(
                                      color: scheme.primary,
                                      size: 20,
                                    )
                                  : const Icon(Icons.share_location),
                              label: Text(
                                widget.isSharing
                                    ? '定位中'
                                    : sharingLocation == null
                                    ? '分享位置'
                                    : '更新位置',
                              ),
                            ),
                            if (sharingLocation != null)
                              TextButton.icon(
                                onPressed: widget.onStopSharing,
                                icon: const Icon(Icons.visibility_off_outlined),
                                label: const Text('停止分享'),
                              ),
                            TextButton.icon(
                              onPressed: widget.onStealthMode,
                              icon: const Icon(Icons.shield_outlined),
                              label: const Text('緊急隱身'),
                            ),
                          ];

                          if (compact) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(
                                  height: 72,
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: metricTiles.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(width: 8),
                                    itemBuilder: (context, index) => SizedBox(
                                      width: 132,
                                      child: metricTiles[index],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: actionButtons,
                                ),
                              ],
                            );
                          }

                          return Column(
                            children: [
                              Row(
                                children: [
                                  for (
                                    var index = 0;
                                    index < metricTiles.length;
                                    index++
                                  ) ...[
                                    if (index > 0) const SizedBox(width: 8),
                                    Expanded(child: metricTiles[index]),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  for (
                                    var index = 0;
                                    index < actionButtons.length;
                                    index++
                                  ) ...[
                                    if (index > 0) const SizedBox(width: 10),
                                    Expanded(child: actionButtons[index]),
                                  ],
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '長按地圖可先放置集合點草稿，再通知小圈圈。',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MapActionDockHeader extends StatelessWidget {
  const _MapActionDockHeader({
    required this.sharingLocation,
    required this.sharingLabel,
    required this.sharingSubtitle,
    required this.visibleCount,
    required this.totalCount,
    required this.expanded,
    required this.isSharing,
    required this.onPrimaryAction,
    required this.onUpdateLocation,
    required this.onExpandedChanged,
  });

  final SharedLocation? sharingLocation;
  final String sharingLabel;
  final String sharingSubtitle;
  final int visibleCount;
  final int totalCount;
  final bool expanded;
  final bool isSharing;
  final VoidCallback? onPrimaryAction;
  final VoidCallback? onUpdateLocation;
  final ValueChanged<bool> onExpandedChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        CosIconBubble(
          icon: Icons.radar_outlined,
          color: scheme.secondary,
          size: 30,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(CosUi.radiusSm),
            onTap: () => onExpandedChanged(!expanded),
            child: Padding(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '現場雷達',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    (expanded || isSharing)
                        ? sharingSubtitle
                        : '$visibleCount / $totalCount 位同好 · $sharingLabel',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filledTonal(
          tooltip: sharingLocation == null ? '分享位置' : '停止分享',
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(width: 40, height: 40),
          onPressed: onPrimaryAction,
          icon: isSharing
              ? CosLoadingPulse(color: scheme.primary, size: 20)
              : Icon(
                  sharingLocation == null
                      ? Icons.share_location
                      : Icons.visibility_off_outlined,
                ),
        ),
        if (sharingLocation != null)
          IconButton(
            tooltip: '更新位置',
            onPressed: onUpdateLocation,
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 40, height: 40),
            icon: const Icon(Icons.my_location),
          ),
        IconButton(
          tooltip: expanded ? '收合現場雷達' : '展開現場雷達',
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(width: 40, height: 40),
          onPressed: () => onExpandedChanged(!expanded),
          icon: AnimatedRotation(
            turns: expanded ? 0.5 : 0,
            duration: const Duration(milliseconds: 180),
            child: const Icon(Icons.keyboard_arrow_up),
          ),
        ),
      ],
    );
  }
}

String _shareVisibilityLabel(String visibility) {
  return switch (visibility) {
    'public' => '活動參加者',
    'followed' => '關注者',
    'circle' => '小圈圈',
    _ => '小圈圈',
  };
}
