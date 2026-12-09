import 'dart:async';
import 'package:coscircle/core/repositories/location_sync.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> row(String id) => {
  'userId': id,
  'nickname': 'peer',
  'role': 'coser',
  'latitude': 25,
  'longitude': 121,
  'dayIndex': 2,
  'sharedAtEpoch': 1800000000,
};
Map<String, dynamic> response({
  bool reset = false,
  List<dynamic> updates = const [],
  List<dynamic> removed = const [],
  String cursor = 'next',
  String epoch = 'epoch',
}) => {
  'reset': reset,
  'updates': updates,
  'removed': removed,
  'cursor': cursor,
  'epoch': epoch,
  'version': 1,
};
void main() {
  test(
    'merge sparse coordinate patches, retain profile and remove revoked positions',
    () async {
      final cache = LocationSyncCache();
      Future<List<dynamic>> read(Map<String, dynamic> body) => cache.read(
        scope: 'event:2:all',
        sessionVersion: 1,
        fetch: (_) async => body,
      );
      await read(response(reset: true, updates: [row('2')]));
      final changed = await read(
        response(
          updates: [
            {'userId': '2', 'latitude': 26},
          ],
        ),
      );
      expect(changed.single.latitude, 26);
      expect(changed.single.nickname, 'peer');
      expect(await read(response(removed: ['2'])), isEmpty);
    },
  );
  test(
    'scope and account switches start without another viewer cursor',
    () async {
      final cache = LocationSyncCache();
      for (final scope in ['event:2:all', 'event:2:friends', 'event:1:all']) {
        await cache.read(
          scope: scope,
          sessionVersion: 1,
          fetch: (cursor) async {
            expect(cursor, isNull);
            return response(reset: true, updates: [row('2')]);
          },
        );
      }
      final result = await cache.read(
        scope: 'event:2:all',
        sessionVersion: 2,
        fetch: (cursor) async {
          expect(cursor, isNull);
          return response(reset: true);
        },
      );
      expect(result, isEmpty);
    },
  );
  test(
    'restart reset replaces old rows; failed downloads do not advance cursor',
    () async {
      final cache = LocationSyncCache();
      await cache.read(
        scope: 'a',
        sessionVersion: 1,
        fetch: (_) async =>
            response(reset: true, updates: [row('2')], cursor: 'first'),
      );
      await expectLater(
        cache.read(
          scope: 'a',
          sessionVersion: 1,
          fetch: (_) async => throw StateError('offline'),
        ),
        throwsStateError,
      );
      final result = await cache.read(
        scope: 'a',
        sessionVersion: 1,
        fetch: (cursor) async {
          expect(cursor, 'first');
          return response(reset: true, epoch: 'restart');
        },
      );
      expect(result, isEmpty);
    },
  );
  test(
    'overlapping polls are serialized and stale account responses are rejected',
    () async {
      final cache = LocationSyncCache(),
          pending = Completer<Map<String, dynamic>>();
      var secondStarted = false;
      final first = cache.read(
        scope: 'a',
        sessionVersion: 1,
        fetch: (_) async => pending.future,
      );
      final second = cache.read(
        scope: 'a',
        sessionVersion: 1,
        fetch: (cursor) async {
          secondStarted = true;
          expect(cursor, 'first');
          return response();
        },
      );
      await Future<void>.delayed(Duration.zero);
      expect(secondStarted, false);
      pending.complete(response(reset: true, cursor: 'first'));
      await first;
      await second;
      final delayed = Completer<Map<String, dynamic>>();
      final old = cache.read(
        scope: 'a',
        sessionVersion: 1,
        fetch: (_) async => delayed.future,
      );
      final rejected = expectLater(old, throwsStateError);
      await cache.read(
        scope: 'a',
        sessionVersion: 2,
        fetch: (_) async => response(reset: true),
      );
      delayed.complete(response());
      await rejected;
    },
  );
}
