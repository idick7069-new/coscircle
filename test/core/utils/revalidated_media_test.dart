import 'dart:async';
import 'dart:typed_data';
import 'package:coscircle/core/api/api_client.dart';
import 'package:coscircle/core/utils/media_byte_cache.dart';
import 'package:coscircle/core/utils/revalidated_media.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.respond);
  final FutureOr<ResponseBody> Function(RequestOptions) respond;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async => respond(options);
  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(mediaByteCache.clear);
  test(
    'a changed signed URL revalidates and reuses bytes only on 304; denial drops cached content',
    () async {
      var count = 0;
      final dio = Dio()
        ..httpClientAdapter = _Adapter((request) {
          count++;
          if (count == 1) {
            expect(request.headers['If-None-Match'], isNull);
            return ResponseBody.fromBytes(
              [1, 2, 3],
              200,
              headers: {
                'etag': ['"v1"'],
              },
            );
          }
          expect(request.headers['If-None-Match'], '"v1"');
          return ResponseBody.fromBytes([], count == 2 ? 304 : 404);
        });
      Future<Uint8List> load(int signature) => revalidatedMedia(
        dio,
        Uri.parse('https://coscircle.app/uploads/photo.png?s=$signature'),
        cacheKey: 'same-session-path-size',
        isActive: () => true,
      );
      expect(await load(1), [1, 2, 3]);
      expect(await load(2), [1, 2, 3]);
      await expectLater(load(3), throwsA(isA<DioException>()));
      expect(mediaByteCache.get('same-session-path-size'), isNull);
      expect(count, 3);
    },
  );
  test(
    'logout clears cache and a late old-session response cannot repopulate it',
    () async {
      final api = ApiClient(baseUrl: 'https://coscircle.app/api')
        ..setAuthToken('fixture');
      final version = api.sessionVersion;
      final pending = Completer<ResponseBody>();
      final entered = Completer<void>();
      final dio = Dio()
        ..httpClientAdapter = _Adapter((_) {
          entered.complete();
          return pending.future;
        });
      mediaByteCache.put('old', MediaBytes(Uint8List(1), 'tag'));
      final loading = revalidatedMedia(
        dio,
        Uri.parse('https://coscircle.app/uploads/photo.png'),
        cacheKey: 'old',
        isActive: () => version == api.sessionVersion,
      );
      final failed = expectLater(loading, throwsStateError);
      await entered.future;
      api.setAuthToken(null);
      expect(mediaByteCache.get('old'), isNull);
      pending.complete(
        ResponseBody.fromBytes(
          [4],
          200,
          headers: {
            'etag': ['"new"'],
          },
        ),
      );
      await failed;
      expect(mediaByteCache.get('old'), isNull);
    },
  );
}
