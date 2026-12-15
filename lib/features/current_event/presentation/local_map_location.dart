import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

const webLocationTimeLimit = Duration(seconds: 45);
const nativeLocationTimeLimit = Duration(seconds: 12);
const sharingLocationTimeLimit = kIsWeb
    ? webLocationTimeLimit
    : nativeLocationTimeLimit;

final localLocationSourceProvider = Provider<LocalLocationSource>(
  (ref) => DeviceLocationSource(),
);

abstract class LocalLocationSource {
  Future<bool> serviceEnabled();
  Future<LocationPermission> permission();
  Future<LocationPermission> requestPermission();
  Future<Position> current();
  Stream<Position> watch();
}

class DeviceLocationSource implements LocalLocationSource {
  DeviceLocationSource({this.background = false, this.isBrowser = kIsWeb});
  final bool background;
  final bool isBrowser;
  static const _settings = LocationSettings(
    accuracy: LocationAccuracy.high,
    distanceFilter: 5,
  );

  @override
  Future<bool> serviceEnabled() => Geolocator.isLocationServiceEnabled();
  @override
  Future<LocationPermission> permission() => Geolocator.checkPermission();
  @override
  Future<LocationPermission> requestPermission() =>
      Geolocator.requestPermission();
  @override
  Future<Position> current() {
    if (isBrowser) {
      // A temporary watch can be cancelled after a result or timeout. A browser
      // getCurrentPosition request cannot be cancelled by a Dart Future timeout.
      return Geolocator.getPositionStream(
        locationSettings: currentSettings,
      ).timeout(webLocationTimeLimit).first;
    }
    return Geolocator.getCurrentPosition(locationSettings: currentSettings);
  }

  LocationSettings get currentSettings => isBrowser
      ? WebSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: webLocationTimeLimit,
          maximumAge: const Duration(seconds: 10),
        )
      : const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: nativeLocationTimeLimit,
        );

  @override
  Stream<Position> watch() =>
      Geolocator.getPositionStream(locationSettings: locationSettings);

  LocationSettings get locationSettings {
    if (isBrowser) {
      return WebSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 5,
        maximumAge: const Duration(seconds: 10),
      );
    }
    if (defaultTargetPlatform == TargetPlatform.android && background) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 5,
        intervalDuration: const Duration(seconds: 10),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'CosCircle 即時位置分享中',
          notificationText: '移動時會更新給你選定的對象；可在現場頁關閉',
          notificationChannelName: '即時位置分享',
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 5,
        allowBackgroundLocationUpdates: background,
        showBackgroundLocationIndicator: background,
      );
    }
    return _settings;
  }
}

enum LocalLocationIssue { serviceDisabled, denied, deniedForever, unavailable }

Future<void> ensureLocationAccess(
  LocalLocationSource source, {
  bool requestPermission = false,
}) async {
  if (!await source.serviceEnabled()) {
    throw Exception('請先開啟手機定位服務');
  }
  var permission = await source.permission();
  if (permission == LocationPermission.denied && requestPermission) {
    permission = await source.requestPermission();
  }
  if (permission == LocationPermission.deniedForever) {
    throw Exception('定位權限已被永久拒絕，請到系統設定開啟 CosCircle 的定位權限');
  }
  if (permission != LocationPermission.whileInUse &&
      permission != LocationPermission.always) {
    throw Exception('需要允許定位權限才能分享位置');
  }
}

