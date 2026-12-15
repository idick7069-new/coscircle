import 'package:coscircle/core/repositories/profile_repository.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:coscircle/core/models/circle.dart';
import 'package:coscircle/core/repositories/social_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coscircle/core/api/api_client.dart';
import 'package:coscircle/core/models/feed_post.dart';
import 'package:coscircle/core/repositories/feed_repository.dart';
import 'package:coscircle/features/feed/presentation/feed_page.dart';

class FixtureFeed extends FeedRepository {
  FixtureFeed() : super(ApiClient(baseUrl: 'https://example.invalid/api'));
  String? requestedKind, requestedScope;
  int likes = 0;
  @override
  Future<FeedResult> list({
    String kind = 'all',
    String scope = 'all',
    String? eventId,
    String? before,
  }) async {
    requestedKind = kind;
    requestedScope = scope;
    return FeedResult.fromJson({
      'items': [
        {
          'id': '1',
          'authorId': '3',
          'nickname': '同坑夥伴',
          'publicCode': 'test',
          'kind': 'booking',
          'body': '週末見！',
          'visibility': 'public',
          'eventId': '10',
          'eventName': '同人活動',
          'eventDate': '2027-01-01',
          'dayIndex': 2,
          'cancelled': true,
          'sameWork': true,
          'workName': '原神',
          'commentsEnabled': true,
          'likeCount': likes,
          'commentCount': 0,
          'liked': likes > 0,
        },
      ],
      'nextCursor': null,
    });
  }

  @override
  Future<List<Map<String, dynamic>>> notifications() async => [];
  @override
  Future<void> like(String id, bool enabled) async {
    likes = enabled ? 1 : 0;
  }
}

class EmptyFeed extends FixtureFeed {
  @override
  Future<FeedResult> list({
    String kind = 'all',
    String scope = 'all',
    String? eventId,
    String? before,
  }) async {
    requestedScope = scope;
    return FeedResult.fromJson({'items': [], 'nextCursor': null});
  }
}

class CircleFixture extends SocialRepository {
  CircleFixture(this.joined)
    : super(apiClient: ApiClient(baseUrl: 'https://example.invalid/api'));
  bool joined;
  bool fail = false;
  @override
  Future<List<CircleGroup>> fetchCircles() async {
    if (fail) throw Exception('測試圈圈查詢失敗');
    return joined
        ? [
            const CircleGroup(
              id: '1',
              name: '測試圈圈',
              inviteCode: 'test',
              inviteUrl: '',
              memberCount: 1,
              isOwner: false,
            ),
          ]
        : [];
  }
}

void main() {
  for (final joined in [false, true]) {
    testWidgets('circle empty state distinguishes membership: $joined', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final feed = EmptyFeed();
      final circles = CircleFixture(joined);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: FeedPage()),
          ),
          GoRoute(
            path: '/circles',
            builder: (context, _) => Scaffold(
              body: TextButton(
                onPressed: () {
                  circles.joined = true;
                  context.pop();
                },
                child: const Text('加入並返回'),
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            feedRepositoryProvider.overrideWithValue(feed),
            socialRepositoryProvider.overrideWithValue(circles),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('這裡還沒有動態'), findsOneWidget);
      await tester.tap(find.text('看看大家'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('小圈圈').last);
      await tester.pumpAndSettle();
      expect(feed.requestedScope, 'circle');
      if (joined) {
        expect(find.text('小圈圈還沒有符合篩選的動態'), findsOneWidget);
        expect(find.text('前往小圈圈'), findsNothing);
      } else {
        expect(find.text('你還沒有加入小圈圈'), findsOneWidget);
        await tester.tap(find.text('前往小圈圈'));
        await tester.pumpAndSettle();
        expect(find.text('加入並返回'), findsOneWidget);
        await tester.tap(find.text('加入並返回'));
        await tester.pumpAndSettle();
        expect(find.text('小圈圈還沒有符合篩選的動態'), findsOneWidget);
        expect(find.text('你還沒有加入小圈圈'), findsNothing);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets('circle lookup failure shows retry instead of no membership', (
    tester,
  ) async {
    final circles = CircleFixture(false)..fail = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          feedRepositoryProvider.overrideWithValue(EmptyFeed()),
          socialRepositoryProvider.overrideWithValue(circles),
        ],
        child: const MaterialApp(home: Scaffold(body: FeedPage())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('看看大家'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('小圈圈').last);
    await tester.pumpAndSettle();
    expect(find.text('重試'), findsOneWidget);
    expect(find.text('你還沒有加入小圈圈'), findsNothing);
    circles.fail = false;
    await tester.tap(find.text('重試'));
    await tester.pumpAndSettle();
    expect(find.text('你還沒有加入小圈圈'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  test(
    'feed model preserves cancellation, circle scope and canonical edit fields',
    () {
      final p = FeedPost({
        'id': 1,
        'authorId': 2,
        'kind': 'booking',
        'cancelled': 1,
        'commentsEnabled': false,
        'visibility': 'circle',
        'circleId': '5',
        'images': ['https://coscircle.app/uploads/a.png'],
      });
      expect(p.id, '1');
      expect(p.cancelled, true);
      expect(p.commentsEnabled, false);
      expect(p.toEditJson()['visibility'], 'circle');
      expect(p.toEditJson()['circleId'], '5');
    },
  );
  for (final width in [320.0, 390.0]) {
    testWidgets(
      'feed shows cancelled booking, same-work signal, filters and working like at width $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final repo = FixtureFeed();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              feedRepositoryProvider.overrideWithValue(repo),
              profileRepositoryProvider.overrideWithValue(
                InMemoryProfileRepository(),
              ),
            ],
            child: const MaterialApp(home: Scaffold(body: FeedPage())),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('已取消預定'), findsOneWidget);
        expect(find.text('跟你同坑 · 原神'), findsOneWidget);
        expect(find.text('分享預定'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.byIcon(Icons.favorite_border));
        await tester.tap(find.byIcon(Icons.favorite_border));
        await tester.pumpAndSettle();
        expect(repo.likes, 1);
        await tester.tap(find.text('看看大家'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('與我同坑').last);
        await tester.pumpAndSettle();
        expect(repo.requestedScope, 'same-work');
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
