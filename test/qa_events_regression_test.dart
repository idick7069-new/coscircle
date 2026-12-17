import 'package:coscircle/core/utils/secure_media_image.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:coscircle/core/models/booking.dart';
import 'package:coscircle/core/theme/app_theme.dart';
import 'package:coscircle/core/models/circle.dart';
import 'package:coscircle/core/models/event.dart';
import 'package:coscircle/core/models/participant.dart';
import 'package:coscircle/core/providers/event_providers.dart';
import 'package:coscircle/core/repositories/event_repository.dart';
import 'package:coscircle/core/utils/picked_image_provider_io.dart' as native;
import 'package:coscircle/core/utils/picked_image_provider_web.dart' as web;
import 'package:coscircle/features/events/presentation/event_booking_share_page.dart';
import 'package:coscircle/features/events/presentation/event_detail_page.dart';
import 'package:coscircle/features/events/presentation/event_list_page.dart';
import 'package:coscircle/features/events/presentation/my_events_page.dart';
import 'package:coscircle/features/social/presentation/social_page.dart'
    show followingProvider;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:table_calendar/table_calendar.dart';

const _character = '這是一個很長的預設角色名稱';

CosEvent _event({bool followed = false}) {
  final start = DateTime.now().add(const Duration(days: 10));
  return CosEvent(
    id: 'qa-events',
    name: '活動回歸測試',
    category: '同人活動',
    startDate: DateTime(start.year, start.month, start.day),
    endDate: DateTime(start.year, start.month, start.day + 2),
    venue: '測試會場',
    detailedAddress: '',
    fee: '',
    organizer: '',
    description: '',
    isJoined: true,
    joinedDayIndexes: const [1, 2, 3],
    hasFollowedParticipants: followed,
    followedDayIndexes: followed ? const [1] : const [],
  );
}

EventParticipant _participant(int day, {String message = ''}) =>
    EventParticipant(
      userId: 'me',
      nickname: 'QA',
      role: 'coser',
      dayIndex: day,
      characterName: _character,
      isMe: true,
      isFollowed: true,
      message: message,
    );

class _ShareImagePicker extends ImagePicker {
  bool cancelled = false;
  bool invalid = false;
  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async => cancelled
      ? null
      : invalid
      ? XFile.fromData(Uint8List.fromList([1, 2, 3]), name: 'invalid.png')
      : XFile.fromData(
          File('assets/mimi/cute-v1/portrait.png').readAsBytesSync(),
          name: 'portrait.png',
        );
}

class _Events extends InMemoryEventRepository {
  _Events(this.event);
  final CosEvent event;
  Completer<void>? pendingSave;
  final savedBookings = <EventBooking>[];

  @override
  Future<List<CosEvent>> fetchEvents() async => [event];
  @override
  Future<List<EventParticipant>> fetchParticipants(String eventId) async => [
    for (var day = 1; day <= 3; day++) _participant(day),
  ];
  @override
  Future<Map<String, List<EventParticipant>>> fetchMyBookings() async => {
    event.id: await fetchParticipants(event.id),
  };
  @override
  Future<void> upsertBooking(EventBooking booking) async {
    savedBookings.add(booking);
    await pendingSave?.future;
  }
}

class _RelationshipEvents extends _Events {
  _RelationshipEvents() : super(_event());

  bool followed = false;
  bool blocked = false;

  @override
  Future<List<CosEvent>> fetchEvents() async => [_event(followed: followed)];

  @override
  Future<List<EventParticipant>> fetchParticipants(String eventId) async => [
    if (!blocked)
      EventParticipant(
        userId: 'peer',
        nickname: '測試同好',
        role: 'coser',
        dayIndex: 1,
        isFollowed: followed,
      ),
  ];

  @override
  Future<void> followUser(String userId) async {
    expect(userId, 'peer');
    followed = true;
  }

  @override
  Future<void> unfollowUser(String userId) async {
    expect(userId, 'peer');
    followed = false;
  }

  @override
  Future<void> blockUser(String userId) async {
    expect(userId, 'peer');
    blocked = true;
    followed = false;
  }
}

