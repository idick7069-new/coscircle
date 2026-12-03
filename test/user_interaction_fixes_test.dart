import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coscircle/core/api/api_client.dart';
import 'package:coscircle/core/models/circle.dart';
import 'package:coscircle/core/models/event.dart';
import 'package:coscircle/core/models/feed_post.dart';
import 'package:coscircle/core/models/participant.dart';
import 'package:coscircle/core/models/profile.dart';
import 'package:coscircle/core/repositories/event_repository.dart';
import 'package:coscircle/core/repositories/feed_repository.dart';
import 'package:coscircle/core/repositories/profile_repository.dart';
import 'package:coscircle/core/repositories/social_repository.dart';
import 'package:coscircle/features/home/presentation/home_shell_page.dart';
import 'package:coscircle/features/feed/presentation/feed_page.dart';
import 'package:coscircle/features/events/presentation/event_list_page.dart';
import 'package:coscircle/features/events/presentation/widgets/event_card.dart';
import 'package:coscircle/features/profile/presentation/profile_page.dart';
import 'package:coscircle/features/profile/presentation/public_profile_page.dart';
import 'package:coscircle/shared/widgets/cos_ui.dart';
import 'package:coscircle/shared/widgets/photo_preview.dart';
import 'package:coscircle/shared/widgets/profile_share_actions.dart';

class _Feed extends FeedRepository {
  _Feed({this.count = 0})
    : super(ApiClient(baseUrl: 'https://example.invalid/api'));
  final int count;
  int lists = 0, likes = 0;
  @override
  Future<FeedResult> list({
    String kind = 'all',
    String scope = 'all',
    String? eventId,
    String? before,
  }) async {
    lists++;
    return FeedResult.fromJson({
      'items': [
        for (var i = 0; i < count; i++)
          {
            'id': '$i',
            'authorId': '2',
            'nickname': '同好$i',
            'body': '動態內容$i',
            'kind': 'general',
            'visibility': 'public',
            'isMe': false,
            'commentsEnabled': true,
            'liked': false,
            'likeCount': 0,
          },
      ],
      'nextCursor': null,
    });
  }

  @override
  Future<List<Map<String, dynamic>>> notifications() async => [];
  @override
  Future<void> like(String id, bool enabled) async {
    likes++;
  }
}

class _Events extends InMemoryEventRepository {
  @override
  Future<List<CosEvent>> fetchEvents() async {
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day);
    return [
      for (final name in ['活動甲', '活動乙'])
        CosEvent(
          id: name,
          name: name,
          category: '同人活動',
          startDate: day,
          endDate: day,
          venue: '場館',
          detailedAddress: '',
          fee: '',
          organizer: '',
          description: '',
        ),
    ];
  }

  @override
  Future<Map<String, List<EventParticipant>>> fetchMyBookings() async => {};
}

class _Profile extends InMemoryProfileRepository {
  @override
  Future<UserProfile?> fetchProfile(String publicCode) => currentProfile();
  @override
  Future<UserProfile?> currentProfile() async => const UserProfile(
    id: '1',
    publicCode: 'profile-code',
    nickname: 'QA',
    facebookUrl: 'www.facebook.com/coscircle',
  );
}

class _Social extends SocialRepository {
  _Social()
    : super(apiClient: ApiClient(baseUrl: 'https://example.invalid/api'));
  @override
  Future<List<CircleGroup>> fetchCircles() async => [];
}

