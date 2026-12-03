import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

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
  Future<Position> current() => Geolocator.getCurrentPosition(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      timeLimit: Duration(seconds: 12),
    ),
  );
  @override
  Stream<Position> watch() =>
      Geolocator.getPositionStream(locationSettings: _settings);
}

enum LocalLocationIssue { serviceDisabled, denied, deniedForever, unavailable }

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

  void stop() {
    _active = false;
    _generation++;
    unawaited(_subscription?.cancel());
    _subscription = null;
    enabled = false;
    position = null;
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
