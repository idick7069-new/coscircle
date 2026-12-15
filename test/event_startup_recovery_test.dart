import 'dart:async';
import 'dart:convert';
import 'package:coscircle/core/api/api_client.dart';
import 'package:coscircle/core/models/event.dart';
import 'package:coscircle/core/providers/event_providers.dart';
import 'package:coscircle/core/repositories/event_repository.dart';
import 'package:coscircle/core/services/auth_state.dart';
import 'package:coscircle/core/services/token_store.dart';
import 'package:coscircle/features/current_event/presentation/current_event_page.dart';
import 'package:coscircle/features/current_event/presentation/local_map_location.dart';
import 'package:coscircle/features/events/presentation/event_list_page.dart';
import 'package:coscircle/features/social/presentation/social_page.dart'
    show circlesProvider;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'local_map_location_test.dart' show FakeLocalSource;

class _Store extends TokenStore {
  Future<String?> Function() readValue = () async => 'synthetic-session';
  bool failDelete = false;
  @override
  Future<String?> read() => readValue();
  @override
  Future<void> write(String? token) async {
    if (token == null && failDelete) {
      throw PlatformException(code: 'storage_unavailable');
    }
  }
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.respond);
  Future<ResponseBody> Function(RequestOptions) respond;
  int calls = 0;
  bool cancelled = false;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancelFuture,
  ) {
    calls++;
    cancelFuture?.then((_) => cancelled = true);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object data, [int status = 200]) => ResponseBody.fromString(
  jsonEncode(data),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

class _SlowEvents extends InMemoryEventRepository {
  int calls = 0;
  @override
  Future<List<CosEvent>> fetchEvents() {
    calls++;
    return calls == 1 ? Completer<List<CosEvent>>().future : Future.value([]);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('zh_TW'));
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    sessionExpired.value = false;
  });
  test(
    'credential read failure rejects request and retry works without restart',
    () async {
      final store = _Store()
        ..readValue = () async =>
            throw PlatformException(code: 'storage_unavailable');
      final adapter = _Adapter((_) async => _json([]));
      final api = ApiClient(
        baseUrl: 'https://example.invalid/api',
        adapter: adapter,
        tokenStore: store,
      );
      await expectLater(
        api.get('/events').timeout(const Duration(seconds: 1)),
        throwsA(
          isA<DioException>().having(
            (e) => e.error,
            'storage error',
            isA<PlatformException>(),
          ),
        ),
      );
      expect(adapter.calls, 0);
      store.readValue = () async => 'synthetic-session';
      expect((await api.get('/events')).statusCode, 200);
      expect(adapter.calls, 1);
    },
  );
  test('credential read timeout settles the request', () async {
    final store = _Store()..readValue = () => Completer<String?>().future;
    final adapter = _Adapter((_) async => _json([]));
    final api = ApiClient(
      baseUrl: 'https://example.invalid/api',
      adapter: adapter,
      tokenStore: store,
      credentialTimeout: const Duration(milliseconds: 10),
    );
    await expectLater(
      api.get('/events').timeout(const Duration(seconds: 1)),
      throwsA(
        isA<DioException>().having(
          (e) => e.error,
          'bounded wait',
          isA<TimeoutException>(),
        ),
      ),
    );
    expect(adapter.calls, 0);
  });
  test(
    '401 settles and expires session even if secure deletion fails',
    () async {
      final store = _Store()..failDelete = true;
      final api = ApiClient(
        baseUrl: 'https://example.invalid/api',
        adapter: _Adapter((_) async => _json({'error': 'unauthorized'}, 401)),
        tokenStore: store,
      )..setAuthToken('synthetic-session');
      await expectLater(
        api.get('/events').timeout(const Duration(seconds: 1)),
        throwsA(
          isA<DioException>().having(
            (e) => e.response?.statusCode,
            'status',
            401,
          ),
        ),
      );
      expect(sessionExpired.value, true);
      expect(await api.restoreAuthToken(), isNull);
    },
  );
  test(
    'event deadline cancels stalled HTTP and same repository can retry',
    () async {
      final adapter = _Adapter((_) => Completer<ResponseBody>().future);
      final api = ApiClient(
        baseUrl: 'https://example.invalid/api',
        adapter: adapter,
      )..setAuthToken('synthetic-session');
      final repo = ApiEventRepository(
        apiClient: api,
        loadTimeout: const Duration(milliseconds: 20),
      );
      await expectLater(repo.fetchEvents(), throwsA(isA<TimeoutException>()));
      await Future<void>.delayed(Duration.zero);
      expect(adapter.cancelled, true);
      adapter.respond = (_) async => _json([]);
      expect(await repo.fetchEvents(), isEmpty);
    },
  );
  test(
    'late credential restoration cannot send an expired event load',
    () async {
      final credential = Completer<String?>();
      final store = _Store()..readValue = () => credential.future;
      final adapter = _Adapter((_) async => _json([]));
      final api = ApiClient(
        baseUrl: 'https://example.invalid/api',
        adapter: adapter,
        tokenStore: store,
      );
      final repo = ApiEventRepository(
        apiClient: api,
        loadTimeout: const Duration(milliseconds: 10),
      );
      await expectLater(repo.fetchEvents(), throwsA(isA<TimeoutException>()));
      credential.complete('synthetic-session');
      await Future<void>.delayed(Duration.zero);
      expect(adapter.calls, 0);
      expect(await repo.fetchEvents(), isEmpty);
    },
  );
  for (final current in [false, true]) {
    testWidgets(
      '${current ? 'current event' : 'event list'} stops loading after deadline and retries without restart',
      (tester) async {
        final events = _SlowEvents();
        final source = FakeLocalSource();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              eventRepositoryProvider.overrideWithValue(events),
              localLocationSourceProvider.overrideWithValue(source),
              circlesProvider.overrideWith((ref) async => []),
            ],
            child: MaterialApp(
              home: current
                  ? const CurrentEventPage()
                  : Scaffold(body: EventListPage(onOpenCurrentEvent: (_) {})),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(find.text('重新載入活動'), findsOneWidget);
        await tester.pump(const Duration(seconds: 26));
        await tester.pump();
        expect(find.text('活動載入失敗'), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        expect(events.calls, 1);
        await tester.tap(find.text(current ? '重新載入活動' : '重新整理'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        await tester.pump();
        expect(events.calls, 2);
        expect(find.text('活動載入失敗'), findsNothing);
        final container = ProviderScope.containerOf(
          tester.element(
            find.byType(current ? CurrentEventPage : EventListPage),
          ),
        );
        expect(container.read(eventsProvider).hasValue, true);
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
        await source.stream.close();
      },
    );
  }
}
