import 'dart:async';
import 'package:coscircle/features/current_event/presentation/local_map_location.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

Position fix(double latitude) => Position(
  longitude: 121.5,
  latitude: latitude,
  timestamp: DateTime.now(),
  accuracy: 5,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

class FakeLocalSource implements LocalLocationSource {
  bool service = true;
  LocationPermission allowed = LocationPermission.whileInUse;
  int prompts = 0;
  int cancellations = 0;
  int currentCalls = 0;
  final initial = Completer<Position>();
  Completer<Position>? nextFix;
  late final stream = StreamController<Position>.broadcast(
    onCancel: () => cancellations++,
  );
  @override
  Future<bool> serviceEnabled() async => service;
  @override
  Future<LocationPermission> permission() async => allowed;
  @override
  Future<LocationPermission> requestPermission() async {
    prompts++;
    return allowed;
  }

  @override
  Future<Position> current() {
    currentCalls++;
    return (nextFix ?? initial).future;
  }

  @override
  Stream<Position> watch() => stream.stream;
}

void main() {
  test(
    'sharing reuses a recent local fix but still checks permission',
    () async {
      final source = FakeLocalSource();
      final recent = fix(25);
      expect(
        await currentSharingPosition(source, recentPosition: recent),
        same(recent),
      );
      expect(source.currentCalls, 0);
      source.allowed = LocationPermission.denied;
      await expectLater(
        currentSharingPosition(source, recentPosition: recent),
        throwsException,
      );
      expect(source.currentCalls, 0);
    },
  );
  test('sharing requests a new fix when the cached position is old', () async {
    final source = FakeLocalSource()..initial.complete(fix(26));
    final stale = Position.fromMap({
      ...fix(25).toJson(),
      'timestamp': DateTime.now()
          .subtract(const Duration(minutes: 1))
          .millisecondsSinceEpoch,
    });
    expect(
      (await currentSharingPosition(source, recentPosition: stale)).latitude,
      26,
    );
    expect(source.currentCalls, 1);
  });
  test('sharing rejects permission revoked while waiting for a fix', () async {
    final source = FakeLocalSource();
    final result = currentSharingPosition(source);
    final failed = expectLater(result, throwsException);
    await Future<void>.delayed(Duration.zero);
    source.allowed = LocationPermission.denied;
    source.initial.complete(fix(25));
    await failed;
    expect(source.prompts, 0);
  });
  test('sharing rejects invalid coordinates even with permission', () async {
    final source = FakeLocalSource()..initial.complete(fix(double.nan));
    await expectLater(currentSharingPosition(source), throwsException);
  });
  test(
    'final access check never prompts or accepts undetermined permission',
    () async {
      final source = FakeLocalSource()
        ..allowed = LocationPermission.unableToDetermine;
      await expectLater(ensureLocationAccess(source), throwsException);
      expect(source.prompts, 0);
      source.allowed = LocationPermission.whileInUse;
      source.service = false;
      await expectLater(ensureLocationAccess(source), throwsException);
    },
  );
  test(
    'local fixes update without a sharing service and old initial fix cannot rewind stream',
    () async {
      final source = FakeLocalSource();
      final local = LocalMapLocation(source);
      final start = local.start();
      await Future<void>.delayed(Duration.zero);
      source.stream.add(fix(25.1));
      await Future<void>.delayed(Duration.zero);
      expect(local.enabled, true);
      expect(local.position!.latitude, 25.1);
      source.initial.complete(fix(24));
      await start;
      expect(local.position!.latitude, 25.1);
      source.stream.add(fix(25.2));
      await Future<void>.delayed(Duration.zero);
      expect(local.position!.latitude, 25.2);
      local.stop();
      expect(local.position, isNull);
      expect(source.cancellations, 1);
      local.dispose();
      await source.stream.close();
    },
  );
  test(
    'pause preserves a recent fix while resume waits for a new one',
    () async {
      final source = FakeLocalSource()..initial.complete(fix(25));
      final local = LocalMapLocation(source);
      await local.start();
      await local.stopAndWait(preservePosition: true);
      expect(local.enabled, false);
      expect(local.position!.latitude, 25);
      source.nextFix = Completer<Position>();
      final resume = local.start(requestPermission: false);
      await Future<void>.delayed(Duration.zero);
      expect(local.position!.latitude, 25);
      source.stream.add(fix(26));
      await Future<void>.delayed(Duration.zero);
      source.nextFix!.complete(fix(24));
      await resume;
      expect(local.position!.latitude, 26);
      local.dispose();
      await source.stream.close();
    },
  );
  test('revoked permission discards the retained fix on resume', () async {
    final source = FakeLocalSource()..initial.complete(fix(25));
    final local = LocalMapLocation(source);
    await local.start();
    await local.stopAndWait(preservePosition: true);
    source.allowed = LocationPermission.denied;
    await local.start(requestPermission: false);
    expect(local.position, isNull);
    expect(local.issue, LocalLocationIssue.denied);
    local.dispose();
    await source.stream.close();
  });
  test('an old fix cannot be retained for a background return', () async {
    final source = FakeLocalSource();
    final old = Position.fromMap({
      ...fix(25).toJson(),
      'timestamp': DateTime.now()
          .subtract(const Duration(minutes: 3))
          .millisecondsSinceEpoch,
    });
    source.initial.complete(old);
    final local = LocalMapLocation(source);
    await local.start();
    await local.stopAndWait(preservePosition: true);
    expect(local.position, isNull);
    local.dispose();
    await source.stream.close();
  });
  test('late permission result after leaving cannot start tracking', () async {
    final permission = Completer<LocationPermission>();
    final source = _DelayedPermission(permission);
    final local = LocalMapLocation(source);
    final start = local.start();
    await Future<void>.delayed(Duration.zero);
    local.stop();
    permission.complete(LocationPermission.whileInUse);
    await start;
    expect(local.enabled, false);
    expect(source.watches, 0);
    local.dispose();
  });
  for (final permission in [
    LocationPermission.denied,
    LocationPermission.deniedForever,
  ]) {
    test(
      'denied permission remains local and resume does not prompt again: $permission',
      () async {
        final source = FakeLocalSource()..allowed = permission;
        final local = LocalMapLocation(source);
        await local.start();
        expect(local.enabled, false);
        expect(local.position, isNull);
        expect(
          local.issue,
          permission == LocationPermission.denied
              ? LocalLocationIssue.denied
              : LocalLocationIssue.deniedForever,
        );
        final prompts = source.prompts;
        await local.start(requestPermission: false);
        expect(source.prompts, prompts);
        local.dispose();
      },
    );
  }
  test(
    'disabled GPS does not request permission or show a fake position',
    () async {
      final source = FakeLocalSource()..service = false;
      final local = LocalMapLocation(source);
      await local.start();
      expect(local.issue, LocalLocationIssue.serviceDisabled);
      expect(source.prompts, 0);
      expect(local.position, isNull);
      local.dispose();
    },
  );
  test('stream failure clears the local fix and can be retried', () async {
    final source = FakeLocalSource();
    source.initial.complete(fix(25));
    final local = LocalMapLocation(source);
    await local.start();
    source.stream.addError(StateError('GPS off'));
    await Future<void>.delayed(Duration.zero);
    expect(local.enabled, false);
    expect(local.position, isNull);
    expect(local.issue, LocalLocationIssue.unavailable);
    await local.start(requestPermission: false);
    expect(local.enabled, true);
    local.dispose();
    await source.stream.close();
  });
}

class _DelayedPermission extends FakeLocalSource {
  _DelayedPermission(this.result);
  final Completer<LocationPermission> result;
  int watches = 0;
  @override
  Future<LocationPermission> permission() => result.future;
  @override
  Stream<Position> watch() {
    watches++;
    return super.watch();
  }
}