Future<Position> currentSharingPosition(
  LocalLocationSource source, {
  Position? recentPosition,
  Duration timeLimit = sharingLocationTimeLimit,
}) async {
  await ensureLocationAccess(source, requestPermission: true);
  final now = DateTime.now();
  final fresh =
      recentPosition != null &&
      recentPosition.timestamp.isAfter(
        now.subtract(const Duration(seconds: 10)),
      ) &&
      !recentPosition.timestamp.isAfter(now.add(const Duration(seconds: 5))) &&
      recentPosition.latitude.isFinite &&
      recentPosition.longitude.isFinite &&
      recentPosition.latitude.abs() <= 90 &&
      recentPosition.longitude.abs() <= 180;
  Position position;
  try {
    position = fresh
        ? recentPosition
        : await source.current().timeout(timeLimit);
  } on TimeoutException {
    throw Exception('定位服務未及時回傳位置。若已允許網站定位，請確認系統定位服務可用，或稍後重試');
  }
  await ensureLocationAccess(source);
  if (!position.latitude.isFinite ||
      !position.longitude.isFinite ||
      position.latitude.abs() > 90 ||
      position.longitude.abs() > 180) {
    throw Exception('目前無法取得有效定位，請稍後再試');
  }
  return position;
}

/// Owns only in-memory device fixes. Sharing is a separate, explicit operation.
class LocalMapLocation extends ChangeNotifier {
  LocalMapLocation(this.source);
  final LocalLocationSource source;
  StreamSubscription<Position>? _subscription;
  int _generation = 0;
  bool _active = false;
  bool enabled = false;
  Position? position;
  LocalLocationIssue? issue;

  Future<void> start({bool requestPermission = true}) async {
    if (_active) return;
    if (!_hasRecentPosition) position = null;
    _active = true;
    final generation = ++_generation;
    bool current() => _active && generation == _generation;
    try {
      if (!await source.serviceEnabled()) {
        if (current()) _fail(LocalLocationIssue.serviceDisabled);
        return;
      }
      if (!current()) return;
      var permission = await source.permission();
      if (!current()) return;
      if (permission == LocationPermission.denied && requestPermission) {
        permission = await source.requestPermission();
      }
      if (!current()) return;
      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        _fail(
          permission == LocationPermission.deniedForever
              ? LocalLocationIssue.deniedForever
              : LocalLocationIssue.denied,
        );
        return;
      }
      enabled = true;
      issue = null;
      notifyListeners();
      var receivedStreamFix = false;
      _subscription = source.watch().listen(
        (fix) {
          if (!current()) return;
          receivedStreamFix = true;
          _accept(fix);
        },
        onError: (Object error) {
          if (current()) _fail(LocalLocationIssue.unavailable);
        },
      );
      // A warm last fix can arrive before the first stream event.
      try {
        final fix = await source.current();
        if (current() && !receivedStreamFix) _accept(fix);
      } catch (_) {
        // Keep waiting for the live stream; an initial timeout is recoverable.
      }
    } catch (_) {
      if (current()) _fail(LocalLocationIssue.unavailable);
    }
  }

  void _accept(Position fix) {
    if (!fix.latitude.isFinite ||
        !fix.longitude.isFinite ||
        fix.latitude.abs() > 90 ||
        fix.longitude.abs() > 180) {
      return;
    }
    position = fix;
    issue = null;
    enabled = true;
    notifyListeners();
  }

  void _fail(LocalLocationIssue value) {
    stop();
    issue = value;
    notifyListeners();
  }

  /// Release the sole native stream before switching foreground/background settings.
  // Display continuity only: sharing separately validates permission and freshness.
  bool get _hasRecentPosition {
    final time = position?.timestamp;
    if (time == null) return false;
    final age = DateTime.now().difference(time);
    return !age.isNegative && age <= const Duration(minutes: 2);
  }

  Future<void> stopAndWait({bool preservePosition = false}) async {
    _active = false;
    _generation++;
    final subscription = _subscription;
    _subscription = null;
    enabled = false;
    if (!preservePosition || !_hasRecentPosition) position = null;
    await subscription?.cancel();
  }

  void showExternal(Position fix) {
    _accept(fix);
  }

  void stop({bool preservePosition = false}) {
    unawaited(
      stopAndWait(preservePosition: preservePosition).catchError((Object _) {}),
    );
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
