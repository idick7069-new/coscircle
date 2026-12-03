import 'package:coscircle/core/api/api_client.dart';
import 'package:coscircle/core/models/circle.dart';
import 'package:coscircle/core/models/event.dart';
import 'package:coscircle/core/models/participant.dart';
import 'package:coscircle/core/models/profile.dart';
import 'package:coscircle/core/repositories/feed_repository.dart';
import 'package:coscircle/core/repositories/profile_repository.dart';
import 'package:coscircle/core/repositories/social_repository.dart';
import 'package:coscircle/core/repositories/event_repository.dart';
import 'package:coscircle/features/feed/presentation/feed_composer_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Feed extends FeedRepository {
  _Feed() : super(ApiClient(baseUrl: 'https://example.invalid/api'));
  Map<String, dynamic>? saved;
  @override
  Future<String> save(Map<String, dynamic> body, {String? id}) async {
    saved = body;
    return '100';
  }
}

class _Social extends SocialRepository {
  _Social()
    : super(apiClient: ApiClient(baseUrl: 'https://example.invalid/api'));
  @override
  Future<List<CircleGroup>> fetchCircles() async => [
    const CircleGroup(
      id: '5',
      name: '同坑圈',
      inviteCode: 'qa',
      inviteUrl: 'https://example.invalid',
      memberCount: 2,
      isOwner: false,
    ),
  ];
}

class _Profile extends InMemoryProfileRepository {
  @override
  Future<UserProfile?> currentProfile() async =>
      const UserProfile(id: '1', nickname: 'QA');
}

class _BookingFeed extends _Feed {
  final lookups = <String>[];
  @override
  Future<Map<String, dynamic>?> bookingShare(
    String eventId,
    int dayIndex,
  ) async {
    lookups.add(eventId);
    return null;
  }
}

class _BookingEvents extends InMemoryEventRepository {
  _BookingEvents({this.onlyEnded = false});
  final bool onlyEnded;

  @override
  Future<List<CosEvent>> fetchEvents() async {
    final now = DateTime.now().toUtc().add(const Duration(hours: 8));
    final today = DateTime(now.year, now.month, now.day);
    return [
      for (final offset in onlyEnded ? [-1] : [-1, 0, 1])
        CosEvent(
          id: '$offset',
          name: '場次$offset',
          category: 'QA',
          startDate: today.add(Duration(days: offset - 1)),
          endDate: today.add(Duration(days: offset)),
          venue: '',
          detailedAddress: '',
          fee: '',
          organizer: '',
          description: '',
        ),
    ];
  }

  @override
  Future<Map<String, List<EventParticipant>>> fetchMyBookings() async => {
    for (final id in ['-1', '0', '1'])
      id: [
        const EventParticipant(
          userId: '1',
          nickname: 'QA',
          role: 'coser',
          isMe: true,
        ),
      ],
  };
}

void main() {
  for (final onlyEnded in [false, true]) {
    testWidgets('booking picker hides ended events (onlyEnded=$onlyEnded)', (
      tester,
    ) async {
      final feed = _BookingFeed();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            feedRepositoryProvider.overrideWithValue(feed),
            socialRepositoryProvider.overrideWithValue(_Social()),
            profileRepositoryProvider.overrideWithValue(_Profile()),
            eventRepositoryProvider.overrideWithValue(
              _BookingEvents(onlyEnded: onlyEnded),
            ),
          ],
          child: const MaterialApp(home: FeedComposerPage(booking: true)),
        ),
      );
      await tester.pumpAndSettle();
      final picker = find.byWidgetPredicate(
        (w) =>
            w is DropdownButtonFormField<String> &&
            w.decoration.labelText == '選擇要分享的預定',
      );
      expect(feed.lookups, onlyEnded ? isEmpty : ['0']);
      if (onlyEnded) {
        expect(picker, findsNothing);
        expect(find.text('目前還沒有可分享的預定，先到行事曆選擇活動並發布預定。'), findsOneWidget);
      } else {
        await tester.tap(picker);
        await tester.pumpAndSettle();
        expect(find.text('場次-1 · D1'), findsNothing);
        expect(find.text('場次0 · D1'), findsWidgets);
        expect(find.text('場次1 · D1'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }
  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'composer requires content and offers circle scope, keeps publish button reachable at text scale $scale',
      (tester) async {
        tester.view.physicalSize = const Size(320, 850);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final feed = _Feed();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              feedRepositoryProvider.overrideWithValue(feed),
              socialRepositoryProvider.overrideWithValue(_Social()),
              profileRepositoryProvider.overrideWithValue(_Profile()),
              eventRepositoryProvider.overrideWithValue(
                InMemoryEventRepository(),
              ),
            ],
            child: MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const FeedComposerPage(),
                      ),
                    ),
                    child: const Text('開始發文'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('開始發文'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final publish = find.text('發佈');
        await tester.ensureVisible(publish);
        await tester.tap(publish);
        await tester.pumpAndSettle();
        expect(feed.saved, isNull);
        expect(find.text('寫一些內容或加入照片吧'), findsOneWidget);
        final body = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == '想分享什麼？',
        );
        await tester.ensureVisible(body);
        await tester.enterText(body, '下一場想找同坑夥伴拍照！');
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        expect(tester.getRect(publish).bottom, lessThanOrEqualTo(550));
        await tester.tap(publish);
        await tester.pumpAndSettle();
        expect(feed.saved?['body'], '下一場想找同坑夥伴拍照！');
        expect(feed.saved?['visibility'], 'public');
        expect(find.text('開始發文'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
