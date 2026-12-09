import 'dart:async';
import 'package:coscircle/features/current_event/presentation/live_location_sharing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'local_map_location_test.dart' show FakeLocalSource, fix;

void main() {
  late FakeLocalSource source;
  late LiveLocationSharing sharing;
  late DateTime now;
  late List<String> writes;
  late List<Position> positions;
  late bool validSession;
  Completer<void>? uploading;
  late bool failDelete;

  setUp(() {
    now = DateTime.now();
    source = FakeLocalSource();
    writes = [];
    positions = [];
    validSession = false;
    uploading = null;
    failDelete = false;
    sharing = LiveLocationSharing(
      source: source,
      now: () => now,
      beginSession: () => validSession = true,
      endSession: () => validSession = false,
      sessionActive: () => validSession,
      publish: (share, position, initial) async {
        writes.add(initial ? 'start' : 'update');
        positions.add(position);
        if (!initial) await uploading?.future;
      },
      remove: (_) async {
        writes.add('delete');
        if (failDelete) throw StateError('offline');
      },
    );
  });
  tearDown(() async {
    sharing.dispose();
    await source.stream.close();
  });
  LiveShare share({int seconds = 60}) => LiveShare(
    eventId: 'event',
    dayIndex: 2,
    visibility: 'circle',
    duration: Duration(seconds: seconds),
    expiresAt: now.add(Duration(seconds: seconds)),
  );
  Future<void> move(double lat) async {
    source.stream.add(fix(lat));
    await Future<void>.delayed(Duration.zero);
  }

  test('collects and uploads nothing before explicit enable', () async {
    await move(25);
    await sharing.tick();
    expect(writes, isEmpty);
    expect(source.currentCalls, 0);
  });
  test(
    'moving updates the existing audience and expiry without page ownership',
    () async {
      await sharing.start(share(), fix(25));
      final original = sharing.active;
      await move(25.01);
      now = now.add(const Duration(seconds: 11));
      await sharing.tick();
      expect(writes, ['start', 'update']);
      expect(sharing.active, same(original));
      expect(sharing.active!.dayIndex, 2);
      expect(sharing.active!.visibility, 'circle');
    },
  );
  test('rate limits and coalesces fixes, without replaying a route', () async {
    await sharing.start(share(), fix(25));
    await move(25.01);
    await move(25.02);
    await sharing.tick();
    expect(writes, ['start']);
    now = now.add(const Duration(seconds: 11));
    await sharing.tick();
    expect(positions.last.latitude, 25.02);
    await sharing.tick();
    expect(writes, ['start', 'update']);
  });
  test(
    'permission revocation stops tracking and removes the last shared position',
    () async {
      await sharing.start(share(), fix(25));
      source.allowed = LocationPermission.denied;
      await sharing.tick();
      expect(sharing.active, isNull);
      expect(writes, ['start', 'delete']);
      expect(source.cancellations, 1);
    },
  );
  test('expiry ends sharing rather than extending the server expiry', () async {
    await sharing.start(share(seconds: 1), fix(25));
    now = now.add(const Duration(seconds: 2));
    await sharing.tick();
    expect(sharing.active, isNull);
    expect(writes, ['start', 'delete']);
  });
  test(
    'a late upload completes before stop deletes and cannot revive sharing',
    () async {
      await sharing.start(share(), fix(25));
      uploading = Completer<void>();
      await move(25.01);
      now = now.add(const Duration(seconds: 11));
      final update = sharing.tick();
      await Future<void>.delayed(Duration.zero);
      final stop = sharing.stop();
      await Future<void>.delayed(Duration.zero);
      expect(writes, ['start', 'update']);
      expect(sharing.active, isNull);
      uploading!.complete();
      await update;
      await stop;
      expect(writes, ['start', 'update', 'delete']);
      await move(26);
      await sharing.tick();
      expect(writes.length, 3);
    },
  );
  test(
    'session change cancels collection and never sends for a new account',
    () async {
      await sharing.start(share(), fix(25));
      validSession = false;
      sharing.reset();
      await move(26);
      await sharing.tick();
      expect(sharing.active, isNull);
      expect(writes, ['start']);
    },
  );
  test('stale or invalid fixes are not uploaded', () async {
    await sharing.start(share(seconds: 120), fix(25));
    await move(double.nan);
    await sharing.tick();
    expect(writes, ['start']);
    await move(25.1);
    now = now.add(const Duration(seconds: 50));
    await sharing.tick();
    expect(writes, ['start']);
  });
  test(
    'offline stop still cancels local GPS and reports the server expiry bound',
    () async {
      await sharing.start(share(), fix(25));
      failDelete = true;
      await expectLater(sharing.stop(), throwsStateError);
      expect(sharing.active, isNull);
      expect(source.cancellations, 1);
      expect(sharing.message, contains('直到原分享到期'));
    },
  );
  test(
    'automatic stop failure is contained rather than an unhandled future',
    () async {
      await sharing.start(share(), fix(25));
      failDelete = true;
      source.stream.addError(StateError('permission revoked'));
      await Future<void>.delayed(Duration.zero);
      expect(sharing.active, isNull);
      expect(sharing.message, contains('原分享到期'));
    },
  );
  test(
    'foreground-only sharing stops when the app enters the background',
    () async {
      await sharing.start(share(), fix(25));
      sharing.didChangeAppLifecycleState(AppLifecycleState.paused);
      await Future<void>.delayed(Duration.zero);
      expect(sharing.active, isNull);
      expect(writes, ['start', 'delete']);
    },
  );
  test('background sharing requires authorization before any upload', () async {
    final guarded = LiveLocationSharing(
      source: source,
      beginSession: () => validSession = true,
      endSession: () => validSession = false,
      sessionActive: () => validSession,
      backgroundAllowed: () async => false,
      publish: (s, p, i) async => writes.add('upload'),
      remove: (_) async {},
    );
    addTearDown(guarded.dispose);
    await expectLater(
      guarded.start(
        LiveShare(
          eventId: 'event',
          dayIndex: 2,
          visibility: 'circle',
          duration: const Duration(minutes: 15),
          expiresAt: now.add(const Duration(minutes: 15)),
          background: true,
        ),
        fix(25),
      ),
      throwsStateError,
    );
    expect(writes, isEmpty);
  });
  test(
    'authorized background sharing survives a lifecycle pause and uses its own stream',
    () async {
      final backgroundSource = FakeLocalSource();
      final controller = LiveLocationSharing(
        source: source,
        backgroundSource: backgroundSource,
        now: () => now,
        beginSession: () => validSession = true,
        endSession: () => validSession = false,
        sessionActive: () => validSession,
        backgroundAllowed: () async => true,
        publish: (s, p, initial) async =>
            writes.add(initial ? 'start' : 'update'),
        remove: (_) async => writes.add('delete'),
      );
      await controller.start(
        LiveShare(
          eventId: 'event',
          dayIndex: 2,
          visibility: 'circle',
          duration: const Duration(minutes: 15),
          expiresAt: now.add(const Duration(minutes: 15)),
          background: true,
        ),
        fix(25),
      );
      controller.didChangeAppLifecycleState(AppLifecycleState.paused);
      source.stream.add(fix(26));
      backgroundSource.stream.add(fix(25.02));
      await Future<void>.delayed(Duration.zero);
      now = now.add(const Duration(seconds: 11));
      await controller.tick();
      expect(controller.active, isNotNull);
      expect(controller.lastPosition!.latitude, 25.02);
      expect(writes, ['start', 'update']);
      controller.dispose();
      await backgroundSource.stream.close();
    },
  );

  test(
    'stopping during initial publishing removes the row after the request finishes',
    () async {
      final accepted = Completer<void>();
      final controller = LiveLocationSharing(
        source: source,
        beginSession: () => validSession = true,
        endSession: () => validSession = false,
        sessionActive: () => validSession,
        publish: (s, p, initial) async {
          writes.add('start');
          await accepted.future;
        },
        remove: (_) async => writes.add('delete'),
      );
      final start = controller.start(share(), fix(25));
      final failedStart = expectLater(start, throwsStateError);
      await Future<void>.delayed(Duration.zero);
      final stop = controller.stop();
      accepted.complete();
      await stop;
      await failedStart;
      expect(writes, ['start', 'delete']);
      expect(controller.active, isNull);
      controller.dispose();
    },
  );
  test(
    'background revocation stops collection even while foreground permission remains',
    () async {
      var allowed = true;
      final controller = LiveLocationSharing(
        source: source,
        beginSession: () => validSession = true,
        endSession: () => validSession = false,
        sessionActive: () => validSession,
        backgroundAllowed: () async => allowed,
        publish: (s, p, i) async => writes.add('start'),
        remove: (_) async => writes.add('delete'),
      );
      await controller.start(
        LiveShare(
          eventId: 'event',
          dayIndex: 2,
          visibility: 'circle',
          duration: const Duration(minutes: 15),
          expiresAt: now.add(const Duration(minutes: 15)),
          background: true,
        ),
        fix(25),
      );
      allowed = false;
      await controller.tick();
      expect(controller.active, isNull);
      expect(writes, ['start', 'delete']);
      controller.dispose();
    },
  );
}