Widget _host(Widget page, _Events repository, {ThemeData? theme}) =>
    ProviderScope(
      overrides: [eventRepositoryProvider.overrideWithValue(repository)],
      child: MaterialApp(
        theme: theme,
        locale: const Locale('zh', 'TW'),
        supportedLocales: const [Locale('zh', 'TW')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(body: page),
      ),
    );

Finder _canvas() => find.byWidgetPredicate(
  (widget) =>
      widget is RepaintBoundary &&
      widget.child is SizedBox &&
      (widget.child! as SizedBox).width == 1800,
);

Finder _labelFields() => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == '角色名文字',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('zh_TW'));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Q24 native and web preserve upload origin, port and signed query', () {
    for (final origin in [
      'http://localhost:8080',
      'http://127.0.0.1:4000',
      'http://10.0.2.2:8080',
      'https://192.168.5.198:9443',
      'http://172.20.0.3:3000',
      'https://media.example.com',
    ]) {
      final url = '$origin/uploads/a.png?signature=abc%2Fdef#preview';
      expect((native.pickedImageProvider(url)! as NetworkImage).url, url);
      expect((web.pickedImageProvider(url)! as NetworkImage).url, url);
    }
    expect(native.pickedImageProvider(''), isNull);
    expect(web.pickedImageProvider(''), isNull);
    expect(native.pickedImageProvider('/tmp/outfit.png'), isA<FileImage>());
    expect(
      (web.pickedImageProvider('blob:https://example.com/image')!
              as NetworkImage)
          .url,
      'blob:https://example.com/image',
    );
  });

  test(
    'web images allow HTML fallback when a public image has no CORS headers',
    () {
      final image =
          web.pickedImageProvider('https://media.example.com/event.webp')!
              as NetworkImage;
      expect(image.webHtmlElementStrategy, WebHtmlElementStrategy.fallback);
    },
  );

  test(
    'legacy CosCircle uploads use the HTTPS domain and preserve the file query',
    () {
      const path = '/uploads/avatar.png?signature=abc%2Fdef#preview';
      for (final origin in [
        'http://34.187.168.222',
        'https://34.187.168.222',
        'http://coscircle.app',
      ]) {
        for (final image in [
          native.pickedImageProvider('$origin$path'),
          web.pickedImageProvider('$origin$path'),
        ]) {
          expect(image, isA<SecureMediaImage>());
          expect(
            (image! as SecureMediaImage).url,
            'https://coscircle.app$path',
          );
        }
      }
    },
  );

  for (final fromMyEvents in [false, true]) {
    testWidgets(
      'Q07 dismissal guards from ${fromMyEvents ? 'my events' : 'detail'}',
      (tester) async {
        tester.view.physicalSize = const Size(1000, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final event = _event();
        final repository = _Events(event);
        await tester.pumpWidget(
          _host(
            fromMyEvents
                ? const MyEventsPage()
                : EventDetailPage(eventId: event.id),
            repository,
          ),
        );
        await tester.pumpAndSettle();
        final edit = fromMyEvents
            ? find.text('修改').first
            : find.byKey(const ValueKey('detail-booking-1'));
        await tester.ensureVisible(edit);
        await tester.tap(edit);
        await tester.pumpAndSettle();
        expect(find.byType(BookingSheet), findsOneWidget);
        final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
        expect(sheet.enableDrag, isFalse);
        expect(sheet.showDragHandle, isFalse);
        final character = find.byWidgetPredicate(
          (widget) =>
              widget is TextField && widget.decoration?.labelText == '角色名',
        );
        await tester.ensureVisible(character);
        await tester.enterText(character, '保留草稿');
        await tester.pumpAndSettle();
        await tester.drag(find.byType(BookingSheet), const Offset(0, 700));
        await tester.pumpAndSettle();
        expect(find.byType(BookingSheet), findsOneWidget);
        await tester.tapAt(const Offset(2, 2));
        await tester.pumpAndSettle();
        expect(find.text('捨棄未儲存的預定？'), findsOneWidget);
        await tester.tap(find.text('繼續編輯'));
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(character).controller!.text, '保留草稿');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('捨棄未儲存的預定？'), findsOneWidget);
        await tester.tap(find.text('繼續編輯'));
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(character).controller!.text, '保留草稿');
        final close = find.byTooltip('關閉');
        await tester.ensureVisible(close);
        await tester.tap(close);
        await tester.pumpAndSettle();
        await tester.tap(find.text('捨棄'));
        await tester.pumpAndSettle();
        expect(find.byType(BookingSheet), findsNothing);
        expect(repository.savedBookings, isEmpty);

        await tester.ensureVisible(edit);
        await tester.tap(edit);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('關閉'));
        await tester.pumpAndSettle();
        expect(find.byType(BookingSheet), findsNothing);
        expect(find.text('捨棄未儲存的預定？'), findsNothing);

        final pendingSave = Completer<void>();
        repository.pendingSave = pendingSave;
        addTearDown(() {
          if (!pendingSave.isCompleted) pendingSave.complete();
        });
        await tester.ensureVisible(edit);
        await tester.tap(edit);
        await tester.pumpAndSettle();
        await tester.ensureVisible(character);
        await tester.enterText(character, '儲存中的草稿');
        final save = find.text('儲存預訂');
        await tester.ensureVisible(save);
        await tester.tap(save);
        await tester.pump();
        await tester.binding.handlePopRoute();
        await tester.tapAt(const Offset(2, 2));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byType(BookingSheet), findsOneWidget);
        expect(find.text('捨棄未儲存的預定？'), findsNothing);
        expect(repository.savedBookings.single.characterName, '儲存中的草稿');
        expect(repository.savedBookings.single.dayIndex, 1);
        pendingSave.complete();
        await tester.pumpAndSettle();
        expect(find.byType(BookingSheet), findsNothing);
        expect(repository.savedBookings, hasLength(1));
      },
    );
  }

  testWidgets(
    'Q09 participant count is unique and each day has its date and count',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final event = _event();
      await tester.pumpWidget(
        _host(EventDetailPage(eventId: event.id), _Events(event)),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('現場同好'));
      await tester.pumpAndSettle();
      expect(find.text('1 位'), findsOneWidget);
      expect(find.text('3 位'), findsNothing);
      for (var day = 1; day <= 3; day++) {
        final date = event.startDate.add(Duration(days: day - 1));
        expect(
          find.text(
            'D$day · ${DateFormat('MM/dd', 'zh_TW').format(date)} · 1 位',
          ),
          findsOneWidget,
        );
      }
      final avatars = find.byWidgetPredicate(
        (widget) =>
            widget is GestureDetector &&
            widget.child is SizedBox &&
            (widget.child! as SizedBox).width == 86,
      );
      await tester.ensureVisible(avatars.at(1));
      await tester.tap(avatars.at(1));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'D2 · ${DateFormat('yyyy/MM/dd', 'zh_TW').format(event.startDate.add(const Duration(days: 1)))}',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Q12 detail follow, unfollow and block refresh cached following and event filters',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _RelationshipEvents();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            eventRepositoryProvider.overrideWithValue(repository),
            followingProvider.overrideWith(
              (ref) async => [
                if (repository.followed)
                  const FollowedUser(
                    userId: 'peer',
                    publicCode: 'peer-code',
                    nickname: '測試同好',
                  ),
              ],
            ),
          ],
          child: MaterialApp(
            locale: const Locale('zh', 'TW'),
            supportedLocales: const [Locale('zh', 'TW')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: EventDetailPage(eventId: repository.event.id),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(EventDetailPage)),
      );
      final following = container.listen(followingProvider, (_, _) {});
      addTearDown(following.close);
      expect(await container.read(followingProvider.future), isEmpty);
      expect(
        (await container.read(eventsProvider.future)).single.followedDayIndexes,
        isEmpty,
      );

      final avatar = find.byWidgetPredicate(
        (widget) =>
            widget is GestureDetector &&
            widget.child is SizedBox &&
            (widget.child! as SizedBox).width == 86,
      );
      for (final action in ['關注', '取消關注', '關注']) {
        await tester.ensureVisible(avatar);
        await tester.drag(find.byType(ListView).first, const Offset(0, -180));
        await tester.pumpAndSettle();
        await tester.tap(avatar);
        await tester.pumpAndSettle();
        final button = find.text(action);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        final expectedFollowed = action == '關注';
        expect(
          (await container.read(
            followingProvider.future,
          )).map((user) => user.userId),
          expectedFollowed ? ['peer'] : isEmpty,
        );
        expect(
          (await container.read(
            eventsProvider.future,
          )).single.followedDayIndexes,
          expectedFollowed ? [1] : isEmpty,
        );
      }

      await tester.ensureVisible(avatar);
      await tester.drag(find.byType(ListView).first, const Offset(0, -180));
      await tester.pumpAndSettle();
      await tester.tap(avatar);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('封鎖此使用者'));
      await tester.tap(find.text('封鎖此使用者'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('封鎖').last);
      await tester.pumpAndSettle();
      expect(await container.read(followingProvider.future), isEmpty);
      expect(
        (await container.read(eventsProvider.future)).single.followedDayIndexes,
        isEmpty,
      );
      expect(avatar, findsNothing);
      expect(find.text('目前沒有可顯示的預定。'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Q13 Q23 browsing month survives filter rebuild and recreation in Chinese',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _Events(_event());
      Widget page() =>
          _host(EventListPage(onOpenCurrentEvent: (_) {}), repository);
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      final calendar = find.byWidgetPredicate(
        (widget) => widget is TableCalendar,
      );
      final initial = tester.widget<TableCalendar>(calendar).focusedDay;
      final forward = initial.month == 12
          ? Icons.chevron_left
          : Icons.chevron_right;
      final chevron = find.descendant(
        of: calendar,
        matching: find.byIcon(forward),
      );
      await tester.tap(chevron);
      await tester.pumpAndSettle();
      final target = DateTime(
        initial.year,
        initial.month + (initial.month == 12 ? -1 : 1),
        1,
      );
      await tester.ensureVisible(find.text('關注者').last);
      await tester.tap(find.text('關注者').last);
      await tester.pumpAndSettle();
      final updated = tester.widget<TableCalendar>(calendar);
      expect(updated.locale, 'zh_TW');
      expect(updated.focusedDay.month, target.month);
      expect(updated.selectedDayPredicate!(target), isFalse);
      expect(
        find.text(DateFormat.yMMMM('zh_TW').format(target)),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      expect(
        tester.widget<TableCalendar>(calendar).focusedDay.month,
        DateTime.now().month,
      );
      expect(
        tester.widget<TableCalendar>(calendar).selectedDayPredicate!(
          DateTime.now(),
        ),
        isTrue,
      );
    },
  );

  testWidgets(
    'Q08 long labels fit, empty days have no label, clearing stays empty',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final event = _event();
      await tester.pumpWidget(
        _host(
          EventBookingSharePage(event: event, bookings: [_participant(1)]),
          _Events(event),
        ),
      );
      await tester.pumpAndSettle();
      final label = find.descendant(
        of: _canvas(),
        matching: find.text(_character),
      );
      final fit = find
          .ancestor(of: label, matching: find.byType(FittedBox))
          .first;
      final labelRect = tester.getRect(label);
      final fitRect = tester.getRect(fit);
      expect(labelRect.width, lessThanOrEqualTo(fitRect.width + 0.01));
      expect(labelRect.left, greaterThanOrEqualTo(fitRect.left - 0.01));
      Finder backgrounds() => find.descendant(
        of: _canvas(),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).color == AppTheme.midnight &&
              (widget.decoration as BoxDecoration).borderRadius != null,
        ),
      );
      expect(backgrounds(), findsOneWidget);
      final field = _labelFields().first;
      await tester.ensureVisible(field);
      await tester.enterText(field, '');
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: _canvas(), matching: find.text(_character)),
        findsNothing,
      );
      expect(backgrounds(), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'share editor supports transparent text, movable notes and local photos',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final event = _event();
      final picker = _ShareImagePicker()..cancelled = true;
      final booking = _participant(1, message: '測試備註');
      await tester.pumpWidget(
        _host(
          EventBookingSharePage(
            event: event,
            bookings: [booking],
            imagePicker: picker,
          ),
          _Events(event),
        ),
      );
      await tester.pumpAndSettle();

      final noteNone = find.text('無').first;
      await tester.ensureVisible(noteNone);
      await tester.tap(noteNone);
      await tester.pumpAndSettle();
      final noteBox = tester.widget<Container>(
        find.byKey(const ValueKey('share-message-background')),
      );
      expect((noteBox.decoration as BoxDecoration).color, Colors.transparent);
      final labelNone = find.text('無').at(1);
      await tester.ensureVisible(labelNone);
      await tester.tap(labelNone);
      await tester.pumpAndSettle();
      expect(
        (tester
                    .widget<DecoratedBox>(
                      find.byKey(const ValueKey('share-label-background-1')),
                    )
                    .decoration
                as BoxDecoration)
            .color,
        Colors.transparent,
      );

      final add = find.text('新增 D1 照片');
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('share-photo-1')), findsNothing);
      picker.cancelled = false;
      await tester.tap(add);
      for (
        var i = 0;
        i < 30 &&
            find.byKey(const ValueKey('share-photo-1')).evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      final photo = find.byKey(const ValueKey('share-photo-1'));
      expect(tester.widget<Image>(photo).image, isA<MemoryImage>());
      expect(find.text('新增 D2 照片'), findsNothing);
      expect(booking.outfitImageUrl, isEmpty);
      await tester.ensureVisible(_canvas());
      await tester.pumpAndSettle();
      final photoBefore = tester.getTopLeft(photo);
      await tester.drag(photo, const Offset(-40, -40));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(photo), isNot(photoBefore));

      final note = find.descendant(of: _canvas(), matching: find.text('測試備註'));
      await tester.tap(note);
      await tester.pumpAndSettle();
      expect(find.text('正在編輯 備註'), findsOneWidget);
      final noteBefore = tester.getTopLeft(note);
      await tester.timedDrag(
        note,
        const Offset(100, -60),
        const Duration(milliseconds: 500),
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(note), isNot(noteBefore));
      final previousImage = tester.widget<Image>(photo).image;
      picker.invalid = true;
      final replace = find.text('更換 D1 照片');
      await tester.ensureVisible(replace);
      await tester.tap(replace);
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(tester.widget<Image>(photo).image, previousImage);
      expect(find.textContaining('讀取照片失敗：'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'background upload supports cancellation, replacement and removal',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final event = _event();
      final picker = _ShareImagePicker()..cancelled = true;
      await tester.pumpWidget(
        _host(
          EventBookingSharePage(
            event: event,
            bookings: [_participant(1)],
            imagePicker: picker,
          ),
          _Events(event),
        ),
      );
      await tester.pumpAndSettle();
      final image = find.byKey(const ValueKey('share-background-image'));
      Future<void> pick(String label) async {
        final button = find.text(label);
        await tester.ensureVisible(button);
        await tester.tap(button);
        for (var i = 0; i < 30; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();
      }

      await pick('上傳底圖');
      expect(image, findsNothing);
      picker.cancelled = false;
      await pick('上傳底圖');
      expect(image, findsOneWidget);
      final previous = tester.widget<Image>(image).image;
      picker.invalid = true;
      await pick('更換底圖');
      expect(tester.widget<Image>(image).image, previous);
      expect(find.textContaining('讀取底圖失敗：'), findsOneWidget);
      await tester.ensureVisible(find.text('移除底圖'));
      await tester.tap(find.text('移除底圖'));
      await tester.pumpAndSettle();
      expect(image, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'short text backgrounds hug their text instead of filling a row',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final event = _event();
      await tester.pumpWidget(
        _host(
          EventBookingSharePage(
            event: event,
            bookings: [_participant(1, message: '嗨')],
          ),
          _Events(event),
        ),
      );
      await tester.pumpAndSettle();
      final field = _labelFields().first;
      await tester.ensureVisible(field);
      await tester.enterText(field, '涼');
      await tester.pumpAndSettle();
      final label = find.byKey(const ValueKey('share-label-background-1'));
      final note = find.byKey(const ValueKey('share-message-background'));
      expect(tester.getSize(label).width, lessThan(150));
      expect(tester.getSize(note).width, lessThan(150));
      final shortWidth = tester.getSize(label).width;
      await tester.enterText(field, '山田涼');
      await tester.pumpAndSettle();
      expect(tester.getSize(label).width, greaterThan(shortWidth));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Q10 sharing selected layer exports the clean painted PNG', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync(
      'coscircle-events-export-',
    );
    addTearDown(() => temp.deleteSync(recursive: true));
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
    const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
    Uint8List? exported;
    messenger.setMockMethodCallHandler(pathChannel, (_) async => temp.path);
    messenger.setMockMethodCallHandler(shareChannel, (call) async {
      final args = call.arguments as Map;
      exported = File(
        (args['paths'] as List).single as String,
      ).readAsBytesSync();
      return 'qa-share';
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(pathChannel, null);
      messenger.setMockMethodCallHandler(shareChannel, null);
    });
    final event = _event();
    final picker = _ShareImagePicker();
    await tester.runAsync(() async {
      final textFont = FontLoader('FusionPixel')
        ..addFont(
          rootBundle.load(
            'assets/fonts/fusion-pixel-12px-proportional-zh_hant.ttf',
          ),
        );
      final icons = FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await Future.wait([textFont.load(), icons.load()]);
    });
    await tester.pumpWidget(
      _host(
        EventBookingSharePage(
          event: event,
          bookings: [_participant(1, message: '匯出備註')],
          imagePicker: picker,
        ),
        _Events(event),
        theme: ThemeData(fontFamily: 'FusionPixel'),
      ),
    );
    await tester.pumpAndSettle();
    final addPhoto = find.text('新增 D1 照片');
    await tester.ensureVisible(addPhoto);
    await tester.tap(addPhoto);
    for (
      var i = 0;
      i < 30 && find.byKey(const ValueKey('share-photo-1')).evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('share-photo-1')), findsOneWidget);
    final scroll = tester.widget<ListView>(find.byType(ListView)).controller!;
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    for (final theme in [
      ('冷調微光', AppTheme.morandi),
      ('白晝像素', AppTheme.whitePixel),
      ('午夜像素', AppTheme.dark),
      ('白晝像素', AppTheme.whitePixel),
    ]) {
      final chip = find.widgetWithText(ChoiceChip, theme.$1);
      await tester.tap(chip, warnIfMissed: true);
      await tester.pumpAndSettle();
      final title = find.descendant(
        of: _canvas(),
        matching: find.text('CosCircle Meetup Pass'),
      );
      expect(
        tester.widget<Text>(title).style!.color,
        theme.$2.colorScheme.secondary,
      );
      final label = find.byKey(const ValueKey('share-label-background-1'));
      expect(
        (tester.widget<DecoratedBox>(label).decoration as BoxDecoration).color,
        theme.$2.colorScheme.surface,
      );
    }
    final photo = find.byKey(const ValueKey('share-photo-1'));
    await tester.tap(photo);
    await tester.pumpAndSettle();
    final rotateRight = find.byTooltip('向右旋轉 15°');
    final rotateLeft = find.byTooltip('向左旋轉 15°');
    Transform layerTransform(Finder layer) => tester.widget<Transform>(
      find.ancestor(of: layer, matching: find.byType(Transform)).first,
    );
    await tester.ensureVisible(rotateRight);
    await tester.tap(rotateRight);
    await tester.pumpAndSettle();
    expect(layerTransform(photo).transform.entry(1, 0), closeTo(0.2588, 0.001));

    final label = find.byKey(const ValueKey('share-label-background-1'));
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.tap(label);
    await tester.pumpAndSettle();
    await tester.ensureVisible(rotateLeft);
    await tester.tap(rotateLeft);
    await tester.pumpAndSettle();
    expect(
      layerTransform(label).transform.entry(1, 0),
      closeTo(-0.2588, 0.001),
    );
    expect(layerTransform(photo).transform.entry(1, 0), closeTo(0.2588, 0.001));
    final noteNone = find.text('無').first;
    await tester.ensureVisible(noteNone);
    await tester.tap(noteNone);
    final roleNone = find.text('無').at(1);
    await tester.ensureVisible(roleNone);
    await tester.tap(roleNone);
    await tester.pumpAndSettle();
    expect(
      (tester
                  .widget<DecoratedBox>(
                    find.byKey(const ValueKey('share-label-background-1')),
                  )
                  .decoration
              as BoxDecoration)
          .color,
      Colors.transparent,
    );
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    final note = find.descendant(of: _canvas(), matching: find.text('匯出備註'));
    await tester.tap(note);
    await tester.pumpAndSettle();
    await tester.timedDrag(
      note,
      const Offset(100, -60),
      const Duration(milliseconds: 500),
    );
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getTopLeft(_canvas()) + const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: _canvas(), matching: find.byIcon(Icons.open_with)),
      findsNothing,
    );
    final boundary = tester.renderObject<RenderRepaintBoundary>(_canvas());
    final baseline = await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      // Decode both PNGs before comparing alpha-edge pixels.
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final codec = await ui.instantiateImageCodec(png!.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      frame.image.dispose();
      codec.dispose();
      return data!.buffer.asUint8List();
    });
    await tester.tap(note);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: _canvas(), matching: find.byIcon(Icons.open_with)),
      findsOneWidget,
    );
    await tester.tap(find.text('分享圖片'));
    await tester.pump();
    for (var attempt = 0; exported == null && attempt < 100; attempt++) {
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    expect(exported, isNotNull);
    await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(exported!);
      final frame = await codec.getNextFrame();
      expect(frame.image.width, 3600);
      expect(frame.image.height, 2400);
      final pixels = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      final actual = pixels!.buffer.asUint8List();
      expect(actual, orderedEquals(baseline!));
      frame.image.dispose();
      codec.dispose();
    });
    final artifact = File('build/qa/share-editor-export.png');
    artifact.parent.createSync(recursive: true);
    artifact.writeAsBytesSync(exported!);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: _canvas(), matching: find.byIcon(Icons.open_with)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