Widget _scope(Widget child, {_Feed? feed}) => ProviderScope(
  overrides: [
    apiClientProvider.overrideWithValue(
      ApiClient(baseUrl: 'https://example.invalid/api')
        ..setAuthToken('fixture-session'),
    ),
    feedRepositoryProvider.overrideWithValue(feed ?? _Feed()),
    eventRepositoryProvider.overrideWithValue(_Events()),
    profileRepositoryProvider.overrideWithValue(_Profile()),
    socialRepositoryProvider.overrideWithValue(_Social()),
  ],
  child: child,
);

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  supportedLocales: const [Locale('zh', 'TW')],
  locale: const Locale('zh', 'TW'),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: true),
    child: child!,
  ),
  home: Scaffold(body: child),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('zh_TW'));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('empty booking action closes composer and opens home calendar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => HomeShellPage(
            initialIndex: state.uri.queryParameters['tab'] == 'events' ? 1 : 0,
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      _scope(
        MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const [Locale('zh', 'TW')],
          locale: const Locale('zh', 'TW'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('分享預定'));
    await tester.pumpAndSettle();
    expect(find.textContaining('目前還沒有可分享的預定'), findsOneWidget);
    await tester.tap(find.text('前往活動頁'));
    await tester.pumpAndSettle();
    expect(find.text('活動月曆'), findsOneWidget);
    expect(find.text('分享場次預定'), findsNothing);
    await tester.tap(find.byTooltip('動態'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('分享預定'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('前往活動頁'));
    await tester.pumpAndSettle();
    expect(find.text('活動月曆'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('liking a scrolled feed keeps offset and loaded posts', (
    tester,
  ) async {
    final feed = _Feed(count: 25);
    await tester.pumpWidget(_scope(_app(const FeedPage()), feed: feed));
    await tester.pumpAndSettle();
    final list = find.byType(ListView).last;
    await tester.drag(list, const Offset(0, -650));
    await tester.pumpAndSettle();
    final controller = tester.widget<ListView>(list).controller!;
    final offset = controller.offset;
    expect(offset, greaterThan(0));
    await tester.tap(find.byIcon(Icons.favorite_border).hitTestable().first);
    await tester.pumpAndSettle();
    expect(feed.likes, 1);
    expect(feed.lists, 1);
    expect(controller.offset, closeTo(offset, 0.1));
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('spotlight is the first event without a duplicate list entry', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _scope(_app(EventListPage(onOpenCurrentEvent: (_) {}))),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('活動甲'), findsOneWidget);
    expect(find.text('活動乙'), findsOneWidget);
    expect(find.byType(EventCard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final public in [false, true]) {
    testWidgets(
      'profile Facebook row opens its normalized web address (public=$public)',
      (tester) async {
        const channel = MethodChannel('plugins.flutter.io/url_launcher');
        final calls = <MethodCall>[];
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return true;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        await tester.pumpWidget(
          _scope(
            _app(
              public
                  ? const PublicProfilePage(publicCode: 'profile-code')
                  : const ProfilePage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final link = find.text('www.facebook.com/coscircle');
        if (public) {
          await tester.scrollUntilVisible(link, 300);
        }
        await tester.ensureVisible(link);
        await tester.pumpAndSettle();
        await tester.tap(link);
        await tester.pumpAndSettle();
        expect(
          calls.single.arguments['url'],
          'https://www.facebook.com/coscircle',
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'photos open a full screen gallery with zoom and close controls',
    (tester) async {
      final bytes = File('assets/mimi/cute-v1/portrait.png').readAsBytesSync();
      final photo = MemoryImage(bytes);
      await tester.pumpWidget(
        _app(
          PhotoPreview(
            image: photo,
            gallery: [photo, photo],
            width: 100,
            height: 100,
          ),
        ),
      );
      await tester.tap(find.byType(PhotoPreview));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsWidgets);
      expect(find.text('1 / 2'), findsOneWidget);
      final scaffold = tester.widgetList<Scaffold>(find.byType(Scaffold)).last;
      expect(scaffold.backgroundColor, Colors.black);
      await tester.drag(find.byType(PageView), const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      await tester.tap(find.byTooltip('關閉圖片'));
      await tester.pumpAndSettle();
      expect(find.byType(PageView), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [
    const Size(360, 640),
    const Size(320, 480),
    const Size(640, 320),
  ]) {
    testWidgets('scanner window center is completely transparent ($size)', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final key = GlobalKey();
      await tester.pumpWidget(
        _app(
          RepaintBoundary(
            key: key,
            child: const ColoredBox(
              color: Colors.white,
              child: CosScannerOverlay(
                icon: Icons.qr_code_scanner,
                title: '掃描名片',
                message: '請將 QRCode 對準中間',
                statusLabel: '名片交換模式',
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
      final center =
          tester.getCenter(find.byKey(const ValueKey('qr-scan-window'))) -
          box.localToGlobal(Offset.zero);
      await tester.runAsync(() async {
        final image = await box.toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        final bytes = data!.buffer.asUint8List();
        final index = (center.dy.floor() * image.width + center.dx.floor()) * 4;
        expect(bytes.sublist(index, index + 4), [255, 255, 255, 255]);
        image.dispose();
      });
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('profile sharing sends the URL and a PNG QR image together', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync(
      'coscircle-profile-share-',
    );
    addTearDown(() => temp.deleteSync(recursive: true));
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const share = MethodChannel('dev.fluttercommunity.plus/share'),
        path = MethodChannel('plugins.flutter.io/path_provider');
    final sent = <Map>[];
    messenger.setMockMethodCallHandler(path, (_) async => temp.path);
    messenger.setMockMethodCallHandler(share, (call) async {
      sent.add(call.arguments as Map);
      return 'qa';
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(path, null);
      messenger.setMockMethodCallHandler(share, null);
    });
    const url = 'https://coscircle.app/app/#/profiles/profile-code';
    await tester.pumpWidget(
      _app(const ProfileShareActions(url: url, nickname: 'QA')),
    );
    await tester.tap(find.text('分享連結與 QRCode 圖片'));
    await tester.pump();
    for (var i = 0; i < 100 && sent.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(sent, hasLength(1));
    expect(sent.single['text'], contains(url));
    final image = File(
      (sent.single['paths'] as List).single as String,
    ).readAsBytesSync();
    await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(image);
      final frame = await codec.getNextFrame();
      expect(frame.image.width, 512);
      expect(frame.image.height, 512);
      final pixels = (await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!.buffer.asUint8List();
      expect(pixels.take(4), [255, 255, 255, 255]);
      expect(pixels.where((v) => v == 0).length, greaterThan(1000));
      frame.image.dispose();
      codec.dispose();
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('只分享連結'));
    await tester.pumpAndSettle();
    expect(sent, hasLength(2));
    expect(sent.last['text'], contains(url));
    expect(sent.last['paths'], isNull);
    expect(tester.takeException(), isNull);
  });
}
